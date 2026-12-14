#
# Copyright (C) 2021 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

COMMON_PATH := device/xiaomi/sm8150-common

# A/B
ifeq ($(TARGET_IS_VAB),true)
BOARD_MOVE_RECOVERY_RESOURCES_TO_VENDOR_BOOT := true
AB_OTA_UPDATER := true

AB_OTA_PARTITIONS += \
    boot \
    dtbo \
    odm \
    product \
    system \
    system_ext \
    vbmeta \
    vbmeta_system \
    vendor \
    vendor_boot
else
AB_OTA_UPDATER := false
endif

# Architecture
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-2a-dotprod
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := cortex-a76
TARGET_CPU_VARIANT_RUNTIME := cortex-a76

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := cortex-a76
TARGET_2ND_CPU_VARIANT_RUNTIME := cortex-a76

# Build mediaserver and drmserver for both ABIs; ro.zygote (zygote64) picks the 64-bit one
TARGET_DYNAMIC_64_32_DRMSERVER := true
TARGET_DYNAMIC_64_32_MEDIASERVER := true

# Audio
AUDIO_FEATURE_ENABLED_GKI := true
AUDIO_FEATURE_ENABLED_AHAL_EXT := false
AUDIO_FEATURE_ENABLED_DLKM := true
AUDIO_FEATURE_ENABLED_DS2_DOLBY_DAP := false
AUDIO_FEATURE_ENABLED_DTS_EAGLE := false
AUDIO_FEATURE_ENABLED_DYNAMIC_LOG := false
AUDIO_FEATURE_ENABLED_EXTENDED_COMPRESS_FORMAT := true
AUDIO_FEATURE_ENABLED_GEF_SUPPORT := true
AUDIO_FEATURE_ENABLED_HW_ACCELERATED_EFFECTS := false
AUDIO_FEATURE_ENABLED_INSTANCE_ID := true
AUDIO_FEATURE_ENABLED_PROXY_DEVICE := true
AUDIO_FEATURE_ENABLED_SSR := false
BOARD_SUPPORTS_SOUND_TRIGGER := true
BOARD_USES_ALSA_AUDIO := true

# Bootloader
TARGET_BOOTLOADER_BOARD_NAME := msmnile
TARGET_NO_BOOTLOADER := true

# Display
TARGET_GRALLOC_HANDLE_HAS_RESERVED_SIZE := true
TARGET_USES_VULKAN := true

# Mesa (external/mesa = raphael-6-12/android_external_mesa) on the KGSL kernel
# interface: freedreno OpenGL ES (libEGL_adreno, libGLESv*_adreno, libgallium_dri)
# and Turnip Vulkan (vulkan.adreno), both ABIs. Replaces the Adreno GL and
# Vulkan blobs; see msmnile.mk.
BOARD_MESA3D_USES_MESON_BUILD := true
BOARD_MESA3D_GALLIUM_DRIVERS := freedreno
BOARD_MESA3D_VULKAN_DRIVERS := freedreno
# Installed under the Adreno driver names (libEGL_adreno, vulkan.adreno).
BOARD_MESA3D_EGL_LIB_SUFFIX := adreno
BOARD_MESA3D_VK_LIB_SUFFIX_freedreno := adreno
BOARD_MESA3D_MESON_ARGS := -Dfreedreno-kmds=kgsl -Dandroid-strict=false --wrap-mode=nodownload
# GPU render stages in Perfetto/AGI (Turnip + freedreno GL), from Mesa's bundled
# perfetto SDK (subprojects/packagecache), always registered like the stock driver.
# The freedreno datasource is libgpudataproducer (GPU counters for gpu.counters/AGI).
BOARD_MESA3D_MESON_ARGS += -Dperfetto=true -Dallow-fallback-for=perfetto -Ddatasources=freedreno
BOARD_MESA3D_BUILD_LIBGPUDATAPRODUCER := true

# Display
TARGET_DISABLED_UBWC := true
ifeq ($(TARGET_HAS_UDFPS),true)
TARGET_USES_FOD_ZPOS := true
endif

# Filesystem
TARGET_FS_CONFIG_GEN := $(COMMON_PATH)/config.fs

