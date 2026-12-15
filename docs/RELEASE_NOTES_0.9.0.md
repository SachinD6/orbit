# Orbit 0.9.0

Backup rules and a much faster Recent tab.

## New

- Settings, Backup. Turn on Wi-Fi only or Charging only. Transfers wait in the queue until the condition holds. They never fail because of a rule.
- Pick a camera folder in Settings. Orbit scans it when the app opens and when you return to it, and imports new photos and videos through the transfer queue.
- Recent is rebuilt on a proper index. It no longer walks the whole vault to show the newest files.
- Folder listing uses a composite index, so wide folders open faster.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Updating keeps your vault. The database migrates on first open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Telegram sync is not connected yet. Files stay on this phone and uninstalling deletes them.
- Camera import depends on Android letting Orbit read the folder you picked.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 24 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `5cce2c5032b162cfca0a65d54cdc48d465df39fa4cbacd0d8c2b82a880064231`
