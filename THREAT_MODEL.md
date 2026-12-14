# Threat model draft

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
- Other apps on the device. No plaintext temp files. App-private storage only, wiped where transient.
- A malicious or compromised restore source. Snapshots and operations are authenticated by AEAD. Tampering fails decryption.

## Controls

- Encrypt on device before upload. Names and metadata encrypt too.
- Hardware backed keystore holds the master key where the device supports it.
- Biometric and auto-lock are available. Secure screen is optional.
- Logs never contain names, keys, or session data.
- Crash reporting is opt-in and scrubbed.
- Recovery phrase confirmation uses three random words from the phrase.

## Current implementation notes

- Telegram is not connected yet. The local demo gateway stores ciphertext under app private storage on the same device. It is not a backup. An uninstall destroys it.
- The local SQLite cache holds node names and file sizes in plaintext. It is protected by Android app sandboxing, not by encryption at rest. ADR-004 tracks the SQLCipher decision.
- Part captions are encrypted and contain no names, but part count and part sizes reveal file size. Clock timestamps reveal activity times. Traffic analysis resistance is not claimed.
- The recovery phrase ceremony can copy the phrase to the clipboard on request. The clipboard is shared with other apps until overwritten.
- Session keys live in Dart memory while unlocked and are overwritten on lock. Dart strings for the recovery phrase cannot be zeroized.
- The TDLib spike used an empty database encryption key and a temp directory. The production gateway must set a random database encryption key from the keystore.

## Out of scope for now

- A compromised unlocked device with the app open.
- Telegram account takeover outside the app session.
- Metadata that ciphertext size and timing can leak. Block and part sizes pad small files through bundling, but traffic analysis resistance is not claimed.

## Open questions for Phase 0

- Whether the local SQLite index holds plaintext names under Android app-private storage, or needs SQLCipher with a keystore key. The brief treats the local database as a cache on the owner device. ADR needed before Phase 1 locks the schema.
