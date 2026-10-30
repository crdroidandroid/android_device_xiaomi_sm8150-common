#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Generate camera_locks.inc from com.qti.chi.override.so.

usage: gen_camera_locks.py <com.qti.chi.override.so> <out-dir> [test-arrays.inc]   (rerun when the blob changes)

The blob keeps 17 perf-lock types as {int *list, int count} pairs at 0x23c6f0 (type order =
PerfLockType) and the matching type names ("PERF_LOCK_...") as a pointer array at 0x127d58.
The shim recognises a lock by an FNV-1a 64 hash of the int list, so locks with equal size but
different content stay distinct. The optional third argument also writes the raw lists for the
host tests.
"""
import hashlib, struct, sys

SHA256 = "23a5561ee8508b6715956a6c8d6bc7a5114a0bdddbee5db050177ecb33cc7ff0"
TABLE = 0x23C6F0   # {list, count} pairs
NAMES = 0x127D58   # char *[17], same order
DATA_VA, DATA_OFF = 0x129578, 0x128578  # .data; everything below it has VA == file offset

# PerfLockType -> (name, kind, AIDL enum). kind None = recognised type, no hint.
TYPES = [
    ("OPEN_CAMERA", "BOOST", "CAMERA_LAUNCH"),
    ("CLOSE_CAMERA", None, None),
    ("SNAPSHOT_CAPTURE", "BOOST", "CAMERA_SHOT"),
    (None,) * 3, (None,) * 3, (None,) * 3, (None,) * 3, (None,) * 3,  # perf_hint ids, not lists
    ("START_PREVIEW", "MODE", "CAMERA_STREAMING_LOW"),
    ("BOKEH_PREVIEW", "MODE", "CAMERA_STREAMING_LOW"),
    ("FRONT_BOKEH_PREVIEW", "MODE", "CAMERA_STREAMING_LOW"),
    ("FHD_30FPS_RECORDING", "MODE", "CAMERA_STREAMING_LOW"),
    ("UHD_30FPS_RECORDING", "MODE", "CAMERA_STREAMING_HIGH"),
    ("FHD_60FPS_RECORDING", "MODE", "CAMERA_STREAMING_MID"),
    ("UHD_60FPS_RECORDING", "MODE", "CAMERA_STREAMING_HIGH"),
    ("FHD_120FPS_RECORDING", "MODE", "CAMERA_STREAMING_MID"),
    ("HD_240FPS_RECORDING", "MODE", "CAMERA_STREAMING_LOW"),
]


def fnv1a64(ints):
    h = 0xCBF29CE484222325
    for b in struct.pack("<%dI" % len(ints), *ints):
        h = ((h ^ b) * 0x100000001B3) & (2**64 - 1)
    return h


def off(va):
    return va - (DATA_VA - DATA_OFF) if va >= DATA_VA else va


def main(blob, out, arrays_out=None):
    d = open(blob, "rb").read()
    assert hashlib.sha256(d).hexdigest() == SHA256, "unexpected blob; re-verify TABLE/NAMES/TYPES"

    def cstr(va):
        o = off(va)
        return d[o:d.index(b"\0", o)].decode()

    inc, seen, arrays = {}, {}, []
    for i, (name, kind, hint) in enumerate(TYPES):
        # the blob's own name table must agree with our index -> name mapping
        blob_name = cstr(struct.unpack_from("<Q", d, off(NAMES) + 8 * i)[0])
        ptr, cnt = struct.unpack_from("<QQ", d, off(TABLE + i * 16))
        if name is None:
            assert cnt == 1 and ("POWER_HINT" in blob_name or blob_name == "Unknown"), (i, blob_name)
            continue
        assert blob_name == "PERF_LOCK_" + name, (i, blob_name, name)
        ints = list(struct.unpack_from("<%dI" % cnt, d, off(ptr)))
        h = fnv1a64(ints)
        # identical content may only map to the same action (BOKEH/FRONT_BOKEH do)
        assert seen.setdefault(h, (kind, hint)) == (kind, hint), name
        arrays.append("{\"%s\", {%s}},\n" % (name, ",".join(map(str, ints))))
        if kind:
            inc.setdefault(h, [kind, hint, []])[2].append(name)
    open(out + "/camera_locks.inc", "w").write("".join(
        "LOCK(0x%016xull, %s, %s) /* %s */\n" % (h, k, v, "/".join(n)) for h, (k, v, n) in sorted(inc.items())))
    if arrays_out:
        open(arrays_out, "w").write("".join(arrays))


if __name__ == "__main__":
    main(*sys.argv[1:4])
