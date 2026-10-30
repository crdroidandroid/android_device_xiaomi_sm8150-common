// SPDX-License-Identifier: Apache-2.0

#define LOG_TAG "libqti-perfd-client"

// Replacement for the QTI perf client: the camera (CHI) asks for perf locks as
// raw resource lists, which we translate to Power HAL boosts/modes.
// Everything else gets the Lineage no-op answers (see hardware/qcom-caf/common).

#include <android/binder_ibinder.h>
#if __has_include(<android/binder_manager.h>)
#include <android/binder_manager.h>
#else  // outside AOSP: not in the public NDK, but libbinder_ndk.so exports it to vendor code
extern "C" AIBinder* AServiceManager_checkService(const char* instance);
#endif
#include <android/binder_parcel.h>
#include <android/log.h>

#include <limits.h>
#include <stdint.h>
#include <time.h>

#include <map>
#include <mutex>

#include "lock_match.h"

#define ALOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define ALOGW(...) __android_log_print(ANDROID_LOG_WARN, LOG_TAG, __VA_ARGS__)
#define ALOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

using camperf::Kind;
using camperf::LockInfo;

namespace {

// IPower is a frozen AIDL interface, so its wire format is stable: setMode is
// transaction 1 (int32 mode, bool on) and setBoost is 3 (int32 boost, int32 ms),
// both oneway. Values are from hardware/interfaces power/aidl Mode.aidl/Boost.aidl.
// Speaking it directly keeps this library independent of the IPower version.
constexpr const char* kPowerService = "android.hardware.power.IPower/default";
constexpr transaction_code_t kSetMode = 1, kSetBoost = 3;
struct Boost { enum { CAMERA_LAUNCH = 4, CAMERA_SHOT = 5 }; };
struct Mode { enum { CAMERA_STREAMING_LOW = 12, CAMERA_STREAMING_MID = 13, CAMERA_STREAMING_HIGH = 14 }; };

constexpr int kDummyHandle = 233;  // positive: callers treat <= 0 as failure
constexpr int kFirstHandle = 0x1000;

// camera_locks.inc rows are LOCK(hash, BOOST|MODE, <enum name>): paste the enum scope on.
#define BOOST_ Boost::
#define MODE_ Mode::
#define LOCK(hash, kind, hint) {hash, Kind::kind, static_cast<int>(kind##_ hint)},
const LockInfo kLocks[] = {
#include "camera_locks.inc"
};
#undef LOCK

#ifndef CAMPERF_RETRY_MS
#define CAMPERF_RETRY_MS 1000  // do not hit the service manager on every lock while the HAL is down
#endif

constexpr int kLevels = 3;  // CAMERA_STREAMING_LOW, MID, HIGH (consecutive Mode values)

std::mutex gLock;
int gNextHandle = kFirstHandle;
std::map<int, const LockInfo*> gHandles;  // issued streaming handle -> lock
int gRefs[kLevels];                       // live handles per streaming level
int gActive = -1;                         // level the HAL has on, -1 = none
AIBinder* gPower;
int64_t gNextTryMs;

int64_t nowMs() {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}

// One oneway IPower call (true if sent). The request parcel is consumed by a transact, but must be
// deleted if filling it fails; the reply parcel is always ours to delete, even for oneway.
bool send(AIBinder* p, transaction_code_t code, int arg, int arg2, bool arg2IsBool) {
    AParcel* in = nullptr;
    binder_status_t st = AIBinder_prepareTransaction(p, &in);
    if (st != STATUS_OK) return false;
    st = AParcel_writeInt32(in, arg);
    if (st == STATUS_OK) st = arg2IsBool ? AParcel_writeBool(in, arg2) : AParcel_writeInt32(in, arg2);
    if (st != STATUS_OK) {
        AParcel_delete(in);
        return false;
    }
    AParcel* out = nullptr;
    st = AIBinder_transact(p, code, &in, &out, FLAG_ONEWAY);
    if (out) AParcel_delete(out);
    return st == STATUS_OK;
}

AIBinder* power() {
    if (gPower) return gPower;
    int64_t now = nowMs();
    if (now < gNextTryMs) return nullptr;
    static AIBinder_Class* cls = AIBinder_Class_define(
            "android.hardware.power.IPower", [](void*) -> void* { return nullptr; },
            [](void*) {}, [](AIBinder*, transaction_code_t, const AParcel*, AParcel*) -> binder_status_t {
                return STATUS_UNKNOWN_TRANSACTION;
            });
    gPower = AServiceManager_checkService(kPowerService);
    if (gPower && !AIBinder_associateClass(gPower, cls)) {
        AIBinder_decStrong(gPower);
        gPower = nullptr;
    }
    if (!gPower) {
        gNextTryMs = now + CAMPERF_RETRY_MS;
        ALOGW("Power HAL not available");
        return nullptr;
    }
    // New connection: either this process just started (a predecessor that died or was killed
    // may have left a streaming mode on), or the HAL restarted and lost ours. Start from "off".
    for (int i = 0; i < kLevels; i++) send(gPower, kSetMode, Mode::CAMERA_STREAMING_LOW + i, false, true);
    gActive = -1;
    return gPower;
}

// Drops the cached binder on failure so the next lock reconnects.
bool callPower(transaction_code_t code, int arg, int arg2, bool arg2IsBool) {
    AIBinder* p = power();
    if (!p) return false;
    if (send(p, code, arg, arg2, arg2IsBool)) return true;
    ALOGE("IPower transaction %d failed", code);
    AIBinder_decStrong(gPower);
    gPower = nullptr;
    gNextTryMs = 0;
    return false;
}

bool setMode(int mode, bool on) {
    ALOGI("mode %d %s", mode, on ? "on" : "off");
    return callPower(kSetMode, mode, on, true);
}

void setBoost(int boost, int duration_ms) {
    ALOGI("boost %d for %d ms", boost, duration_ms);  // 0 ms: json duration
    callPower(kSetBoost, boost, duration_ms, false);
}

// Only the highest live level is on: the levels set the same nodes (camera cpuset, memory
// floors) and libperfmgr gives the first-listed value priority, so overlapping levels would
// let a lower one win. Also retries a mode whose "on" never reached the HAL.
void syncStreaming() {
    int want = -1;
    for (int i = kLevels - 1; i >= 0; i--) {
        if (gRefs[i] > 0) {
            want = i;
            break;
        }
    }
    if (want == gActive) return;
    if (gActive >= 0) {
        setMode(Mode::CAMERA_STREAMING_LOW + gActive, false);
        gActive = -1;
    }
    if (want >= 0 && setMode(Mode::CAMERA_STREAMING_LOW + want, true)) gActive = want;
}

}  // namespace

