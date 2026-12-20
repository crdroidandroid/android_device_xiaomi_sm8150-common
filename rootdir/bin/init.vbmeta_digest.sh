#!/vendor/bin/sh
#
# Copyright (C) 2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#
# raphael's bootloader never passes androidboot.vbmeta.digest, so
# ro.boot.vbmeta.digest stays empty while key attestation still reports a
# verified boot hash. Compute the digest the way libavb does (SHA-256 over
# the vbmeta structs of vbmeta and its chained vbmeta_system) and hand it
# to init through vendor.boot.vbmeta.digest.

dir=/dev/block/by-name

struct_len() {
    # AvbVBMetaImageHeader: magic "AVB0", then big-endian u64
    # authentication_data_block_size at 12 and auxiliary_data_block_size at 20.
    hdr=$(head -c 28 "$1" 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
    [ "${hdr:0:8}" = "41564230" ] || return 1
    echo $((256 + 0x${hdr:24:16} + 0x${hdr:40:16}))
}

len=$(struct_len $dir/vbmeta) || exit 0
files="$dir/vbmeta:$len"
if [ -e $dir/vbmeta_system ] && len=$(struct_len $dir/vbmeta_system); then
    files="$files $dir/vbmeta_system:$len"
fi

digest=$(for f in $files; do head -c "${f#*:}" "${f%:*}"; done | sha256sum | cut -d' ' -f1)
[ ${#digest} -eq 64 ] && setprop vendor.boot.vbmeta.digest "$digest"
exit 0
