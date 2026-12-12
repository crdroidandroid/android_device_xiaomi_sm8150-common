#!/usr/bin/env -S PYTHONPATH=../../../tools/extract-utils python3
#
# SPDX-FileCopyrightText: 2024 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

from extract_utils.fixups_blob import (
    blob_fixup,
    blob_fixups_user_type,
)
from extract_utils.fixups_lib import (
    lib_fixups,
    lib_fixups_user_type,
)
from extract_utils.main import (
    ExtractUtils,
    ExtractUtilsModule,
)

def hwdap_parameterized_off(ctx, file, file_path, *args, **kwargs):
    # 1. QdspDriver::QdspDriver() sets "hard bypass supported" with mov.w r6, #0x100. With 0, init() picks
    #    parameterized OFF: the DAP module stays enabled, off = the DMS's neutral set (device 0), and every
    #    output change re-commits the current on/off set (hard bypass only switched the module on the current
    #    device).
    # 2. The DMS's off set keeps the regulator (aron) on and only clears arde. A hook in QdspDriver::setParam
    #    (0xb1c6: bl 0xbea8) stores device-0 arde into aron instead, so "off" switches the regulator off too.
    #    The hook code replaces QdspDriver::setPreferredOffType (0xbea4, now "return 0"; only reached through
    #    effect param 0x13). Assembly source: raphael-6-12/notes tools/dolby/hwdap_regoff.s.
    with open(file_path, 'rb') as f:
        data = bytearray(f.read())
    for off, old, new in (
        (0x9356, '4ff48076', '4ff00006'),
        (0xA1C6, '1546cdf818b0', '00f06ffe00bf'),
        (0xAEA4, 'b0b582b0', '00207047'),
    ):
        assert data[off:off + len(old) // 2] == bytes.fromhex(old), (file_path, hex(off))
        data[off:off + len(new) // 2] = bytes.fromhex(new)
    hook = bytes.fromhex('1546cdf818b0bbf1000f09d140f6f70cc0f2010c654503d140f6f405c0f201057047')
    data[0xAEA8:0xAEA8 + len(hook)] = hook
    with open(file_path, 'wb') as f:
        f.write(data)


blob_fixups: blob_fixups_user_type = {
    'vendor/etc/init/android.hardware.drm@1.3-service.widevine.rc': blob_fixup()
        .regex_replace(r'writepid.*', 'task_profiles ProcessCapacityHigh HighPerformance'),
    'vendor/etc/init/android.hardware.neuralnetworks@1.3-service-qti.rc': blob_fixup()
        .regex_replace(r'writepid.*', 'task_profiles NNApiHALPerformance'),
    'vendor/etc/init/init.mi_thermald.rc': blob_fixup()
        .regex_replace('.*seclabel u:r:mi_thermald:s0\n', ''),
    'vendor/etc/init/vendor.qti.media.c2@1.0-service.rc': blob_fixup()
        .regex_replace(r'writepid.*', 'task_profiles ProcessCapacityHigh HighPerformance'),
    'vendor/bin/hw/vendor.dolby.hardware.dms@2.0-service': blob_fixup()
        .add_needed('libdolby_ahandler_shim.so'),
    'vendor/etc/seccomp_policy/atfwd@2.0.policy': blob_fixup()
        .add_line_if_missing('gettid: 1'),
    'vendor/lib/soundfx/libhwdap.so': blob_fixup()
        .call(hwdap_parameterized_off),
    'vendor/lib64/mediadrm/libwvdrmengine.so': blob_fixup()
        .add_needed('libcrypto_shim.so'),
    'vendor/lib64/libwvhidl.so': blob_fixup()
        .add_needed('libcrypto_shim.so'),
    'vendor/lib64/libsnapdragoncolor-manager.so': blob_fixup()
        .replace_needed('libtinyxml2.so', 'libtinyxml2-v34.so'),
}  # fmt: skip


def lib_fixup_vendor_suffix(lib: str, partition: str, *args, **kwargs):
    return f'{lib}_{partition}' if partition == 'vendor' else None


lib_fixups: lib_fixups_user_type = {
    **lib_fixups,
    (
        'com.qualcomm.qti.dpm.api@1.0',
        'libmmosal',
        'vendor.qti.hardware.fm@1.0',
        'vendor.qti.imsrtpservice@3.0',
    ): lib_fixup_vendor_suffix,
}

namespace_imports = [
    'device/xiaomi/sm8150-common',
    'hardware/qcom-caf/sm8150',
    'hardware/qcom-caf/wlan',
    'hardware/xiaomi',
    'vendor/qcom/opensource/commonsys-intf/display',
    'vendor/qcom/opensource/commonsys/display',
    'vendor/qcom/opensource/dataservices',
    'vendor/qcom/opensource/display',
]

module = ExtractUtilsModule(
    'sm8150-common',
    'xiaomi',
    blob_fixups=blob_fixups,
    lib_fixups=lib_fixups,
    namespace_imports=namespace_imports,
)

module.add_proprietary_file('proprietary-files-fm.txt').add_copy_files_guard(
    'TARGET_HAS_FM', 'true'
)

module.add_proprietary_file('proprietary-files-phone.txt').add_copy_files_guard(
    'TARGET_IS_TABLET', 'true', invert=True
)

if __name__ == '__main__':
    utils = ExtractUtils.device(module)
    utils.run()