# Kernel
ifeq ($(TARGET_IS_VAB),true)
BOARD_BOOT_HEADER_VERSION := 3
else
BOARD_BOOT_HEADER_VERSION := 2
endif
BOARD_KERNEL_BASE := 0x00000000
BOARD_KERNEL_PAGESIZE := 4096
# raphael-6.12 kernel: its own cmdline, the msm-5.4 knobs do not exist there.
BOARD_KERNEL_CMDLINE := printk.devkmsg=on clk_ignore_unused pd_ignore_unused panic=5 androidboot.hardware=qcom androidboot.memcg=1 swiotlb=2048 androidboot.usbcontroller=a600000.dwc3
BOARD_KERNEL_CMDLINE += androidboot.fstab_suffix=qcom
BOARD_KERNEL_CMDLINE += sysctl.kernel.firmware_config.force_sysfs_fallback=1 log_buf_len=4M firmware_class.path=/vendor/firmware_mnt/image
BOARD_KERNEL_CMDLINE += androidboot.init_fatal_reboot_target=recovery
# GICv3 pseudo-NMIs, so the hard lockup detector can take a backtrace of a CPU
# that is stuck with interrupts masked, and the panic can stop it.
BOARD_KERNEL_CMDLINE += irqchip.gicv3_pseudo_nmi=1 hardlockup_all_cpu_backtrace=1
# Only the boot image keeps the factory EFS copies (fsg, fsc) read-only; the
# live modemst1/2 are writable like stock. The recovery must be able to write every
# partition, so it gets the plain cmdline. mkbootimg uses the last --cmdline.
BOARD_MKBOOTIMG_ARGS := --cmdline "$(BOARD_KERNEL_CMDLINE) androidboot.super_partition=system raphael.ro_parts=fsg,fsc"
BOARD_RECOVERY_MKBOOTIMG_ARGS :=
ifneq ($(TARGET_IS_LEGACY),true)
BOARD_KERNEL_IMAGE_NAME := Image
else
BOARD_KERNEL_IMAGE_NAME := Image.gz
endif
BOARD_INCLUDE_DTB_IN_BOOTIMG := true
BOARD_KERNEL_SEPARATED_DTBO := true
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_RECOVERY_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
TARGET_KERNEL_NO_GCC := true
TARGET_KERNEL_SOURCE := kernel/xiaomi/sm8150
TARGET_KERNEL_CONFIG := raphael_android_defconfig raphael/ksu.config
TARGET_KERNEL_DTB := qcom/sm8150-xiaomi-raphael.dtb qcom/sm8150-xiaomi-raphael-overlay.dtbo

# Build the kernel with the same clang as the standalone AnyKernel3
# releases instead of whatever get_clang_version.py picks, so a prebuilts
# bump can't silently change the kernel toolchain.
TARGET_KERNEL_CLANG_VERSION := r596125

# The "Linux version" banner (/proc/version) embeds the build machine's
# user@host unless told otherwise. Use the project name instead.
TARGET_KERNEL_ADDITIONAL_FLAGS := KBUILD_BUILD_USER=RaphGhost KBUILD_BUILD_HOST=RaphGhost LLVM=1 LLVM_IAS=1

# Media
TARGET_USES_ION := true

# Partitions
BOARD_FLASH_BLOCK_SIZE := 262144 # (BOARD_KERNEL_PAGESIZE * 64)
BOARD_BOOTIMAGE_PARTITION_SIZE := 134217728
BOARD_DTBOIMG_PARTITION_SIZE := 33554432
ifeq ($(TARGET_IS_VAB),true)
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 100663296
else
ifneq ($(TARGET_IS_LEGACY),true)
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 134217728
BOARD_CACHEIMAGE_PARTITION_SIZE := 402653184
else
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 67108864
BOARD_CACHEIMAGE_PARTITION_SIZE := 268435456
endif # !TARGET_IS_LEGACY
BOARD_CACHEIMAGE_FILE_SYSTEM_TYPE := ext4
endif # TARGET_IS_VAB
BOARD_USERDATAIMAGE_FILE_SYSTEM_TYPE := f2fs
BOARD_USES_METADATA_PARTITION := true

SSI_PARTITIONS := product system system_ext
TREBLE_PARTITIONS := odm vendor
ALL_PARTITIONS := $(SSI_PARTITIONS) $(TREBLE_PARTITIONS)

$(foreach p, $(call to-upper, $(SSI_PARTITIONS)), \
    $(eval BOARD_$(p)IMAGE_FILE_SYSTEM_TYPE := ext4))

$(foreach p, $(call to-upper, $(TREBLE_PARTITIONS)), \
    $(eval BOARD_$(p)IMAGE_FILE_SYSTEM_TYPE := erofs))

$(foreach p, $(call to-upper, $(ALL_PARTITIONS)), \
    $(eval TARGET_COPY_OUT_$(p) := $(call to-lower, $(p))))

