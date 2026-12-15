# Orbit 0.14.0

Dark mode, a rewritten Transfers screen, faster concurrent imports, richer file actions, and better viewer controls.

## New

- **Dark mode.** Settings > Appearance picks System, Light, or Dark and remembers it. Library, Recent, Settings, Transfers, dialogs, menus, onboarding, viewer, and player all use the same token palette.
- **Faster transfers.** Up to 3 import jobs run at once, and each job encrypts and sends 2 parts in parallel. Fresh uploads skip the channel history lookup that resume still needs. Dedup and copy buffers are 256 KiB. Tests prove concurrent jobs overlap and parallel parts reassemble byte exact.
- **Import several files at once.** The Android picker accepts multiple files, queues every one, and reports how many were added. A 3-file import was tested through the Android picker on an emulator.
- **Cleaner bottom bar.** Library, Recent, and Settings only. Transfers opens from the top-bar arrow, the progress pill, the import snackbar, or Settings > Transfers, with a back arrow and the bottom bar still available.
- **Redesigned Transfers screen.** Cards show type tiles, colored state, rounded progress, part map, parts and byte counts, speed and ETA, and icon action buttons. Completed files group under COMPLETED. The screen opens quickly and looks consistent in light and dark.
- **More file actions.** The three-dot menu offers Rename, Details, Save a copy, and Delete. Details shows type, size or item count, full location, modified date, and encryption note. Save a copy writes plaintext to a folder you pick without overwriting an existing file.
- **Better viewer and player.** Images open on an immersive dark canvas with white chrome, tap to hide controls, double-tap zoom, pinch zoom, a live zoom pill, and reset zoom. Video has white-on-black controls, custom slider, mute, and a paused indicator. Audio has a gradient artwork card, seek slider, play/pause, and 10 second skip buttons.
- **Category layout fix.** Category tiles now wrap into a tidy grid on phones instead of clipping off the right edge.
- **Metadata compaction.** Snapshots record the op ids they applied. After 64 ops, Orbit deletes those ops and older snapshots through the gateway, keeping the channel bounded. Compaction is tested on local files, in memory, and TDLib `deleteMessages`. Fresh restore reads bytes and later deletes correctly after compaction.
- **Telegram credential help.** The Telegram step has an Open my.telegram.org button and short instructions. Returning to Orbit fills a copied API ID or 32-character hash from the clipboard, including labeled copies, while ignoring phone numbers.

## Still honest

- Live Telegram proof is still single-part sign-in, channel setup, upload, metadata sync, and read-back from 0.13.0. Multi-GB uploads, resume after process kill, FloodWait, and restore on a second device are not live-proven yet.
- Bundled Orbit API credentials are not shipped. Users still enter their own API ID and hash, now with the browser shortcut and clipboard fill.
- PDF rendering and background transfer completion still need a physical device check.
- Local vaults stay on this phone only and are deleted on uninstall. Telegram-backed vaults upload to your own channel. Keep originals elsewhere.
- The build is self-signed. Android may ask you to allow installs from your browser or confirm with Play Protect.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone. About 36 MB.

## Verify the download

Size. About 36 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `2c63afa021b1356f9ea85b4c7b08be9ffcd44d2f7241d5ca1e9f129e794fdfbc`
