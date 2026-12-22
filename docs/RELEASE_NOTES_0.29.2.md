# Orbit 0.29.2

Orbit 0.29.2 makes Telegram sign-in one tap for normal users by bundling
Orbit's Telegram API credentials into official builds. It also includes every
0.29.1 remote playback fix and 0.29.0 change.

## What changed

### Phone-only Telegram sign-in in official builds

- Official builds read `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` at build time through `--dart-define-from-file`.
  Values come from GitHub Actions repository secrets, never from git.
- Tapping **Sign in with Telegram** now skips the API ID and API hash fields
  and goes straight to phone number, code, and 2FA password. The account
  credentials are saved only after TDLib reaches ready, as before.
- Builds made from source without those defines keep the existing manual API
  credentials step.
- The release workflow fails before building when either secret is missing,
  writes the temporary defines file with owner-only permissions under
  `$RUNNER_TEMP`, and deletes it after the APK build.
- `api_hash` is an app identifier that ships inside any Telegram client and
  can be extracted from the APK. GitHub secrets keep it out of git and CI
  logs, not out of the installed app. If abused, register a new Telegram API
  app, update both secrets, and publish a new build.

### 0.29.1 base

- Remote playback reliability after a Telegram phrase restore:
  `cancelDownloadFile` sends `only_if_pending: false`, Media3 loopback HTTP
  uses 15 second connect and 120 second read timeouts, and stream chunks are
  512 KiB. Includes the 0.29.0 TDLib prefix and range fixes.
- Gallery home, natural-aspect masonry grids with no gaps, and built-in
  viewers for images, video, audio, PDF, Office, OpenDocument, EPUB, SVG,
  text, and ZIP files.

## Verification

- Release APK: 55,703,367 bytes (55.7 MB), versionCode 36, versionName 0.29.2,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of locally built `Orbit.apk`:
  `69e1daff6c867824aacb43456bd77e9de714009909ea513bbc00bc3b7fb8d5f2`
- Built-in credential check: both `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` values are present in the built
  `lib/arm64-v8a/libapp.so`.
- Full app suite on 0.29.2: 829 tests pass, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran and passed). `flutter analyze` clean; `dart format` gate clean (218 app
  files). Recovery CLI: 6 tests pass, `dart analyze` clean, format gate clean.
- Android 14 x86_64 emulator smoke: the signed release APK installed and
  reported versionName `0.29.2`, versionCode 36; `bmgr backupnow` returned
  `Backup is not allowed`. A debug x86_64 build with the same Telegram API
  defines installed fresh, tapped **Sign in with Telegram**, and TDLib
  accepted the embedded credentials and showed **Enter your phone number**
  directly with no API ID or API hash fields.
- Not verified live: completing phone/code sign-in with a Telegram account,
  arm64 release Telegram sign-in on a physical phone, large transfers,
  process-kill resume, FloodWait, second-device restore, and restored remote
  video playback.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change
  and no new dependencies.
- Same Orbit release signing key as 0.29.1, so 0.29.1 updates in place.
- Android 8.0 or newer required, as in 0.29.1.
