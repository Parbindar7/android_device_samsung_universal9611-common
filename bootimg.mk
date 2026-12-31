UNILOADER_MAKE := $(abspath prebuilts/build-tools/linux-x86/bin/make)
UNILOADER_DIR ?= kernel/additional/uniloader
UNILOADER_DEFCONFIG ?= $(TARGET_DEVICE)_defconfig
UNILOADER_RAW_DTB ?= $(KERNEL_OUT)/arch/arm64/boot/dts/exynos/exynos9611-$(TARGET_DEVICE).dtb
UNILOADER_CLANG_BIN ?= $(lastword $(sort $(wildcard $(abspath prebuilts/clang/host/linux-x86/clang-r*/bin))))
UNILOADER_BOOT_HDR_VER := 2
UNILOADER_KERNEL_IMAGE ?= $(INSTALLED_KERNEL_TARGET)

$(INSTALLED_BOOTIMAGE_TARGET): $(INSTALLED_KERNEL_TARGET) $(INSTALLED_DTBIMAGE_TARGET) $(MKBOOTIMG) $(AVBTOOL)
	$(hide) rm -rf $(UNILOADER_DIR)/blob/Image $(UNILOADER_DIR)/blob/dtb $(UNILOADER_DIR)/blob/ramdisk
	$(hide) cp $(UNILOADER_KERNEL_IMAGE) $(UNILOADER_DIR)/blob/Image
	$(hide) cp $(UNILOADER_RAW_DTB) $(UNILOADER_DIR)/blob/dtb
	$(hide) $(UNILOADER_MAKE) -C $(UNILOADER_DIR) ARCH=aarch64 LLVM=1 \
		$(if $(UNILOADER_CLANG_BIN),PATH="$(UNILOADER_CLANG_BIN):$$PATH") \
		$(UNILOADER_DEFCONFIG)
	$(hide) $(UNILOADER_MAKE) -C $(UNILOADER_DIR) ARCH=aarch64 LLVM=1 \
		$(if $(UNILOADER_CLANG_BIN),PATH="$(UNILOADER_CLANG_BIN):$$PATH") \
		-j$$(nproc)
	$(hide) $(MKBOOTIMG) \
		--kernel $(UNILOADER_DIR)/uniLoader \
		--dtb $(INSTALLED_DTBIMAGE_TARGET) \
		--header_version $(UNILOADER_BOOT_HDR_VER) \
		--pagesize $(BOARD_KERNEL_PAGESIZE) \
		--base $(BOARD_KERNEL_BASE) \
		--kernel_offset $(BOARD_KERNEL_OFFSET) \
		--ramdisk_offset $(BOARD_RAMDISK_OFFSET) \
		--tags_offset $(BOARD_TAGS_OFFSET) \
		--dtb_offset $(BOARD_DTB_OFFSET) \
		--os_version $(PLATFORM_VERSION) \
		--os_patch_level $(PLATFORM_SECURITY_PATCH) \
		--cmdline "$(strip $(BOARD_KERNEL_CMDLINE))" \
		--output $@
	$(call assert-max-image-size,$@,$(BOARD_BOOTIMAGE_PARTITION_SIZE),raw)
ifeq ($(BOARD_AVB_ENABLE),true)
	$(hide) $(AVBTOOL) add_hash_footer \
		--image $@ \
		--partition_size $(BOARD_BOOTIMAGE_PARTITION_SIZE) \
		--partition_name boot \
		$(INTERNAL_AVB_BOOT_SIGNING_ARGS)
endif

UNILOADER_RECOVERY_DEFCONFIG ?= $(TARGET_DEVICE)_recovery_defconfig
RECOVERY_DLKM_DIR := $(PRODUCT_OUT)/obj/PACKAGING/vendor_ramdisk_fragment-stage-dlkm_intermediates/lib/modules
RECOVERY_DLKM_RAMDISK := $(PRODUCT_OUT)/ramdisk-recovery-dlkm.img

