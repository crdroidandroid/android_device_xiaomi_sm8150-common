/*
 * Copyright (c) Qualcomm Technologies, Inc. and/or its subsidiaries.
 * SPDX-License-Identifier: BSD-3-Clause-Clear
 */

#define LOG_TAG "android.hardware.health-service.qti"

#include <android-base/logging.h>
#include <android-base/file.h>
#include <android-base/parseint.h>
#include <android-base/strings.h>
#include <chrono>
#include <optional>
#include <android/binder_interface_utils.h>
#include <cutils/klog.h>
#include <cutils/properties.h>
#include <health/utils.h>
#include <health-impl/ChargerUtils.h>
#include <health-impl/Health.h>

#include <dirent.h>
#include <stdlib.h>

#define ARRAY_SIZE(x)     (sizeof(x) / sizeof((x)[0]))

typedef enum soc_id {
        MSM_NEO_LA = 554,
        MSM_NEO_LE = 525,
        MSM_NEO_LA_V2 = 579,
        MSM_SERAPH = 673,
        MSM_SERAPHP = 672,
}soc_id_t;

static const enum soc_id target_no_psy[] = {
        MSM_NEO_LA,
        MSM_NEO_LE,
        MSM_NEO_LA_V2,
        MSM_SERAPH,
        MSM_SERAPHP,
};

using aidl::android::hardware::health::HalHealthLoop;
using aidl::android::hardware::health::Health;
using aidl::android::hardware::health::HealthInfo;

namespace {

constexpr const char* kPowerSupplyPath = "/sys/class/power_supply";

bool ReadPsyInt(const std::string& psy, const char* node, int* out) {
    std::string buf;
    if (!android::base::ReadFileToString(std::string(kPowerSupplyPath) + "/" + psy + "/" + node,
                                         &buf))
        return false;
    return android::base::ParseInt(android::base::Trim(buf), out);
}

}  // namespace

#if !CHARGER_FORCE_NO_UI
using aidl::android::hardware::health::charger::ChargerCallback;
using aidl::android::hardware::health::charger::ChargerModeMain;
namespace aidl::android::hardware::health {
class ChargerCallbackImpl : public ChargerCallback {
  public:
    ChargerCallbackImpl(const std::shared_ptr<Health>& service) : ChargerCallback(service) {}
    // Stay awake in offline charging. Once the animation ends and the screen
    // blanks, a system suspend in charger mode never resumes: the power key
    // can't wake it, the charger watchdog stops charging and only a PMIC
    // reset (long press) recovers. The phone is on a charger anyway.
    bool ChargerEnableSuspend() override { return false; }
};
} //namespace aidl::android::hardware::health
#endif

namespace aidl::android::hardware::health {
// The stock HAL re-reads the battery and calls every callback on each
// power_supply uevent. A charger driver that sends uevents in a tight loop
// (seen at ~65/s while charging with the hotspot on) then floods
// system_server with oneway healthInfoChanged calls until its binder async
// space is full and the framework dies. Pass changes of plugged state,
// status, level, health or presence on at once; otherwise at most one update
// per second (the periodic chores deliver the latest values anyway).
class RaphaelHealth : public Health {
  public:
    using Health::Health;

    void OnHealthInfoChanged(const HealthInfo& info) override {
        auto now = std::chrono::steady_clock::now();
        bool key_change = !last_ || info.chargerAcOnline != last_->chargerAcOnline ||
                          info.chargerUsbOnline != last_->chargerUsbOnline ||
                          info.chargerWirelessOnline != last_->chargerWirelessOnline ||
                          info.chargerDockOnline != last_->chargerDockOnline ||
                          info.batteryStatus != last_->batteryStatus ||
                          info.batteryLevel != last_->batteryLevel ||
                          info.batteryHealth != last_->batteryHealth ||
                          info.batteryPresent != last_->batteryPresent ||
                          info.chargingState != last_->chargingState;
        if (!key_change && now - last_sent_ < std::chrono::seconds(1)) {
            if (++dropped_ % 600 == 1)
                KLOG_WARNING(LOG_TAG, "power_supply update storm: %u updates held back\n",
                             dropped_);
            return;
        }
        last_ = info;
        last_sent_ = now;
        Health::OnHealthInfoChanged(info);
    }

