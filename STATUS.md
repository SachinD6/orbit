# Status

## Release

Orbit 0.4.0 is public.

- Repo. https://github.com/SachinD6/orbit
- Site. https://sachind6.github.io/orbit/
- Direct APK. https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk
- APK. About 19 MB, arm64-v8a and x86_64, signed with the Orbit release key.
- SHA-256. `bb5306334cfaa46c5f4019c844acc12dd85435521df398f6b928260b2fa0df3f`
- Install guide. docs/INSTALL.md

The 0.2.0 release build was installed on an Android 14 emulator. The welcome flow, the four tab shell, Library, Recent, image viewer, Settings, and Health were checked on device. A folder set with photos and documents imported through the Android picker, decrypted in the viewer, and passed the health scan.

0.3.0 adds streaming video and audio playback through the loopback range server. A generated 8 second H.264 and AAC video imported into a debug build on the emulator, played, sought to 0:04, and resumed. The full suite has 218 tests.

## What is done

- Android first with Flutter. Source is MIT licensed.
- Recovery phrase. 24 BIP39 words, three word confirmation, restore path. The key is generated only when the user chooses to create a vault.
- Keys. Platform keystore wrapper, zeroizing in-memory session keys, HKDF derivation for metadata, snapshot, file wrapping, dedup, and vault id.
- Crypto. Native libsodium XChaCha20-Poly1305 per block. Measured 257 to 298 MB/s encrypt and 366 to 443 MB/s decrypt on desktop, 15 to 26 times pure Dart. Both backends cross decrypt the same format. CI fails if the native floor regresses.
- Storage. Drift SQLite in WAL mode with FTS5, additive queries, migrations covered by tests. Per-vault data lives under `orbit/<vaultId>/`.
- Transfer. Chunking, parts, resume by upload id with no duplicates, FloodWait typed error, fake gateway chaos tests.
- Metadata. Encrypted append-only op log, snapshots, last write wins per field, fresh install restore, snapshot replay, two device conflict tests.
- Part headers. Encrypted caption envelope, 241 characters worst case, no names.
- Streaming. Loopback HTTP server with a session token, single range parsing, bounded streaming for large responses, block only decryption, real HTTP tests.
- Health. Scanner verifies one block per part, reports missing and unreadable parts, and the Health screen shows the result with an honest repair note.
- TDLib. 1.8.72 built from pinned source, loaded through Dart FFI on an emulator, reported its version. Auth state machine tested without credentials.
- Local demo backend. Ciphertext parts and encrypted metadata in app private storage. Import, image and text viewers, Trash, restore, purge, export, Undo, search, and Rewind.
- Media. Streaming video and audio preview through the encrypted loopback range server. A generated H.264 and AAC file played and sought on the emulator.
- Transfers. Streaming uploader with one part in memory, persistent one-at-a-time queue, pause, resume, retry, cancel, prioritize, exact FloodWait sleeps, crash recovery, progress pill, and part map with speed and ETA. Imports queue from the picker with no 32 MiB cap.
- UI. Production onboarding, Orbit icon, four tab shell, redesigned Library with filters and grid toggle, Recent, live Transfers, Settings, Health, immersive viewer, search polish.
- CI. Flutter analyze, full test suite, native crypto floor, debug APK build. Java 17 pinned.

## Blocked

- Live Telegram sign in needs `api_id`, `api_hash`, and a throwaway account.
- No physical arm64 device test yet. The arm64 binaries are packaged and symbol checked.
- Terms risk remains unverified. No explicit ban was found for encrypted storage in your own channels, but clauses 1.3 and 3.3 need a definitive reading. See ADR-005.

## Next units

- Android foreground service for transfers in the background.
- PDF preview.
- Thumbnails with blurhash.
- Local SQLCipher index. ADR-004 is open.
- Multi-device sync, erasure parity, backup rules, Android share target.
- Recovery CLI.
- Benchmark gates for the 1M node targets.

## Known limitations

- Telegram sync is not connected. Uninstalling deletes the local vault.
- Imports stream through a persistent queue with a 4 GiB guard. Plaintext staging copies exist in app private storage for paused or failed jobs. Transfers run while Orbit is open. No Android foreground service yet.
- Local SQLite stores names and sizes in plaintext inside the app sandbox.
- Video and audio preview work through the encrypted loopback stream. PDF preview is not ready.
- The old pre-bootstrap `orbit-demo` folder is not migrated.
- No independent security audit.
