# Orbit 0.34.0

Orbit 0.34.0 adds an authenticated Safe Folder, SD card file picking,
multi-folder auto-sync, local storage cleanup after Telegram backup, and fixes
for file renaming and video player volume and gesture controls.

## What changed

- **Safe Folder:** Move sensitive files and folders into Safe Folder behind
  your phone's PIN, pattern, or biometric lock. Items stay hidden from normal
  library, Recent, category, Search, Favorites, and Tags views, including files
  inside protected folders. Safe Folder blocks screenshots while open, browses
  protected folders inside the lock boundary, and re-locks (closing any open
  viewer or sheet) when you leave the app.
- **Local storage cleanup after Telegram backup:** Free up local encrypted
  copies stored on your phone from Storage or automatically after backups
  finish. Your Telegram backup stays intact, and files stream or download on
  demand.
- **Multi-folder auto-sync:** Add multiple device folders to scan for new files
  when Orbit opens, optionally include documents and audio alongside photos and
  videos, and run a manual sync from Settings > Backup.
- **SD card picking:** Removable SD cards and external storage roots are now
  surfaced in the Android file picker with fallbacks for storage providers that
  omit metadata or plain streams, plus clear errors when a file cannot be read.
- **Safer file renaming:** Renaming a file keeps its original extension if
  omitted, resolves duplicate sibling names automatically, preserves cached
  thumbnails on same-extension renames, and avoids placeholder flashes.
- **Video player volume and gestures:** Volume drags and the mute button now
  follow and adjust your phone's real media volume so the indicator matches
  what you hear even when the phone starts muted. Vertical swipes lock to
  brightness (left) and volume (right); horizontal swipes lock to seeking.

## Verification

- Release APK is built, signed (`CN=Orbit`), verified (arm64-v8a and x86_64,
  `libtdjson.so` arm64 only, bundled Telegram credentials present), and
  published by `.github/workflows/release.yml` on tag `v0.34.0`.
- PR #79 CI checks green on head `00e5cc9`: `lint`, `gitleaks`, `cli`, `build`,
  `app-test (0)`, `app-test (1)`, `test`, `CodeQL`, and all three `analyze`
  jobs (`actions`, `javascript-typescript`, `java-kotlin`).
- Local checks: `dart format` clean, `flutter analyze` clean, full
  `flutter test --concurrency=1` green (1,035 passed, 23 skipped before final
  CodeRabbit follow-ups), targeted Safe Folder / Library / Thumbnail / L10n
  suites green after follow-ups, and `flutter build apk --debug` succeeded.
- Android emulator E2E checked: Safe Folder auth/re-lock/timeline UI/selection
  remove, rename extension and collision handling, muted `STREAM_MUSIC` volume
  and scrub gestures, virtual FAT32 SD card import, SAF multi-folder auto-sync,
  live Telegram migration and upload, and local copy cleanup (13.4 MB → 0 B).
- Not verified live on a physical ARM64 Android device: hardware biometrics,
  physical removable SD cards and OEM SAF providers, large multi-GB Telegram
  uploads, process-kill resume, and FloodWait handling.
