#
# Copyright (C) 2021-2024 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Setup dalvik vm configs
$(call inherit-product, frameworks/native/build/phone-xhdpi-6144-dalvik-heap.mk)

# Add common definitions for Qualcomm
$(call inherit-product, hardware/qcom-caf/common/common.mk)

# Shipping API
PRODUCT_SHIPPING_API_LEVEL := 30

# F2FS compression
PRODUCT_FS_COMPRESSION := 1

# Permissions
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.audio.low_latency.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.audio.low_latency.xml \
    frameworks/native/data/etc/android.hardware.audio.pro.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.audio.pro.xml \
    frameworks/native/data/etc/android.hardware.bluetooth.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth.xml \
    frameworks/native/data/etc/android.hardware.bluetooth_le.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth_le.xml \
    frameworks/native/data/etc/android.hardware.camera.flash-autofocus.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.flash-autofocus.xml \
    frameworks/native/data/etc/android.hardware.camera.front.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.front.xml \
    frameworks/native/data/etc/android.hardware.camera.full.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.full.xml \
    frameworks/native/data/etc/android.hardware.camera.raw.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.raw.xml \
    frameworks/native/data/etc/android.hardware.location.gps.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.location.gps.xml \
    frameworks/native/data/etc/android.hardware.opengles.aep.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.opengles.aep.xml \
    frameworks/native/data/etc/android.hardware.sensor.accelerometer.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.accelerometer.xml \
    frameworks/native/data/etc/android.hardware.sensor.barometer.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.barometer.xml \
    frameworks/native/data/etc/android.hardware.sensor.compass.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.compass.xml \
    frameworks/native/data/etc/android.hardware.sensor.gyroscope.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.gyroscope.xml \
    frameworks/native/data/etc/android.hardware.sensor.light.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.light.xml \
    frameworks/native/data/etc/android.hardware.sensor.proximity.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.proximity.xml \
    frameworks/native/data/etc/android.hardware.sensor.stepcounter.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.stepcounter.xml \
    frameworks/native/data/etc/android.hardware.sensor.stepdetector.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.stepdetector.xml \
    frameworks/native/data/etc/android.hardware.telephony.ims.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.telephony.ims.xml \
    frameworks/native/data/etc/android.hardware.touchscreen.multitouch.jazzhand.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.touchscreen.multitouch.jazzhand.xml \
    frameworks/native/data/etc/android.hardware.usb.accessory.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.usb.accessory.xml \
    frameworks/native/data/etc/android.hardware.usb.host.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.usb.host.xml \
    frameworks/native/data/etc/android.hardware.vulkan.compute-0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.compute-0.xml \
    frameworks/native/data/etc/android.hardware.vulkan.level-1.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.level-1.xml \
    frameworks/native/data/etc/android.hardware.wifi.aware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.aware.xml \
    frameworks/native/data/etc/android.hardware.wifi.direct.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.direct.xml \
    frameworks/native/data/etc/android.hardware.wifi.passpoint.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.passpoint.xml \
    frameworks/native/data/etc/android.hardware.wifi.rtt.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.rtt.xml \
    frameworks/native/data/etc/android.hardware.wifi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.xml \
    frameworks/native/data/etc/android.software.ipsec_tunnels.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.ipsec_tunnels.xml \
    frameworks/native/data/etc/android.software.ipsec_tunnel_migration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.ipsec_tunnel_migration.xml \
    frameworks/native/data/etc/android.software.midi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.midi.xml \
    frameworks/native/data/etc/android.software.sip.voip.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.sip.voip.xml \
    frameworks/native/data/etc/android.software.verified_boot.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.verified_boot.xml

ifeq ($(PRODUCT_VIRTUAL_AB_OTA),true)
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.vulkan.deqp.level-2020-03-01.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.vulkan.deqp.level.xml
endif

# A/B
ifeq ($(TARGET_IS_VAB),true)
# Inherit virtual_ab_ota product
$(call inherit-product, $(SRC_TARGET_DIR)/product/virtual_ab_ota.mk)