$(INSTALLED_RECOVERYIMAGE_TARGET): $(MKBOOTIMG) $(recovery_ramdisk) $(INSTALLED_KERNEL_TARGET) $(INSTALLED_DTBIMAGE_TARGET) $(INSTALLED_RECOVERY_DTBOIMAGE_TARGET) $(AVBTOOL) | $(INSTALLED_BOOTIMAGE_TARGET)
	$(hide) rm -rf $(PRODUCT_OUT)/obj/PACKAGING/recovery_dlkm_root
	$(hide) mkdir -p $(PRODUCT_OUT)/obj/PACKAGING/recovery_dlkm_root/lib/modules
	$(hide) cp -a $(RECOVERY_DLKM_DIR)/. $(PRODUCT_OUT)/obj/PACKAGING/recovery_dlkm_root/lib/modules/
	$(hide) (cd $(PRODUCT_OUT)/obj/PACKAGING/recovery_dlkm_root && find lib | sort | cpio -o -H newc --quiet | gzip -9) > $(PRODUCT_OUT)/obj/PACKAGING/recovery_dlkm.cpio.gz
	$(hide) cat $(recovery_ramdisk) $(PRODUCT_OUT)/obj/PACKAGING/recovery_dlkm.cpio.gz > $(RECOVERY_DLKM_RAMDISK)
	$(hide) rm -rf $(UNILOADER_DIR)/blob/Image $(UNILOADER_DIR)/blob/dtb $(UNILOADER_DIR)/blob/ramdisk
	$(hide) cp $(UNILOADER_KERNEL_IMAGE) $(UNILOADER_DIR)/blob/Image
	$(hide) cp $(UNILOADER_RAW_DTB) $(UNILOADER_DIR)/blob/dtb
	$(hide) cp $(RECOVERY_DLKM_RAMDISK) $(UNILOADER_DIR)/blob/ramdisk
	$(hide) $(UNILOADER_MAKE) -C $(UNILOADER_DIR) ARCH=aarch64 LLVM=1 \
		$(if $(UNILOADER_CLANG_BIN),PATH="$(UNILOADER_CLANG_BIN):$$PATH") \
		$(UNILOADER_RECOVERY_DEFCONFIG)
	$(hide) $(UNILOADER_MAKE) -C $(UNILOADER_DIR) ARCH=aarch64 LLVM=1 \
		$(if $(UNILOADER_CLANG_BIN),PATH="$(UNILOADER_CLANG_BIN):$$PATH") \
		-j$$(nproc)
	$(hide) $(MKBOOTIMG) \
		--kernel $(UNILOADER_DIR)/uniLoader \
		--dtb $(INSTALLED_DTBIMAGE_TARGET) \
		$(if $(INSTALLED_RECOVERY_DTBOIMAGE_TARGET),--recovery_dtbo $(INSTALLED_RECOVERY_DTBOIMAGE_TARGET)) \
		--header_version 2 \
		--pagesize $(BOARD_KERNEL_PAGESIZE) \
		--base $(BOARD_KERNEL_BASE) \
		--kernel_offset $(BOARD_KERNEL_OFFSET) \
		--ramdisk_offset $(BOARD_RAMDISK_OFFSET) \
		--tags_offset $(BOARD_TAGS_OFFSET) \
		--dtb_offset $(BOARD_DTB_OFFSET) \
		--second_offset $(BOARD_SECOND_OFFSET) \
		--os_version $(PLATFORM_VERSION) \
		--os_patch_level $(PLATFORM_SECURITY_PATCH) \
		--cmdline "$(strip $(BOARD_KERNEL_CMDLINE))" \
		--output $@
	$(hide) rm -f $(UNILOADER_DIR)/blob/ramdisk
	$(call assert-max-image-size,$@,$(BOARD_RECOVERYIMAGE_PARTITION_SIZE),raw)
ifeq ($(BOARD_AVB_ENABLE),true)
	$(hide) $(AVBTOOL) add_hash_footer \
		--image $@ \
		--partition_size $(BOARD_RECOVERYIMAGE_PARTITION_SIZE) \
		--partition_name recovery \
		$(INTERNAL_AVB_RECOVERY_SIGNING_ARGS)
endif
