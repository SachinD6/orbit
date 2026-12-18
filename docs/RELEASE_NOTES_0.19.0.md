# Orbit 0.19.0

Android backup is off, release builds refuse to fall back to the debug key, and Orbit updates itself from inside the app.

## Security

- **Android backup and device transfer disabled.** `AndroidManifest.xml` now sets `allowBackup="false"` with `fullBackupContent` and Android 12+ `dataExtractionRules`. `backup_rules.xml` and `data_extraction_rules.xml` exclude every app data domain from cloud backup and device-to-device transfer. Vault keys, the SQLCipher index, and plaintext staging copies for paused or failed imports never leave the phone through Android backup.
- **Release signing fails safe.** A release build now stops in Gradle when `app/android/key.properties` is missing or incomplete instead of silently signing with the debug key. Debug builds still work without the file. The release key properties are validated for `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`.

## In-app updates

- **Update check.** Orbit checks `api.github.com/repos/SachinD6/orbit/releases/latest` quietly after startup and from **Settings > App updates**. Versions are compared as semver, and only a newer release is offered. Offline or failed checks stay silent on startup and show a plain retry state when you check manually.
- **Update banner and sheet.** When a newer release exists, a glass banner appears above the current tab on every screen with the new version and an Update action. Tapping it opens a sheet with the current to new version, plain-text release notes, and a thin progress bar while downloading. Settings shows the installed version and update state.
- **Verified download.** The APK streams to app cache under `updates/` with byte progress, is checked against the release asset SHA-256 digest (or the SHA-256 line in the release notes), and mismatched or partial files are deleted. A matching existing download is reused.
- **System installer.** `UpdateBridge.kt` exposes the installed version, unknown-sources permission state, permission settings, and APK install on channel `orbit/updater`. Orbit shares the downloaded APK through a read-only FileProvider URI scoped to `cacheDir/updates`, so Android's package installer handles the update. If install permission is missing, Orbit opens the system screen, explains the step, and continues the install automatically when you return.
- **Update flow UX.** One action at each step: Update, Install, or Retry, pinned in a footer below the scrollable release notes so it is always visible. Permission waiting, check errors, download errors, and install errors each show what happened with a next action. The banner and sheet fit at 200 percent text.

## Verification

- 478 tests pass, 2 skipped by design. `flutter analyze` is clean. New tests cover 22 updater service, controller, and widget cases plus Android manifest, backup-rule, FileProvider, and release-signing guards.
- Android backup proof on an Android 14 x86_64 emulator. The old 0.18.0 build backed up with `bmgr backupnow` result Success. The 0.19.0 build with a local vault and imported file returned `Package com.sachind6.orbit with result: Backup is not allowed`. Uninstalling and reinstalling the 0.19.0 build restored no data: Orbit opened on Welcome and app files held only `profileInstalled`.
- Double-tap zoom proof on the image viewer. Two quick taps zoomed to 250 percent and showed the reset control.
- Screenshots refreshed for `docs/img/video.png` (playing `sample.mp4`, `0:03 / 0:12`) and `docs/img/document.png` (rendered `brief.docx`).
- In-app update proof on an Android 14 x86_64 emulator. A release-key 0.18.0 build with the updater, over an existing vault, showed the `Orbit 0.19.0 is available` banner and sheet. Tapping Update downloaded and verified the APK, opened Android's Install unknown apps screen, auto-continued to the system installer on return, installed 0.19.0 (versionCode 21), and reopening kept the vault and showed Settings > App updates: You're on the latest version v0.19.0.
- Release APK built for arm64-v8a and x86_64 (37.1 MB), signed with the Orbit release key (`CN=Orbit`), versionCode 21. `libtdjson.so` is packaged for arm64 only.

## Still open

- Physical arm64 phone proof is still pending. All device checks ran on the x86_64 emulator.
- Live Telegram gaps remain: multi-GB upload, resume after process kill, FloodWait, new-device vault discovery, and background completion.
- Written Telegram answer on API terms clauses 1.3 and 3.3 is still pending.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

After this version, Orbit can update itself from the in-app banner or Settings > App updates.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone. About 37 MB.

## Verify the download

Size. About 37 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `af811b0f2436f2849b5373229f5bcd15a6e763bb171bb6bcf9ac255e3bab8c9f`
