# libqti-perfd-client

Open replacement for the QTI perf client. Camera (CHI, `com.qti.chi.override.so`)
`dlopen`s `libqti-perfd-client.so` and requests performance as raw `perf_lock_acq`
resource lists. The stock chain (perf HAL + resource XMLs) writes kernel nodes the
6.12 kernel lacks, and Lineage's stub ignores the requests, so camera got no hints.

This library recognises the camera's 11 lock arrays by content (FNV-1a hash,
`camera_locks.inc`) and calls the Power HAL (`libperfmgr`), whose
`powerhint.json` defines the `CAMERA_*` hints:

| camera lock | Power HAL call |
|---|---|
| OPEN_CAMERA | `setBoost(CAMERA_LAUNCH)` |
| SNAPSHOT_CAPTURE | `setBoost(CAMERA_SHOT)` |
| preview, bokeh, FHD30, HD240 | `setMode(CAMERA_STREAMING_LOW)` |
| FHD60, FHD120 | `setMode(CAMERA_STREAMING_MID)` |
| UHD30, UHD60 | `setMode(CAMERA_STREAMING_HIGH)` |

Behaviour worth knowing:

- Modes stay on until the camera releases its lock. Boosts pass duration 0, so the
  `Duration` in `powerhint.json` decides (libperfmgr lets a caller duration override it).
- Streaming levels are exclusive: only the highest live level (HIGH > MID > LOW) is on,
  because the levels write the same nodes and libperfmgr gives the first-listed value priority.
- On every new connection to the Power HAL (first camera lock in the process, or after the HAL
  restarted) all three streaming modes are switched off first, so a camera provider that died
  mid-recording cannot leave one on. A crash while a mode is held is still not noticed until
  the next camera session.
- The service lookup is retried at most once per second while the HAL is down.
- Every other lock (goodix, cnss-daemon, SNPE, thermal-engine, ...) gets the same answers as
  the Lineage stub.

`powerhint.json` note: libperfmgr treats the order of a node's `Values` as priority (first wins),
so camera values must sit at their sorted position, not at the end of the list.

IPower is called through `libbinder_ndk` (frozen AIDL: `setMode` = transaction 1,
`setBoost` = 3, both oneway), so no `android.hardware.power-V*-ndk` dependency.

`camera_locks.inc` is generated from the blob: `./gen_camera_locks.py <com.qti.chi.override.so> .`
Rerun it when `com.qti.chi.override.so` changes. The script checks the blob's SHA-256 and that
the blob's own type-name table agrees with its index mapping.
Host tests (`make test`), the arm64 build and the on-device camera test kit live in the 6.12
project's `oss/libqti-perfd-client`, which builds this directory as the only copy.
