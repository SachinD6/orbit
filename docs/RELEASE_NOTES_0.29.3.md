# Orbit 0.29.3

Orbit 0.29.3 makes first-run onboarding Telegram-only and adds an in-app way
to move existing local vaults into your own private Telegram channel. It also
includes every 0.29.2 change.

## What changed

### Simpler Telegram-only onboarding

- Welcome now has one clear primary action, **Sign in with Telegram**, and a
  quiet **Restore vault** link for existing backups. The local-only Create
  vault option is gone from normal builds.
- After phone/code sign-in, the confirmation screen says **You're connected**
  and offers **Create new vault** or **Restore existing vault**, so returning
  users are never silently given an empty vault.
- The bundled-credential phone flow stays free of API and encryption jargon
  and shows only a simple "Orbit is not affiliated with Telegram" line.
- Sign-in closes its TDLib client before handing control back, avoiding a
  second-client race, and a failed bundled connection offers Retry.

### Settings > Telegram backup for existing local vaults

- Existing local vaults from earlier versions stay readable. Settings now
  shows **Back up to Telegram**, which signs in with phone number and code,
  creates a private channel, uploads the vault's encrypted parts, and keeps
  the same recovery phrase and file tree.
- Transfers are frozen for the snapshot so an active upload cannot create an
  inconsistent backup.
- A pending-restore flag makes the switch recoverable if the app is killed
  after credentials are committed; reopening restores the Telegram part refs
  into the local database.
- The migration keeps the local vault intact on cancellation or failure and
  reports that it is still local.

### 0.29.2 base

- Official builds include Orbit's Telegram API credentials, so users enter
  phone number and code instead of API ID and hash.
- Remote video/audio playback fixes, gallery home, natural-aspect masonry
  grids, built-in viewers, and all earlier features remain.

## Verification

- Release APK: 55,733,071 bytes (55.7 MB), versionCode 37, versionName 0.29.3,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of locally built `Orbit.apk`:
  `a1a36e1aeb8ce9170142401d7489b54151d03f48c301cd54a4b39590d98176c9`
- Built-in credential check: both `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` values are present in
  `lib/arm64-v8a/libapp.so`.
- Full app suite on 0.29.3: 847 tests pass, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran and passed). `flutter analyze` clean; `dart format` gate clean (221 app
  files). Recovery CLI: 6 tests pass, `dart analyze` clean, format gate clean.
- Migration tests with real SQLCipher cover single files, copies, bundled
  files, multi-part files, clean reopen, crash-recovery reopen, local-open
  stale-flag clearing, and transfer-queue freeze/thaw.
- Android 14 x86_64 emulator smoke on the signed release APK installed fresh
  and reported versionName `0.29.3`, versionCode 37; Welcome showed only
  **Sign in with Telegram** and **Restore vault**; `bmgr backupnow` returned
  `Backup is not allowed`. `docs/img/welcome.png` was refreshed from this
  build.
- Not verified live: completing phone/code sign-in, arm64 release Telegram
  sign-in on a physical phone, real local-vault-to-Telegram migration against
  TDLib, large transfers, process-kill resume, FloodWait, second-device
  restore, and restored remote video playback.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change
  and no new dependencies.
- Same Orbit release signing key as 0.29.2, so 0.29.2 updates in place.
- Android 8.0 or newer required, as in 0.29.2.