PRODUCT_PACKAGES += \
    android.hardware.boot-service.qti \
    android.hardware.boot-service.qti.recovery

$(call soong_config_set,QTI_GPT_UTILS,USE_BSG_FRAMEWORK,false)

AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_system=true \
    POSTINSTALL_PATH_system=system/bin/otapreopt_script \
    FILESYSTEM_TYPE_system=ext4 \
    POSTINSTALL_OPTIONAL_system=true

AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_vendor=true \
    POSTINSTALL_PATH_vendor=bin/checkpoint_gc \
    FILESYSTEM_TYPE_vendor=erofs \
    POSTINSTALL_OPTIONAL_vendor=true

PRODUCT_PACKAGES += \
    update_engine \
    update_engine_sideload \
    update_verifier

PRODUCT_PACKAGES += \
    checkpoint_gc \
    otapreopt_script
endif

# Audio
PRODUCT_PACKAGES += \
    android.hardware.audio@6.0-impl \
    android.hardware.audio.effect@6.0-impl \
    android.hardware.audio.service \
    android.hardware.bluetooth.audio-impl \
    android.hardware.soundtrigger@2.3-impl \
    sound_trigger.primary.msmnile

# Run the audio HAL as a 64-bit process
$(call soong_config_set_bool,android_hardware_audio,run_64bit,true)

PRODUCT_PACKAGES += \
    audio.bluetooth.default \
    audio.primary.msmnile \
    audio.r_submix.default \
    audio.usb.default

PRODUCT_PACKAGES += \
    liba2dpoffload \
    libaudiopreprocessing \
    libbatterylistener \
    libbundlewrapper \
    libcomprcapture \
    libdownmix \
    libdynproc \
    libeffectproxy \
    libexthwplugin \
    libhdmiedid \
    libhfp \
    libldnhncr \
    libqcompostprocbundle \
    libqcomvisualizer \
    libqcomvoiceprocessing \
    libreverbwrapper \
    libsndmonitor \
    libspkrprot \
    libvisualizer \
    libvolumelistener

# Audio configs
PRODUCT_COPY_FILES += \
    $(call find-copy-subdir-files,*,$(LOCAL_PATH)/audio/,$(TARGET_COPY_OUT_VENDOR)/etc)

# Dolby Codec2 decoders and spatial audio from hardware/dolby. The Dolby
# effect (libdaxoss) and LunarisDolby are the hardware DAP's (below), so take only the decoders and the
# spatializer. Spatial audio plays on the policy's spatializer output,
# without head tracking (no head tracker sensor). Our Codec2 stores set up
# their own buffers, so leave the Dolby Codec2 props out.
ifeq ($(TARGET_USES_DOLBY),true)
TARGET_DOLBY_CODECS_ONLY := true
TARGET_DOLBY_OSS_DECCFG := true
TARGET_DOLBY_HEAD_TRACKING := false
TARGET_DOLBY_CODEC2_PROPS := false

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/media/media_codecs_dolby.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs.xml

$(call inherit-product, hardware/dolby/dolby.mk)
endif

PRODUCT_COPY_FILES += \
    frameworks/av/services/audiopolicy/config/bluetooth_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/bluetooth_audio_policy_configuration.xml \
    frameworks/av/services/audiopolicy/config/r_submix_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/r_submix_audio_policy_configuration.xml \
    frameworks/av/services/audiopolicy/config/usb_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/usb_audio_policy_configuration.xml

# Camera
PRODUCT_PACKAGES += \
    android.hardware.camera.provider@2.4-impl \
    android.hardware.camera.provider@2.4-service_64

# Consumer IR
ifeq ($(TARGET_HAS_IR),true)
PRODUCT_PACKAGES += \
    android.hardware.ir-service.lineage

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.consumerir.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.consumerir.xml
endif

# Dolby (hardware DAP: OSS effect from hardware/dolby-oss, calibration in raphael's ACDB)
PRODUCT_PACKAGES += \
    LunarisDolby \
    libdaxoss \
    libdeccfg-oss \
    libqtigef-oss

# Device-specific settings
PRODUCT_PACKAGES += \
    XiaomiParts