    /*
     * raphael change, not in the qti main.cpp: system/core's BatteryMonitor
     * fills maxChargingVoltage/Current from the battery's voltage_now and
     * current_now whenever the battery has them, so the lockscreen showed the
     * cell voltage (~4.4 V) and the battery current on a 9 V USB PD charger.
     * Take the online charger's own VBUS and input current instead, the one
     * with the highest power, and keep BatteryMonitor's values when no
     * charger reports both.
     */
  protected:
    void UpdateHealthInfo(HealthInfo* info) override {
        std::unique_ptr<DIR, decltype(&closedir)> dir(opendir(kPowerSupplyPath), closedir);
        if (!dir) return;

        double best_power = 0;
        int best_uv = 0, best_ua = 0;
        while (struct dirent* entry = readdir(dir.get())) {
            std::string name = entry->d_name;
            if (name[0] == '.' || name == "battery" || name.starts_with("ucsi-")) continue;

            std::string type;
            if (!::android::base::ReadFileToString(
                        std::string(kPowerSupplyPath) + "/" + name + "/type", &type))
                continue;
            type = ::android::base::Trim(type);
            if (type == "Battery" || type == "BMS") continue;

            int online = 0, uv = 0, ua = 0;
            if (!ReadPsyInt(name, "online", &online) || online != 1) continue;
            if (!ReadPsyInt(name, "voltage_now", &uv) || !ReadPsyInt(name, "current_now", &ua))
                continue;
            uv = abs(uv);
            ua = abs(ua);
            if (uv <= 0 || ua <= 0) continue;

            double power = (uv / 1e6) * (ua / 1e6);
            if (power > best_power) {
                best_power = power;
                best_uv = uv;
                best_ua = ua;
            }
        }

        if (best_power > 0) {
            info->maxChargingVoltageMicrovolts = best_uv;
            info->maxChargingCurrentMicroamps = best_ua;
        }
    }

  private:
    std::optional<HealthInfo> last_;
    std::chrono::steady_clock::time_point last_sent_;
    unsigned int dropped_ = 0;
};
}  // namespace aidl::android::hardware::health
using aidl::android::hardware::health::RaphaelHealth;

static constexpr const char* gInstanceName = "default";
static constexpr std::string_view gChargerArg{"--charger"};

static constexpr std::array<std::string_view, 3> ucsiPSYNames = {
        "ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi1",
        "ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",
        "ucsi-source-psy-soc:pmic-glink:ucsi-glink1"
};

#define RETRY_COUNT    100

void qti_healthd_board_init(struct healthd_config *hc)
{
    FILE *fp = NULL;
    int fd;
    unsigned char retries = RETRY_COUNT;
    int ret = 0;
    unsigned char buf;
    char prop_str[PROPERTY_VALUE_MAX];
    int soc_id_prop = 0;
    bool is_no_batt_psy;
    int soc = property_get_int32("ro.vendor.qti.soc_id", -1);

    hc->ignorePowerSupplyNames.push_back(android::String8(ucsiPSYNames[0]));
    hc->ignorePowerSupplyNames.push_back(android::String8(ucsiPSYNames[1]));
    hc->ignorePowerSupplyNames.push_back(android::String8(ucsiPSYNames[2]));

    is_no_batt_psy = property_get_bool("persist.vendor.hal_health.no_batt_psy", false);

    if (soc <= 0 && (fp = fopen("/sys/devices/soc0/soc_id", "r")) != NULL) {
        fscanf(fp, "%u", &soc);
        fclose(fp);
    }
    soc_id_prop = soc;

    if (!is_no_batt_psy) {
        for (int idx = 0; idx < ARRAY_SIZE(target_no_psy); idx++) {
             if(soc_id_prop == target_no_psy[idx]) {
                KLOG_INFO(LOG_TAG, "no support for batt_psy with socid:%d \n",soc_id_prop);
                return;
           }
        }
    } else {
        KLOG_INFO(LOG_TAG, "no support for batt_psy\n");
        return;
    }

retry:
    if (!retries) {
        KLOG_ERROR(LOG_TAG, "Cannot open battery/capacity, fd=%d\n", fd);
        return;
    }

    fd = open("/sys/class/power_supply/battery/capacity", 0440);
    if (fd >= 0) {
        KLOG_INFO(LOG_TAG, "opened battery/capacity after %d retries\n", RETRY_COUNT - retries);
        while (retries) {
            ret = read(fd, &buf, 1);
            if(ret >= 0) {
                KLOG_INFO(LOG_TAG, "Read Batt Capacity after %d retries ret : %d\n", RETRY_COUNT - retries, ret);
                close(fd);
                return;
            }

            retries--;
            usleep(100000);
        }

        KLOG_ERROR(LOG_TAG, "Failed to read Battery Capacity ret=%d\n", ret);
        close(fd);
        return;
    }

    retries--;
    usleep(100000);
    goto retry;
}

int main(int argc, char** argv) {
#ifdef __ANDROID_RECOVERY__
    android::base::InitLogging(argv, android::base::KernelLogger);
#endif
    auto config = std::make_unique<healthd_config>();
    ::android::hardware::health::InitHealthdConfig(config.get());
    qti_healthd_board_init(config.get());
    auto binder = ndk::SharedRefBase::make<RaphaelHealth>(gInstanceName, std::move(config));

    if (argc >= 2 && argv[1] == gChargerArg) {
#if !CHARGER_FORCE_NO_UI
        KLOG_INFO(LOG_TAG, "Starting charger mode with UI.");
        auto charger_callback = std::make_shared<aidl::android::hardware::health::ChargerCallbackImpl>(binder);
        return ChargerModeMain(binder, charger_callback);
#endif
        KLOG_INFO(LOG_TAG, "Starting charger mode without UI.");
    } else {
        KLOG_INFO(LOG_TAG, "Starting health HAL.");
    }

    auto hal_health_loop = std::make_shared<HalHealthLoop>(binder, binder);
    return hal_health_loop->StartLoop();
}
