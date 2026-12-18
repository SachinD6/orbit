# Threat model

## Assets

- File contents.
- File names, folder structure, and metadata.
- Master key and derived keys.
- Telegram session credentials.
- Local index and cached ciphertext.

## Adversaries

- Telegram as server operator sees ciphertext blobs, message timing, sizes, and account graph data. It must learn no names, paths, or plaintext.
- A stolen unlocked device. Mitigated by app lock and platform keystore. A stolen locked device must expose nothing useful.
- Network observers. TLS to Telegram covers transport. Local streaming stays on loopback with a per-session token.
- Other apps on the device. App-private storage only. Plaintext staging copies exist only while an import is paused or failed and are removed on cancel or completion.
- A malicious or compromised restore source. Snapshots and operations are authenticated by AEAD. Tampering fails decryption.
- Android backup and device transfer. Disabled in the manifest and excluded in backup rules so keys, the local index, and plaintext staging copies never leave the device through a system backup.

## Controls

- Encrypt on device before upload. Names and metadata encrypt too.
- Hardware backed keystore holds the master key where the device supports it.
- Android auto backup is off (`allowBackup="false"`) with all data domains excluded for both cloud backup and device transfer.
- The local index is encrypted with SQLCipher using a key derived from the master key.
- Biometric and auto-lock are available. Secure screen is optional.
- Logs never contain names, keys, or session data.
- Crash reporting is opt-in and scrubbed.
- Recovery phrase confirmation uses three random words from the phrase.
- In-app updates download over HTTPS from the repository's latest GitHub release, verify the published SHA-256 digest, and hand the APK to Android's package installer. Android rejects an APK signed with a different key.

## Current implementation notes

- The local demo gateway stores ciphertext under app private storage on the same device. It is not a backup. An uninstall destroys it.
- Telegram-backed vaults store ciphertext parts and encrypted metadata in the user's own channel. Live proof covers sign-in, channel setup, single-part upload, and read-back. Multi-GB uploads, process-kill resume, FloodWait, and second-device restore still need live proof.
- The local index is encrypted with SQLCipher. The key is derived from the master key; migration from plaintext removes the plaintext copy best effort.
- PDF preview and video playback decrypt to private temp files or the loopback stream. PDF temp files are deleted on close. Paused or failed imports keep a plaintext staging copy in app-private storage until they resume, complete, or are cancelled.
- Part captions are encrypted and contain no names, but part count and part sizes reveal file size. Clock timestamps reveal activity times. Traffic analysis resistance is not claimed.
- The recovery phrase ceremony can copy the phrase to the clipboard on request. The clipboard is shared with other apps until overwritten.
- Session keys live in Dart memory while unlocked and are overwritten on lock. Dart strings for the recovery phrase cannot be zeroized.
- The TDLib database uses a per-install random key from secure storage.
- Android backup is disabled, so reinstall or a new device needs the recovery phrase.

## Out of scope for now

- A compromised unlocked device with the app open.
- Telegram account takeover outside the app session.
- Metadata that ciphertext size and timing can leak. Block and part sizes pad small files through bundling, but traffic analysis resistance is not claimed.