# Partitions - dynamic
ifneq ($(TARGET_IS_LEGACY),true)
BOARD_SUPER_PARTITION_SIZE := 9126805504
BOARD_QTI_DYNAMIC_PARTITIONS_SIZE := 9122611200 # (BOARD_SUPER_PARTITION_SIZE - 4MiB)
else
BOARD_SUPER_PARTITION_SIZE := 6442450944
BOARD_QTI_DYNAMIC_PARTITIONS_SIZE := 6438256640 # (BOARD_SUPER_PARTITION_SIZE - 4MiB)
BOARD_SUPER_PARTITION_BLOCK_DEVICES := system vendor cust
BOARD_SUPER_PARTITION_SYSTEM_DEVICE_SIZE := 3758096384
BOARD_SUPER_PARTITION_VENDOR_DEVICE_SIZE := 1610612736
BOARD_SUPER_PARTITION_CUST_DEVICE_SIZE := 1073741824
BOARD_SUPER_PARTITION_METADATA_DEVICE := system
endif # !TARGET_IS_LEGACY
BOARD_SUPER_PARTITION_GROUPS := qti_dynamic_partitions
BOARD_QTI_DYNAMIC_PARTITIONS_PARTITION_LIST := $(ALL_PARTITIONS)

# Partitions - reserved size
# Builds without GApps keep free space in product/system/system_ext so
# GApps can be flashed later. LineageOS-based ROMs keep the sizes in
# vendor/lineage (keyed on WITH_GMS), Infinity-X in vendor/infinity (keyed
# on WITH_GAPPS).
# Sizes measured for Android 17: MindTheGapps 1.06 GB and NikGapps core/basic
# 0.3/0.6 GB install to product, BiTGApps to system. Split the room so both
# fit; the total is what the ROM defaults reserve (only product), so super
# still has room. Set first: the ROM files only use ?=.
ifneq ($(wildcard vendor/infinity/config/BoardConfigReservedSize.mk),)
RAPHAEL_BUILDS_GAPPS := $(WITH_GAPPS)
else
RAPHAEL_BUILDS_GAPPS := $(WITH_GMS)
endif
# RAPHAEL_SSI_EROFS := true builds system, system_ext and product as erofs
# (lz4hc, read-only, smaller), as on PenguinOS; vendor and odm already are.
# Only for builds that ship GApps: nothing is flashed into them later and
# they need no ext4 headroom. Off by default until flash-tested on each ROM.
# DerpFest ships GApps and was flash-tested with erofs (build 53, incl. a
# dirty update from an ext4 build), so it is on by default there. Rising and
# Infinity build from this branch too and stay ext4 until tested.
ifneq ($(wildcard vendor/lineage/config/derpfest.mk),)
RAPHAEL_SSI_EROFS ?= true
endif
ifeq ($(RAPHAEL_SSI_EROFS),true)
ifeq ($(RAPHAEL_BUILDS_GAPPS),true)
$(foreach p, $(call to-upper, $(SSI_PARTITIONS)), \
    $(eval BOARD_$(p)IMAGE_FILE_SYSTEM_TYPE := erofs))
else
$(warning RAPHAEL_SSI_EROFS is only for builds with GApps; keeping ext4)
endif
endif
ifeq (,$(filter true,$(RAPHAEL_BUILDS_GAPPS) $(WITHOUT_RESERVED_SIZE)))
BOARD_PRODUCTIMAGE_PARTITION_RESERVED_SIZE ?= 1258291200
BOARD_PRODUCTIMAGE_EXTFS_INODE_COUNT ?= -1
BOARD_SYSTEMIMAGE_PARTITION_RESERVED_SIZE ?= 629145600
BOARD_SYSTEMIMAGE_EXTFS_INODE_COUNT ?= -1
endif
-include vendor/lineage/config/BoardConfigReservedSize.mk
-include vendor/infinity/config/BoardConfigReservedSize.mk

# Platform
BOARD_USES_QCOM_HARDWARE := true
TARGET_BOARD_PLATFORM := msmnile

# Properties
TARGET_ODM_PROP += $(COMMON_PATH)/odm.prop
TARGET_PRODUCT_PROP += $(COMMON_PATH)/product.prop
TARGET_SYSTEM_PROP += $(COMMON_PATH)/system.prop
TARGET_VENDOR_PROP += $(COMMON_PATH)/vendor.prop
ifneq ($(TARGET_IS_TABLET),true)
TARGET_VENDOR_PROP += $(COMMON_PATH)/vendor_phone.prop
endif

# Recovery
BOARD_INCLUDE_RECOVERY_DTBO := true
ifeq ($(TARGET_IS_VAB),true)
TARGET_RECOVERY_FSTAB := $(COMMON_PATH)/rootdir/etc/fstab_AB.qcom
else ifneq ($(TARGET_IS_LEGACY),true)
TARGET_RECOVERY_FSTAB := $(COMMON_PATH)/rootdir/etc/fstab_dynamic.qcom
else
TARGET_RECOVERY_FSTAB := $(COMMON_PATH)/rootdir/etc/fstab_legacy.qcom
endif
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true

