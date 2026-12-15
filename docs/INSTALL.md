# Install Orbit

Orbit runs on Android. You do not need an account.

## Requirements

- Android 8.0 or newer.
- A 64-bit phone. Almost every phone sold since 2018 is 64-bit.
- About 100 MB of free space.

## Steps

1. On your phone, open `https://sachind6.github.io/orbit/` and tap **Download Orbit for Android**.
2. Tap the download. The file is named `Orbit.apk`.
3. When the download finishes, open it. Your browser may offer "Open" or "Install".
4. Android may say installs from this app are not allowed. Tap Settings, turn on "Allow from this source", then go back.
5. Tap Install, then Open.

If Play Protect says the app is unknown, tap More details, then Install anyway. Orbit is not distributed through Google Play yet, so Android has not seen this signing key before.

## First run

1. Orbit shows 24 recovery words. Write them down on paper. They are the only way to restore a vault on a new phone.
2. Enter the three words Orbit asks for, then tap Create vault.
3. Tap Import and choose a file. It appears in your library.
4. Tap a file to preview it. Delete moves it to Trash. Trash can restore it.

The recovery phrase is sensitive. Anyone with it and access to your Telegram account can read the vault once Telegram sync is enabled. Do not store it in a photo or a plain note.

## Troubleshooting

**App not installed.** You may have an older Orbit build signed with a different key. Uninstall the old one first. This deletes its local demo data.

**No install option.** Your phone is probably 32-bit, or the Android version is older than 8.

**Play Protect warning.** Tap More details, then Install anyway. Verify the file came from this repository.

**Nothing happens after opening.** Restart the phone and open Orbit from the app drawer.

## Honest limits of this build

- Telegram sync is not enabled yet. Files are encrypted and stored only on this phone.
- Uninstalling Orbit deletes the local vault data. Keep the originals elsewhere.
- Imports stream through the transfer queue and can be paused or resumed. Files over 4 GiB are not accepted yet.
- Transfers run while Orbit is open. A background service is not in this build yet.
- Photo, text, markdown, video, and audio previews work. PDF preview does not.
- This is a demo build signed with Orbit's own key, not a Play Store release.
