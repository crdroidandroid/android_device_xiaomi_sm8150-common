#
# SPDX-License-Identifier: Apache-2.0
#

ifeq ($(TARGET_DEVICE),raphael)

# The boot kernel has BTF for Android 17 QPR2, and with it the kernel and the recovery
# ramdisk do not fit in the memory the bootloader loads them to. Build the recovery its
# own kernel from the same source, with the recovery fragment.
RECOVERY_KERNEL_OUT := $(TARGET_OUT_INTERMEDIATES)/RECOVERY_KERNEL_OBJ
RECOVERY_KERNEL := $(RECOVERY_KERNEL_OUT)/arch/arm64/boot/$(BOARD_KERNEL_IMAGE_NAME)
RECOVERY_KERNEL_CONFIGS := $(addprefix $(TARGET_KERNEL_SOURCE)/arch/arm64/configs/, \
    raphael_android_defconfig raphael/recovery.config)

# These macros are from vendor/lineage/build/tasks/kernel.mk.
$(RECOVERY_KERNEL): $(PRODUCT_OUT)/kernel $(RECOVERY_KERNEL_CONFIGS)
	mkdir -p $(RECOVERY_KERNEL_OUT)
	$(call make-kernel-config,$(RECOVERY_KERNEL_OUT),$(RECOVERY_KERNEL_CONFIGS))
	$(call internal-make-kernel-target,$(RECOVERY_KERNEL_OUT),$(BOARD_KERNEL_IMAGE_NAME))
	touch $@

# mkbootimg uses the last --kernel.
$(PRODUCT_OUT)/recovery.img: $(RECOVERY_KERNEL)
BOARD_RECOVERY_MKBOOTIMG_ARGS += --kernel $(RECOVERY_KERNEL)

endif
