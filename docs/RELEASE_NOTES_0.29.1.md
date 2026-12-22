# Orbit 0.29.1

Orbit 0.29.1 hardens remote video playback after a Telegram phrase restore and
keeps every 0.29.0 change.

## What changed

### Remote playback reliability

- `cancelDownloadFile` now sends the TDLib field `only_if_pending: false`
  instead of the unknown `only_active: true` field. Each range download can be
  stopped before the next range starts.
- Media3 loopback HTTP sources now use a 15 second connect timeout and a 120
  second read timeout instead of the 8 second defaults. A range request waits
  for the gateway to fetch ciphertext from Telegram, and the 60 second TDLib
  download timeout now sits below the player timeout.
- The loopback server streams 512 KiB chunks instead of 1 MiB so the first
  frame arrives sooner on slow Telegram connections. Backpressure still bounds
  memory while paused or seeking.
- Keeps the 0.29.0 fix for TDLib `fileDownloadedPrefixSize.size`,
  `download_offset` matching, completed files, and `getRemoteFile` `file_type`.

### 0.29.0 base

- Gallery-style home with search pill, recent photo cards, six category cards
  including Audio, and collections.
- Natural-aspect masonry grid with no blank gaps.
- Restored multi-part video stream test and scripted TDLib range tests.
- Agent guides and refreshed README, site, and screenshots.

## Verification

- Release APK: 55,702,391 bytes (55.7 MB), versionCode 35, versionName 0.29.1,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of `Orbit.apk`:
  `de36e45b98208b7611c7aaf1999364972186e63c37ac9bc014707656ad0ee02a`
- Full app suite on 0.29.1: 827 tests pass, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran and passed). `flutter analyze` clean. Format gate clean (217 files).
- Recovery CLI: 6 tests pass, `dart analyze` clean, format gate clean.
- Debug APK built cleanly.
- Android 14 x86_64 emulator smoke on the signed `0.29.1+35` release APK:
  upgraded in place over `0.29.0+34`, `bmgr backupnow` returned
  `Backup is not allowed`, `large-video.mp4` played smoothly (`0:02 / 0:15`),
  `brief.docx` opened in the previewer, and light/dark home screenshots were
  refreshed in `docs/img/`.
- Not verified on a live Telegram account in this build: restored remote video
  playback, large transfers, process-kill resume, FloodWait, and second-device
  restore.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change
  and no new dependencies.
- Same Orbit release signing key as 0.29.0, so 0.29.0 updates in place.
- Android 8.0 or newer required, as in 0.29.0.
