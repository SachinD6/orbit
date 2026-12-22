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

1. Tap **Sign in with Telegram**, enter your phone number and the code Telegram sends, then tap **Create new vault**. Orbit creates an encrypted vault stored in your own private Telegram channel and opens your Library. No seed words are shown.
2. Tap **Import** and choose one or more files. They appear in the home Recent cards and your file list and upload together through Transfers. Open Transfers from the circular button beside the search pill, the progress pill, or Settings > Transfers. Home also shows Images, Videos, Audio, Documents, Apps, and Other cards, plus Collections.
3. Tap a file to preview it. Long-press files or folders to select several for move, copy, rename, share, compress, favorite, hide, or delete. The three-dot menu has Rename, Details, Save a copy, Open with, Share, History, Delete, and archive browsing for ZIP files. Delete moves items to Trash; Trash can restore or purge them and has Empty trash.
4. Inside a folder use the sort and filter controls and the grid/list toggle. Favorites live on their own page reachable from the sidebar and the library overflow menu. Images, Videos, Audio, Documents, and Other open their own pages. Swipe photos in the viewer or use the arrow buttons.
5. PDFs scroll continuously with pinch and double-tap zoom, in-document search, text selection, outline, links, password prompt, night mode, and page jump. Videos have speed, fit modes, brightness and volume gestures, double-tap seek, orientation options, compact landscape controls, lock, fullscreen, subtitles and audio tracks, picture-in-picture, background playback, and resume position. Audio players support speed and resume.
6. Open **Settings > App lock** to require your phone's PIN, pattern, password, or biometric before opening Orbit, with an auto-lock timeout. **Block screenshots** hides Orbit in the recents list and blocks screenshots.
7. Open **Settings > Appearance** to pick System, Light, or Dark, and **Settings > Language** for System, English, Español, or हिन्दी. Both choices are remembered.
8. Open **Settings > On-device OCR** if you want to recognize text in photos and PDFs and save tags. It is off by default and runs only on this phone; text and tags stay in the encrypted database.
9. Per-file History in the file menu shows recorded changes. Storage and Tags are available from the Library sidebar, overflow menu, or home. Compress selections to ZIP and tap a ZIP file to browse or extract it into the vault.
10. Your 24 word recovery phrase is kept in **Settings > Recovery phrase**. Tap Show recovery phrase and write it down on paper when you are ready. It is the only way to restore your vault on another phone.

## Updates

Orbit checks for a newer release on startup by contacting GitHub (`api.github.com`). That sends your IP address and the User-Agent `Orbit`. There is no setting to disable the check yet. When a newer release exists, Orbit shows an update banner; you can also open **Settings > App updates** and tap Check for updates. Tap Update to download the release inside Orbit. Downloads use HTTPS from GitHub hosts and are checked against the release SHA-256 before Android's installer opens. Android only accepts an update signed with the same key. If Android asks to allow installs from Orbit, turn on "Allow from this source", go back, and the installer continues automatically. After this first in-app update, future updates install the same way without downloading from the site again.

**Updating from 0.20.0 or 0.21.0:** those releases have a packaging bug that can leave the in-app installer stuck at "Opening the system installer..." and break outbound Share/Open with. Install the latest release once manually from the APK link (same signing key, keeps your vault). After that, in-app updates work again. Version 0.21.1 gets 0.21.2 and newer in-app, but its outbound Share/Open with is broken until 0.21.2.

On first launch, tap **Sign in with Telegram**. Official builds include Orbit's Telegram API credentials, so you only enter your phone number, the code Telegram sends, and your two-step password if you have one. Then tap **Create new vault** for a fresh vault, or **Restore existing vault** to enter your 24 words. If you build Orbit from source without the API credentials, the sign-in screen asks for your own free API ID and API hash from my.telegram.org instead. Existing local vaults from older versions stay readable; open **Settings > Telegram backup** to move one into your own private channel while keeping the same recovery phrase. Restoring a Telegram vault on a new phone: open Restore vault, enter your 24 words, and use **Connect Telegram account** first.

The recovery phrase is sensitive. Anyone with it can read your vault. Do not store it in a photo or a plain note.

## Troubleshooting

**App not installed.** You may have an older Orbit build signed with a different key. Uninstall the old one first. This deletes its local vault data.

**No install option.** Your phone is probably 32-bit, or the Android version is older than 8.

**Play Protect warning.** Tap More details, then Install anyway. Verify the file came from this repository.

**Nothing happens after opening.** Restart the phone and open Orbit from the app drawer.

**Not sure where my files are.** Open Settings > Where files live. Local vaults stay on this phone. Telegram vaults store encrypted files in your own channel.

## Honest limits of this build

- New vaults are stored in your own private Telegram channel. Existing local vaults from older versions stay on this phone until you move them with Settings > Telegram backup. Uninstalling Orbit deletes unsynced local vault data. Keep the originals elsewhere.
- Swipe left or right in the photo viewer to move between images; arrow buttons do the same.
- Resilient mode is optional and off by default. For Telegram-backed vaults, it mirrors encrypted parity shards to a second private Telegram channel. Live parity channel discovery is tested with scripted gateways, not yet against a live Telegram account.
- OCR currently recognizes Latin-script text bundled with the app. It does not send images or text to a server.
- App lock is optional and off by default. Enable it in Settings > App lock, which uses your device PIN, pattern, password, or biometric. When disabled, anyone who can unlock your phone can open Orbit. Screen capture protection is optional too.
- Share and Open with decrypt the chosen file into app-private `orbit-tmp` after a plaintext warning. The folder is cleared before the next outbound action and at startup. Opening to other apps means plaintext leaves the vault's encryption boundary.
- Android backup and device transfer are off for all app data. Vault keys, the local index, and plaintext staging copies are never included in Google backup or device transfer. Reinstalling Orbit starts fresh; restore a Telegram-backed vault with your recovery phrase, and keep local-only files elsewhere.
- Plaintext staging copies stay in app-private storage while an import is queued, running, paused, or failed and are deleted on completion or cancel. PDF temp files are deleted on close and swept at startup.
- Telegram sign-in, channel setup, single-part upload, and read-back were live-tested on an emulator. Large multi-GB transfers, resume after a process kill, and restore on a second phone are not proven on a real account yet.
- Imports stream through the transfer queue and can be paused or cancelled. Files over 4 GiB are not accepted yet.
- Transfers use an Android foreground service while they run. Background completion was verified on an x86_64 emulator with a 120 MB local import.
- Photo, text, markdown, code, SVG, video, audio, PDF, DOC, DOCX, XLS, XLSX, PPT, PPTX, ODT, ODS, ODP, RTF, and EPUB previews are available. Legacy DOC and PPT use a parser for their binary formats; legacy XLS is best-effort text recovery. Unknown binaries get a hex excerpt. Thumbnails cover images, video, audio, PDF, documents, archives, and other files when readable content exists; otherwise a generated cover is shown. Video thumbnails ran on an emulator; PDF and HEIC thumbnail paths are fake-tested.
- This is a self-signed build, not a Play Store release.
