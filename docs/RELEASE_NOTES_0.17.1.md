# Orbit 0.17.1

Large imports no longer stall at "Estimating" or fail with out of memory.

## Fixed

- **Out of memory on large files.** The parity collector used to keep uploaded parts in memory while waiting for an earlier parallel part to arrive. On a 2.9 GB file, one slow worker let the other race ahead and buffer hundreds of 4 MiB parts. The collector now keeps at most four out-of-order parts (about 17 MiB), then abandons capture and frees them. Finalization downloads only the remaining parts once to build parity, so memory stays flat.
- **No silent full-file hash before upload.** The Android picker now uses a native Storage Access Framework bridge. It streams the chosen document straight into Orbit's staging temp file with a 1 MiB buffer, no fsync, and one fused HMAC-SHA256 pass. The staging row appears immediately with byte progress in the transfer pill, the notification, and Transfers. Upload starts as soon as the copy finishes because the dedup hash is already stored.
- **Hash during ordinary staging copies too.** Local staging copies compute the dedup hash while writing, so uploads from cached files skip the separate pre-hash pass.
- **Staging survives restarts and cancellation.** Picked URIs take a persistable read grant, are saved in the job payload, and resume after process recreation. Cancelling calls the native cancel flag and releases the grant.

## Verified

- 436 tests pass, 2 skipped by design. `flutter analyze` is clean.
- New tests cover URI staging progress, fused dedup hash, zero-download parity, resume after queue recreation, native cancel, and the parity buffer cap with overflow fallback.
- Android 14 x86_64 emulator debug build. A 600 MB file selected through the new native picker showed byte progress from 0 to 94 percent while copying, then uploaded from 0 to completion with no pre-hash wait, and appeared in Library at 600.0 MB. No Flutter errors in logcat.

## Still open

- The native picker and direct streaming stager are Android only. Non-Android test hosts and tests keep the file_picker fallback, which still copies through the plugin before hashing during upload.
- Android share-target imports keep the existing copy-then-upload path; only the in-app picker uses the fused native copy.
- Live Telegram multi-GB upload, FloodWait, resume after process death, and second-device restore remain unproven on a real account.
- Physical arm64 phone proof and the Telegram API Terms answer remain pending.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone. About 37 MB.

## Verify the download

Size. About 37 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `44096dc8e1a0c06fccd214984c22c53d7446c08b02e6ee8ba8622156e0afcdeb`