# Display
#
# Uses the sm8150 display HAL, which matches this SoC and this kernel: its FOD
# path is gated on FOD_ZPOS (enabled via the qtidisplay.udfps Soong config
# below) and the sm8150 kernel is the one that implements PLANE_PROP_FOD,
# sde_crtc_fod_atomic_check and the fod_ui sysfs. The sm8350 tree previously
# used here provides vendor.qti.hardware.display.composer@3.0 and is disabled;
# the sm8350 kernel has no FOD support at all.
#
# sm8150 ships hwcomposer.qcom (an HWC2 module) rather than a standalone
# composer service, so the AOSP graphics.composer@2.4 service loads it. The
# HAL is declared by the tree's own VINTF fragment
# (android.hardware.graphics.composer-qti-display.xml) -- do not also declare
# it in manifest.xml or check_vintf fails with a duplicate FqInstance.
PRODUCT_PACKAGES += \
    android.hardware.graphics.composer@2.4-service \
    android.hardware.graphics.composer-qti-display.xml \
    android.hardware.graphics.mapper@3.0-impl-qti-display \
    android.hardware.graphics.mapper@4.0-impl-qti-display \
    gralloc.qcom \
    hwcomposer.qcom \
    libsdedrm \
    vendor.qti.hardware.display.allocator-service

PRODUCT_PACKAGES += \
    vendor.qti.hardware.memtrack-service

# Config for the closed snapdragon-color-libs blob (from the sm8350 display
# tree, which the sm8150 one doesn't ship).
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/snapdragon_color_libs_config.xml:$(TARGET_COPY_OUT_VENDOR)/etc/snapdragon_color_libs_config.xml

# DRM
PRODUCT_PACKAGES += \
    android.hardware.drm-service.clearkey

# fastbootd
PRODUCT_PACKAGES += \
    fastbootd

# Fingerprint
ifneq ($(TARGET_IS_TABLET),true)
# Devices that ship their own fingerprint service (raphael: goodix-aidl in
# its device tree) set TARGET_PROVIDES_FINGERPRINT_HAL and skip the stock
# hardware/xiaomi AIDL wrapper and libudfpshandler.
ifneq ($(TARGET_PROVIDES_FINGERPRINT_HAL),true)
PRODUCT_PACKAGES += \
    android.hardware.biometrics.fingerprint-service.xiaomi
endif

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.fingerprint.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.fingerprint.xml

ifeq ($(TARGET_HAS_UDFPS),true)
ifneq ($(TARGET_PROVIDES_FINGERPRINT_HAL),true)
PRODUCT_PACKAGES += \
    libudfpshandler
endif

$(call soong_config_set,surfaceflinger,udfps_lib,libudfps_extension.xiaomi)

# Enable FOD_ZPOS cflag in the qcom-caf/sm8150 display HAL (HWComposer +
# DRM device layer). With this, SurfaceFlinger's UDFPS overlay layer gets
# tagged via FOD_PRESSED_LAYER_ZORDER on touch, HWComposer relays the bit
# to the DRM atomic plane z_order, sde_plane sets PLANE_PROP_FOD=1, and
# sde_crtc_fod_atomic_check / sde_connector_update_fod_hbm then handle
# the dim layer + HBM-FOD DSI command automatically per-frame. Without
# this Soong var, the whole pipeline is compiled out and HBM-FOD must be
# driven manually (which causes whole-screen brightening since the dim
# layer is never created).
$(call soong_config_set,qtidisplay,udfps,true)
endif
endif

# FM
ifeq ($(TARGET_HAS_FM),true)
PRODUCT_PACKAGES += \
    FM2 \
    libqcomfm_jni \
    qcom.fmradio
endif

# Health
PRODUCT_PACKAGES += \
    android.hardware.health-service.raphael \
    android.hardware.health-service.qti_recovery

# Reactor offline-charging screen
PRODUCT_PACKAGES += \
    reactor_charger_res

# Lineage health HAL (bypass charging in XiaomiParts)
PRODUCT_PACKAGES += \
    vendor.lineage.health-service.default