# Releasetools
TARGET_RELEASETOOLS_EXTENSIONS := $(COMMON_PATH)

# RIL
ENABLE_VENDOR_RIL_SERVICE := true

# Rootdir
ifeq ($(TARGET_IS_VAB),true)
SOONG_CONFIG_XIAOMI_MSMNILE_PARTITION_SCHEME := vab
else ifneq ($(TARGET_IS_LEGACY),true)
SOONG_CONFIG_XIAOMI_MSMNILE_PARTITION_SCHEME := dynamic
else
SOONG_CONFIG_XIAOMI_MSMNILE_PARTITION_SCHEME := legacy
endif

# Security patch level
VENDOR_SECURITY_PATCH := 2024-10-01

# Sepolicy
include device/qcom/sepolicy_vndr/SEPolicy.mk
include device/lineage/sepolicy/libion/sepolicy.mk
include device/lineage/sepolicy/libperfmgr/sepolicy.mk
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/private
SYSTEM_EXT_PUBLIC_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/public
BOARD_VENDOR_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/vendor
# Label /proc/sys/vm/dirty_{background_,}bytes for init.rc, unless the ROM's
# own sepolicy already does (Infinity X and RisingOS do, DerpFest doesn't): a
# second genfscon for the same path stops the policy build.
ifeq ($(shell grep -qs 'sys/vm/dirty_bytes' device/lineage/sepolicy/common/private/genfs_contexts && echo yes),)
BOARD_VENDOR_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/vendor-dirty
endif
BUILD_BROKEN_VENDOR_PROPERTY_NAMESPACE := true

# Soong
SOONG_CONFIG_NAMESPACES += XIAOMI_MSMNILE
SOONG_CONFIG_XIAOMI_MSMNILE := \
    PARTITION_SCHEME

SOONG_CONFIG_XIAOMI_MSMNILE_PARTITION_SCHEME ?= dynamic

# Treble
BOARD_VNDK_VERSION := current

# Verified Boot
BOARD_AVB_ENABLE := true
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --flags 3
BOARD_AVB_RECOVERY_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_RECOVERY_ALGORITHM := SHA256_RSA4096
BOARD_AVB_RECOVERY_ROLLBACK_INDEX := 1
BOARD_AVB_RECOVERY_ROLLBACK_INDEX_LOCATION := 1
ifneq ($(TARGET_IS_LEGACY),true)
BOARD_AVB_VBMETA_SYSTEM := $(SSI_PARTITIONS)
BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := SHA256_RSA4096
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX_LOCATION := 1
endif
ifeq ($(TARGET_IS_VAB),true)
BOARD_MOVE_GSI_AVB_KEYS_TO_VENDOR_BOOT := true
endif

# VINTF
# += keeps the matrices product makefiles add (hardware/dolby).
DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE += \
    hardware/qcom-caf/common/vendor_framework_compatibility_matrix.xml \
    hardware/xiaomi/vintf/xiaomi_framework_compatibility_matrix.xml
DEVICE_MANIFEST_FILE += $(COMMON_PATH)/manifest.xml
ifeq ($(TARGET_HAS_FM),true)
DEVICE_MANIFEST_FILE += $(COMMON_PATH)/manifest_fm.xml
endif
ifneq ($(TARGET_IS_TABLET),true)
DEVICE_MANIFEST_FILE += $(COMMON_PATH)/manifest_phone.xml
endif
DEVICE_MATRIX_FILE += hardware/qcom-caf/common/compatibility_matrix.xml
ODM_MANIFEST_SKUS += nfc
ODM_MANIFEST_NFC_FILES := $(COMMON_PATH)/manifest_nfc.xml

# Wi-Fi
BOARD_WLAN_DEVICE := qcwcn
BOARD_HOSTAPD_DRIVER := NL80211
BOARD_HOSTAPD_PRIVATE_LIB := lib_driver_cmd_$(BOARD_WLAN_DEVICE)
BOARD_WPA_SUPPLICANT_DRIVER := NL80211
BOARD_WPA_SUPPLICANT_PRIVATE_LIB := lib_driver_cmd_$(BOARD_WLAN_DEVICE)
WIFI_DRIVER_DEFAULT := qca_cld3
WIFI_DRIVER_STATE_CTRL_PARAM := "/dev/wlan"
WIFI_DRIVER_STATE_OFF := "OFF"
WIFI_DRIVER_STATE_ON := "ON"
WIFI_HIDL_FEATURE_AWARE := true
WIFI_HIDL_FEATURE_DUAL_INTERFACE := true
WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true
WPA_SUPPLICANT_VERSION := VER_0_8_X

# Inherit the proprietary files
include vendor/xiaomi/sm8150-common/BoardConfigVendor.mk
