# Orbit 0.31.1

Orbit 0.31.1 is a security, reliability, and performance release. It upgrades
Telegram's TLS library to OpenSSL 3.5.10 LTS, tightens App Lock and privacy
protections, makes parity repair and document handling safer, and improves
large-vault stability on Android.

## What changed

- **Upgraded Telegram transport security:** Telegram connections now use
  OpenSSL 3.5.10 LTS instead of OpenSSL 1.1.1w.
- **Stronger App Lock and recovery phrase privacy:** Incoming shares, camera
  scans, and update checks wait until you unlock the app; screenshot protection
  applies immediately on cold launch; backward clock changes lock immediately;
  copying your recovery phrase marks the clip sensitive with a 60-second
  auto-clear and hides the phrase when you leave the app; and OCR, PDF, and
  stale update temp files are cleaned up automatically.
- **Safer file intake, playback, and archive handling:** Incoming shares now
  require Android content URIs and reject Orbit's own storage providers;
  playback stays restricted to the private loopback stream; ZIP extraction and
  Office previews enforce streaming byte limits and reject unsafe symlinks;
  Office previews decode once instead of twice; and PDF viewing now uses your
  theme surface color in dark mode.
- **More reliable large vaults and smoother controls:** Orbit moves encrypted
  database work off the main thread with WAL mode on Android, keeps metadata
  compaction working across app restarts, verifies reconstructed parity data
  before saving repairs, improves TDLib chunking/batching and FloodWait
  handling, adds double-tap busy guards on selection actions, bounds gallery
  viewer memory, and adds streaming plus bundled-file support to the offline
  recovery CLI.

## Verification

- Release APK: 57,873,288 bytes (57.9 MB), versionCode 41, versionName 0.31.1,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only (`OpenSSL 3.5.10 1 Dec 2026`,
  16 KB aligned, Full RELRO, NX stack), minSdk 26, targetSdk 34.
- SHA-256 of `Orbit.apk`: 393a636463f1a7a312c4153a0f00e92a0c1f44fae7b8c4b96dc31fc307a4f393
- Built-in credential check: both `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` are present in `lib/arm64-v8a/libapp.so`.
- Full app suite: 911 tests passed, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran under WAL and passed). Recovery CLI: 9/9 tests passed. `flutter analyze`,
  `dart analyze`, `dart format` gate (228 app files), and `flutter build apk
  --debug` clean.
- Not verified live on a physical Android device: OpenSSL 3.5.10 live Telegram
  MTProto/TLS transfers, multi-GB upload/restore, FloodWait timing,
  `NativeDatabase.createInBackground` + WAL startup on Android, `copySensitive`
  clipboard auto-clear, cold-start `FLAG_SECURE`, `BIOMETRIC_STRONG` fallback
  prompt on PIN + weak-face devices, and Media3 hardware playback.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change.
- Same Orbit release signing key as 0.31.0, so updates install in place.
- Android 8.0 or newer and a 64-bit phone are required, as in 0.31.0.