$(call soong_config_set,lineage_health,charging_control_charging_path,/sys/class/power_supply/battery/charging_enabled)

# HotwordEnrollement app permissions
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/permissions/privapp-permissions-hotword.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/privapp-permissions-hotword.xml

# IFAAService
PRODUCT_PACKAGES += \
    IFAAService

# Init
$(call soong_config_set,libinit,vendor_init_lib,//$(LOCAL_PATH):init_xiaomi_msmnile)

# Input
PRODUCT_PACKAGES += \
    sm8150-tavil-snd-card_Button_Jack.kl \
    uinput-fortsense.kl \
    uinput-fpc.kl \
    uinput-goodix.kl

PRODUCT_PACKAGES += \
    uinput-fortsense.idc \
    uinput-fpc.idc \
    uinput-goodix.idc

# IPACM
PRODUCT_PACKAGES += \
    ipacm \
    IPACM_cfg.xml

# ION
# Android 17's libion is a new implementation without legacy ION support.
# libQSEEComAPI (and with it keymaster, gatekeeper, fingerprint, DRM) still
# allocates through legacy ION; with the new libion QSEECom_start_app() fails
# and the keymaster HAL aborts in a loop, so /data never gets its key and the
# device sits at the boot logo. Select the legacy implementation.
$(call soong_config_set_bool,libion,legacy_impl,true)

# Kernel
PRODUCT_ENABLE_UFFD_GC := true
PRODUCT_SET_DEBUGFS_RESTRICTIONS := true

# Lights
PRODUCT_PACKAGES += \
    android.hardware.light-service.lineage

# LiveDisplay, sdm backend: exposes the panel's QDCM colour modes and picture
# adjustment through libsdm-disp-vndapis (the sm8150 display blob set). The
# HAL's sepolicy comes from device/lineage/sepolicy/qcom via SEPolicy.mk.
PRODUCT_PACKAGES += \
    vendor.lineage.livedisplay-service.sdm

# No LiveDisplay colour profiles: the colour mode (Settings > Display >
# Colors) already selects the panel's QDCM mode through SurfaceFlinger. With
# both, the HAL applied the calibration's default (sRGB) at startup and the two
# settings disagreed. Picture adjustment stays.
$(call soong_config_set_bool,livedisplay_sdm,enable_dm,false)

# LiveDisplay, sysfs backend: sunlight enhancement through the panel's HBM
# command sets, exposed by the raphael-6.12 kernel as the primary DSI
# display's hbm attribute (one of the backend's default SE paths), and
# anti-flicker (DC dimming) through its dc attribute. Picture adjustment
# stays with sdm.
PRODUCT_PACKAGES += \
    vendor.lineage.livedisplay-service.sysfs
$(call soong_config_set_bool,livedisplay_sysfs,enable_se,true)
$(call soong_config_set_bool,livedisplay_sysfs,enable_af,true)

# Memory: mmd sets up zram at boot_completed (replacing the post_boot script's
# setup, same size, compressor and swap priority) and maintains it: pages idle
# 2-4 h are recompressed with zstd, and pages idle 20+ h are written back to a
# loop file on /data (at most 1 GiB a day). Needs CONFIG_ZRAM_MULTI_COMP,
# CONFIG_ZRAM_WRITEBACK and CONFIG_ZRAM_TRACK_ENTRY_ACTIME in the kernel. The
# writeback loop's queue depth comes from a property (the UFS queue depth,
# 31) because the UFS nr_tags sysfs node has no label mmd_setup may read.
PRODUCT_VENDOR_PROPERTIES += \
    mmd.zram.enabled=true \
    mmd.zram.size=50% \
    mmd.zram.comp_algorithm=lz4 \
    mmd.zram.device_priority=32758 \
    mmd.zram.recompression.enabled=true \
    mmd.zram.recompression.algorithm=zstd \
    mmd.zram.writeback.enabled=true \
    mmd.zram.writeback.use_nr_tags_prop=true \
    mmd.zram.writeback.nr_tags=31

# Media configs
PRODUCT_PACKAGES += \
    media_codecs_c2.xml \
    media_codecs_performance_c2.xml

# Codec2 decoders and encoders from LineageOS external/v4l2_codec2 on the
# kernel's standard V4L2 nodes /dev/video8 (decoder) and /dev/video9
# (encoder), served over HIDL as "default"
# (hardware/qcom-caf/sm8150/media/c2-v4l2). As the default store it also
# answers the framework's ION usage mapping, which puts protected input
# buffers on the secure heap for the .secure decoders. media_codecs_c2.xml
# aliases the c2.qti/OMX.qcom names to them.
PRODUCT_SOONG_NAMESPACES += external/v4l2_codec2

PRODUCT_PACKAGES += \
    libc2plugin_store \
    sm8150-c2-v4l2-service

PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.v4l2_codec2.decode_concurrent_instances=16 \
    ro.vendor.v4l2_codec2.decoder.supported.h264=true \
    ro.vendor.v4l2_codec2.decoder.supported.hevc=true \
    ro.vendor.v4l2_codec2.decoder.supported.vp8=true \
    ro.vendor.v4l2_codec2.decoder.supported.vp9=true \
    ro.vendor.v4l2_codec2.decoder.supported.h264.secure=true \
    ro.vendor.v4l2_codec2.decoder.supported.hevc.secure=true \
    ro.vendor.v4l2_codec2.decoder.supported.vp9.secure=true \
    ro.vendor.v4l2_codec2.decoder.supported.mpeg2=true \
    ro.vendor.v4l2_codec2.decoder.supported.mpeg2.secure=true \
    ro.vendor.v4l2_codec2.encode_concurrent_instances=16 \
    ro.vendor.v4l2_codec2.encoder.supported.h264=true \
    ro.vendor.v4l2_codec2.encoder.supported.hevc=true \
    ro.vendor.v4l2_codec2.encoder.supported.heic=true \
    ro.vendor.v4l2_codec2.encoder.supported.vp8=true

# Give Codec2 clients a bufferpool-backed gralloc pool (ION, GRALLOC,
# BUFFERQUEUE; the default leaves GRALLOC out). Without a surface CCodec
# otherwise hands out the basic gralloc pool, whose blocks v4l2_codec2's
# VideoFramePool can't identify: the decoder service crashes.
PRODUCT_VENDOR_PROPERTIES += \
    debug.stagefright.c2-poolmask=458752

# NFC
PRODUCT_PACKAGES += \
    android.hardware.nfc-service.nxp \
    com.android.nfc_extras \
    Tag

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.nfc.hce.xml:$(TARGET_COPY_OUT_ODM)/etc/permissions/sku_nfc/android.hardware.nfc.hce.xml \
    frameworks/native/data/etc/android.hardware.nfc.hcef.xml:$(TARGET_COPY_OUT_ODM)/etc/permissions/sku_nfc/android.hardware.nfc.hcef.xml \
    frameworks/native/data/etc/android.hardware.nfc.uicc.xml:$(TARGET_COPY_OUT_ODM)/etc/permissions/sku_nfc/android.hardware.nfc.uicc.xml \
    frameworks/native/data/etc/android.hardware.nfc.xml:$(TARGET_COPY_OUT_ODM)/etc/permissions/sku_nfc/android.hardware.nfc.xml \
    frameworks/native/data/etc/android.hardware.se.omapi.uicc.xml:$(TARGET_COPY_OUT_ODM)/etc/permissions/sku_nfc/android.hardware.se.omapi.uicc.xml \
    frameworks/native/data/etc/com.android.nfc_extras.xml:$(TARGET_COPY_OUT_ODM)/etc/permissions/sku_nfc/com.android.nfc_extras.xml

# Overlays
PRODUCT_PACKAGES += \
    CarrierConfigOverlayCommon \
    FrameworkResOverlayAngle \
    FrameworkResOverlayCommon \
    LineageDialerOverlayCommon \
    LineageSDKOverlayCommon \
    LineageSettingsOverlayCommon \
    LunarisDolbyOverlayCommon \
    SettingsOverlayCommon \
    SettingsProviderOverlayCommon \
    SystemUIOverlayCommon \
    TelephonyOverlayCommon \
    WifiResourcesOverlayCommon

PRODUCT_ENFORCE_RRO_TARGETS := *

# Partitions
PRODUCT_USE_DYNAMIC_PARTITIONS := true

PRODUCT_PACKAGES += \
    vendor_bt_firmware_mountpoint \
    vendor_dsp_mountpoint \
    vendor_firmware_mnt_mountpoint

# Power
PRODUCT_PACKAGES += \
    android.hardware.power-service.lineage-libperfmgr \
    libqti-perfd-client

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/powerhint.json:$(TARGET_COPY_OUT_VENDOR)/etc/powerhint.json

# Perf
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/task_profiles.json:$(TARGET_COPY_OUT_VENDOR)/etc/task_profiles.json

PRODUCT_SOONG_NAMESPACES += \
    hardware/google/interfaces \
    hardware/google/pixel \
    hardware/google/pixel/pixelstats \
    hardware/google/pixel/power-libperfmgr \
    hardware/google/pixel/thermal \
    hardware/lineage/interfaces/power-libperfmgr \
    hardware/qcom-caf/sm8150 \
    vendor/qcom/opensource/usb/etc

# Public libraries
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/public.libraries.txt:$(TARGET_COPY_OUT_VENDOR)/etc/public.libraries.txt

# QTI fwk-detect
PRODUCT_PACKAGES += \
    libqti_vndfwk_detect.vendor

# RIL
ifneq ($(TARGET_IS_TABLET),true)
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.telephony.cdma.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.telephony.cdma.xml \
    frameworks/native/data/etc/android.hardware.telephony.gsm.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.telephony.gsm.xml
endif

# QTI fwk-detect
PRODUCT_PACKAGES += \
    libvndfwk_detect_jni.qti.vendor # Needed by CNE app

# Rootdir
PRODUCT_PACKAGES += \
    fstab.qcom \
    fstab.qcom.ramdisk \
    fstab.qcom.vendor_ramdisk

PRODUCT_PACKAGES += \
    android_auto_audio.sh \
    init.class_main.sh \
    init.qcom.class_core.sh \
    init.mi.btmac.sh \
    init.qcom.early_boot.sh \
    init.qcom.post_boot.sh \
    init.qcom.sh \
    init.qcom.usb.sh \
    init.qti.chg_policy.sh \
    init.qti.dcvs.sh \
    init.vbmeta_digest.sh \
    usb_compositions.conf

PRODUCT_PACKAGES += \
    init.camera-provider.rc \
    init.qcom.power.rc \
    init.qcom.rc \
    init.qcom.usb.rc \
    init.raphael.android_auto.rc \
    init.recovery.qcom.rc \
    init.target.rc \
    init.vbmeta_digest.rc \
    init.xiaomi.rc \
    ueventd.qcom.rc

# Sensors
PRODUCT_PACKAGES += \
    android.hardware.sensors@1.0-impl-xiaomi \
    android.hardware.sensors@1.0-service

# Soong namespaces
PRODUCT_SOONG_NAMESPACES += \
    $(LOCAL_PATH) \
    hardware/xiaomi

# Telephony
PRODUCT_PACKAGES += \
    ims-ext-common \
    ims_ext_common.xml \
    qti-telephony-hidl-wrapper \
    qti_telephony_hidl_wrapper.xml \
    qti-telephony-utils \
    qti_telephony_utils.xml \
    telephony-ext \
    xiaomi-telephony-stub

PRODUCT_BOOT_JARS += \
    telephony-ext \
    xiaomi-telephony-stub

# Thermal
PRODUCT_PACKAGES += \
    android.hardware.thermal-service.pixel

# USB
PRODUCT_PACKAGES += \
    android.hardware.usb-service.qti \
    android.hardware.usb.gadget-service.qti

# Vendor service manager
PRODUCT_PACKAGES += \
    vndservicemanager

# Vibrator
$(call inherit-product, vendor/qcom/opensource/vibrator/vibrator-vendor-product.mk)

# Wi-Fi
PRODUCT_PACKAGES += \
    android.hardware.wifi-service \
    hostapd \
    libwifi-hal-ctrl \
    libwifi-hal-qcom \
    NcmTetheringOverlay \
    wpa_supplicant \
    wpa_supplicant.conf

PRODUCT_PACKAGES += \
    firmware_WCNSS_qcom_cfg.ini_symlink \
    firmware_wlan_mac.bin_symlink

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/wifi/p2p_supplicant_overlay.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/p2p_supplicant_overlay.conf \
    $(LOCAL_PATH)/wifi/wpa_supplicant_overlay.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/wpa_supplicant_overlay.conf \
    $(LOCAL_PATH)/wifi/WCNSS_qcom_cfg.ini:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/WCNSS_qcom_cfg.ini

# Charger policy daemon hvdcp_opti. Event driven: no wake alarms and no work
# while unplugged. The built file from the vendor tree is used. To build it
# from vendor/qcom/opensource/hvdcp_opti instead, add that repo to the tree and
# export SM8150_OSS_FROM_SOURCE=true.
ifneq ($(SM8150_OSS_FROM_SOURCE),true)
PRODUCT_SOONG_NAMESPACES += vendor/xiaomi/sm8150-common/oss-prebuilts/hvdcp_opti
endif
PRODUCT_PACKAGES += \
    hvdcp_opti

# Inherit the proprietary files
$(call inherit-product, vendor/xiaomi/sm8150-common/sm8150-common-vendor.mk)

# SELinux Treble labeling: known violations tracked, see sepolicy/tracking_list.yaml
PRODUCT_SELINUX_TREBLE_LABELING_TRACKING_LIST_FILE := $(LOCAL_PATH)/sepolicy/tracking_list.yaml

# Graphics: Mesa instead of the Adreno blobs, built from external/mesa (see
# BoardConfigCommon.mk): freedreno OpenGL ES 3.2 and Turnip Vulkan 1.3, installed
# under the Adreno names (libEGL_adreno, vulkan.adreno; ro.hardware.egl/vulkan=adreno)
# and reporting as the Adreno driver (see external/mesa) so games accept the GPU. The Adreno GL/Vulkan blobs
# are gone from proprietary-files.txt (libadreno_utils there is the open-source one).
# The built libraries (and libgpudataproducer) from the vendor tree are used.
# To build them from external/mesa instead, add that repo to the tree and
# export SM8150_OSS_FROM_SOURCE=true (see BoardConfigCommon.mk).
ifneq ($(SM8150_OSS_FROM_SOURCE),true)
PRODUCT_SOONG_NAMESPACES += vendor/xiaomi/sm8150-common/oss-prebuilts/mesa
endif
PRODUCT_PACKAGES += \
    libEGL_adreno \
    libGLESv1_CM_adreno \
    libGLESv2_adreno \
    libgallium_dri \
    vulkan.adreno

# Built from source: libadreno_utils (gralloc, libc2dcolorconvert) from
# hardware/qcom-caf/sm8150/display, libgpudataproducer (Perfetto gpu.counters
# for gpu_counter_producer/AGI, Mesa pps) from external/mesa.
PRODUCT_PACKAGES += \
    libadreno_utils_oss \
    libgpudataproducer

PRODUCT_VENDOR_PROPERTIES += \
    ro.hardware.egl=adreno \
    ro.hardware.vulkan=adreno

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.vulkan.version-1_3.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.version-1_3.xml

# C2D: the open-source libC2D2 (hardware/qcom-caf/sm8150/media/libc2d2, Vulkan
# compute on Turnip, both ABIs) instead of the Adreno C2D blobs. The
# sm8150-c2-venc encoders use it through libc2dcolorconvert.
ifeq ($(wildcard hardware/qcom-caf/sm8150/media/libc2d2/Android.bp),)
$(error sm8150-common: C2D comes from raphael-6-12/android_hardware_qcom_media_sm8150 (libc2d2); update hardware/qcom-caf/sm8150/media)
endif
PRODUCT_PACKAGES += \
    libC2D2
