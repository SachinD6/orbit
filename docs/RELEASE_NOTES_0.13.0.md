# Orbit 0.13.0

A calmer onboarding, a light Files-style interface, responsive pause and cancel, and the first live Telegram proof.

## Highlights

- **One-tap onboarding.** Create vault makes the vault and opens the app. The 24 word recovery phrase is no longer shown in onboarding. It lives in Settings > Recovery phrase behind an explicit reveal with copy support.
- **Restore keeps Telegram.** Restore vault now offers Connect Telegram account, so a Telegram-backed vault can be restored on a new phone with the phrase and the same account.
- **Files-style light UI.** Library home has a rounded Search files bar, an encrypted-on-this-phone summary card that opens Health, tappable category tiles with real counts, compact filters, a grid toggle, clear rows with thumbnails, and a back arrow inside folders. Recent, Transfers, Settings, Health, Search, Trash, Rewind, Viewer, and onboarding share the same light look.
- **Pause and cancel respond right away.** A blocked part send no longer freezes the buttons. Pause and cancel show pending feedback, persist after a short grace, and stop before the next block. Cancel deletes staged files. Dedup hashing yields between chunks. Resume reuses the saved dedup hash and sent parts. Progress writes are coalesced.
- **Live Telegram proof on an emulator debug build.** Sign-in with a real code and password, chat list scan, Orbit Vault channel creation, encrypted upload of a 128 KiB text file and a 52 KiB image as single parts, metadata sync, and decrypted read-back in the viewer. Fixed three bugs found by the live run: an 8 KiB FFI response cap that hung discovery, the inputDocument field name in TDLib 1.8.72, and the nested messageDocument response shape. The TDLib receive loop no longer blocks the UI isolate per poll.
- **Settings copy corrected.** Local index now accurately says SQLCipher. Storage info explains local versus Telegram vaults.
- **Lighter on small phones.** Thumbnails decode at display size. The TDLib receive loop drains messages in small bursts and yields to the event loop. The Library summary is one query that skips trashed subtrees.

## Still honest

- Live Telegram proof covers single-part files. Multi-GB uploads, resume after a process kill, FloodWait, new-device discovery finding an existing vault, and background completion are not live-proven yet.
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

SHA-256 of `Orbit.apk`. `7d2d5d320a4763653856ddf66e954b0afe2f98583d504feb916f87a33e032fa3`
