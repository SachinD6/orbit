# Threat model

## Assets

- File contents.
- File names, folder structure, and metadata.
- Master key and derived keys.
- Telegram session credentials.
- Local index and cached ciphertext.

## Adversaries

- Telegram as server operator sees ciphertext blobs, message timing, sizes, and account graph data. It must learn no names, paths, or plaintext.
- A stolen unlocked device. Orbit has no in-app PIN, biometric, or auto-lock yet, so anyone who can unlock the phone and open Orbit can read the vault. The master key is held in the platform keystore. The cached Flutter engine keeps the vault session and database handle alive while the process or foreground service lives. A locked device relies on the Android lock screen and app-private storage.
- Network observers. TLS to Telegram covers transport. Local streaming stays on loopback with a per-session token.
- Other apps on the device. App-private storage only. Plaintext import staging lives in app-private storage while a job is queued, running, paused, or failed and is removed on completion or cancel. Startup sweeps stale plaintext temp and cache residue.
- A malicious or compromised restore source. Snapshots and operations are authenticated by AEAD. Tampering fails decryption.
- Android backup and device transfer. Disabled in the manifest and excluded in backup rules so keys, the local index, and plaintext staging copies never leave the device through a system backup.

## Controls

- Encrypt on device before upload. Names and metadata encrypt too.
- Platform keystore holds the master key.
- Android backup is off (`allowBackup="false"`) with all data domains excluded from cloud backup and device transfer.
- The local index is encrypted with SQLCipher using a key derived from the master key.
- Logs never contain names, keys, or session data.
- No analytics or crash reporting SDK is present. The automatic GitHub update check is disclosed under current implementation notes.
- The recovery phrase stays hidden during onboarding and is revealed only in Settings behind an explicit tap. The copy action uses the shared Android clipboard.
- In-app updates download over HTTPS from allowlisted GitHub hosts, require a SHA-256 from the release asset digest or the release notes, verify it before install, and hand the APK to Android's package installer. Android rejects an APK signed with a different key.

## Current implementation notes

- The local demo gateway stores ciphertext under app private storage on the same device and keeps its part index as plaintext metadata in that private folder. It is not a backup. An uninstall destroys it.
- Telegram-backed vaults store ciphertext parts and encrypted metadata in the user's own channel. Live proof covers sign-in, channel setup, single-part upload, and read-back. Multi-GB uploads, process-kill resume, FloodWait, second-device restore, background completion, and discovery of an existing vault on a new device still need live proof.
- The local index is encrypted with SQLCipher. The key is derived from the master key. Plaintext-to-SQLCipher migration renames the verified encrypted file over the original before best-effort sidecar cleanup.
- PDF preview decrypts to a private temp file that is deleted on close; startup clears `orbit-tmp` and sweeps legacy cache PDFs. Bundle plaintext temp files are deleted on every path out and swept at startup. Android startup sweeps share and picker cache copies older than 24 hours. Import staging stays in app-private storage while a job is queued, running, paused, or failed and is deleted on completion or cancel.
- Startup checks for a newer release by contacting `https://api.github.com/repos/SachinD6/orbit/releases/latest`, which sends the IP address and User-Agent `Orbit`. There is no setting to disable this check yet. Update downloads require HTTPS on allowlisted GitHub hosts with redirect rechecks, a valid SHA-256, and size and timeout limits.
- Part captions are encrypted and contain no names, but part count and part sizes reveal file size. Clock timestamps reveal activity times. Traffic analysis resistance is not claimed.
- Copying the recovery phrase uses the shared Android clipboard until overwritten.
- Native libsodium workspace and HMAC buffers are wiped with `sodium_memzero` before release. Dart copies of keys in `VaultSession` and derived services and recovery phrase strings cannot be zeroized. The platform keystore holds the master key, Android backup is disabled, and the local index is SQLCipher encrypted.
- Start over closes the environment, deletes the vault folder, `telegram-tdlib`, and `telegram-tmp`, and clears the master key, Telegram credentials, and TDLib database key.
- TDLib requests time out after 30 seconds. Chat history scans cap at 50 pages and 2000 messages. Metadata loads for restore cap at 500 documents, 8 MiB per document, and 32 MiB total, and skip documents that do not match the metadata caption or legacy file name. A matching document that fails authentication under both keys still blocks restore, and an op can be posted without its snapshot if the snapshot upload fails.
- The TDLib database uses a per-install random key from secure storage, deleted on reset.
- Android backup and device transfer are disabled, so reinstall or a new device needs the recovery phrase.

## Not implemented or future

- In-app PIN, biometric, auto-lock, secure screen, and a service-level lock are not implemented. `VaultSession.lock()` exists but is not called by any UI action. The cached Flutter engine keeps the vault session and database handle alive while the process or foreground service lives, including after the task is swiped away.
- Opt-in scrubbed crash reporting is not implemented. No analytics or crash reporting SDK is present.
- Recovery phrase confirmation is not implemented. Onboarding is one tap and does not ask for confirmation words; phrase reveal is in Settings with copy.

## Roadmap items not implemented

- Open folders readable inside Telegram is not implemented or shipped. It would upload plaintext files and likely names, captions, and content types to Telegram, readable by Telegram servers and anyone with channel access. It needs a written terms review, explicit per-folder opt-in, a warning, a threat model update, and a guarantee that existing encrypted folders never silently downgrade. Local-only vaults remain the default safe path.
- On-device OCR and tagging is not implemented. If added, OCR must run on device with bounded resources, never send content or tags to a cloud service or telemetry, and keep tags in encrypted metadata and the SQLCipher index.
- Resilient parity mode in a separate channel is not implemented. Parity is local only. If added, shards must stay encrypted and restore or discovery must cryptographically bind the primary and parity channels so an attacker-created channel cannot be selected; purge must clear both channels.
- Local-only vaults work today and keep all ciphertext in app-private storage on the device. They do not contact Telegram or require an account.

## Out of scope for now

- A compromised unlocked device with the app open.
- Telegram account takeover outside the app session.
- Metadata that ciphertext size and timing can leak. Block and part sizes pad small files through bundling, but traffic analysis resistance is not claimed.