#pragma GCC visibility push(default)  // everything else stays hidden (-fvisibility=hidden)
extern "C" {

int perf_lock_acq(int handle, int /*duration_ms*/, int list[], int num_args) {
    std::lock_guard<std::mutex> l(gLock);
    if (handle && gHandles.count(handle)) return handle;  // renew

    const LockInfo* info = camperf::match(kLocks, list, num_args);
    if (!info) {
        // CLOSE_CAMERA and other clients' locks land here on purpose.
        return handle ?: kDummyHandle;
    }
    int h = gNextHandle++;
    if (gNextHandle == INT_MAX) gNextHandle = kFirstHandle;
    if (info->kind == Kind::BOOST) {
        setBoost(info->hint, 0);  // 0 = the Duration powerhint.json defines; the camera's 1 s/5 s locks would override it
    } else {
        gHandles[h] = info;
        gRefs[info->hint - Mode::CAMERA_STREAMING_LOW]++;
        syncStreaming();
    }
    return h;
}

int perf_lock_rel(int handle) {
    std::lock_guard<std::mutex> l(gLock);
    if (auto it = gHandles.find(handle); it != gHandles.end()) {
        gRefs[it->second->hint - Mode::CAMERA_STREAMING_LOW]--;
        gHandles.erase(it);
        syncStreaming();
    }
    return handle ?: kDummyHandle;
}

void perf_event(int, char*, int, int*) {}
int perf_get_feedback(int, char*) { return kDummyHandle; }
int perf_get_feedback_extn(int, char*, unsigned int, char*) { return kDummyHandle; }
int perf_hint(int, char*, int, int) { return kDummyHandle; }  // 0x133x are no-ops in stock too
int perf_hint_renew(int, int, const char*, int, int, int, int[]) { return kDummyHandle; }
void perf_lock_cmd(int) {}
int perf_lock_use_profile(int handle, int) { return handle ?: kDummyHandle; }
void perf_wait_get_prop(char*, char*) {}

}  // extern "C"
#pragma GCC visibility pop
