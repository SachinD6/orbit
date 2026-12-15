# Orbit 0.5.0

PDF preview and background transfers.

## New

- Open PDF files in the viewer. Pages render inside Orbit with pinch zoom, a page counter, and previous and next controls. The decrypted copy lives in app private storage and is deleted when you leave the viewer.
- Transfers now run under an Android foreground service. While an import is active, Orbit shows a notification with the file name and progress. Notifications are throttled so they do not spam Android.
- Orbit asks for notification permission the first time a transfer starts. If you deny it, transfers still work. The progress pill and Transfers tab stay accurate.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Telegram sync is not connected yet. Files stay on this phone and uninstalling deletes them.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 20 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `2fe0ce6fd4fb9473f61bfe7953d9755ef86bd4d1cceef46fbc413e1f6a3b34b1`
