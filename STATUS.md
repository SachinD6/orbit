# Status

## Release

Orbit 0.12.0 is public.

- Repo. https://github.com/SachinD6/orbit
- Site. https://sachind6.github.io/orbit/
- Direct APK. https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk
- APK. About 36 MB, arm64-v8a and x86_64, signed with the Orbit release key. Release packages `libtdjson.so` for arm64 only. Debug packages the x86_64 library for emulators.
- SHA-256. `1a6e27d130266f3be27a7bd9ce7ce590d3f28e2be28fd2db3fed70482e4b5804`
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
- Background transfers. Android foreground service with notification permission requested at start, live name and percent text, one second update throttle, and clean stop when the queue empties. Background completion was not proven on device because the emulator OOM-killed twice under load.
- PDF. In-app preview with page controls and pinch zoom. pdfx is pinned to 2.8.0 because 2.9 and 2.10 need a newer Flutter embedding than 3.24.5 ships.
- Thumbnails. Encrypted per-vault thumbnail cache with an average-color placeholder, generated on device from images up to 16 MiB, shown in Library and Recent, deleted with the file. 270 tests.
- Local index encryption. SQLCipher with an HKDF derived raw key, plaintext migration with verification, typed failure instead of a silent plain fallback. 273 tests.
- Recovery CLI. Offline export from phrase file and vault data folder with manifest and typed exit codes. 6 CLI tests.
- Share target. Android SEND and SEND_MULTIPLE copy shared streams into private staging, enqueue through the transfer queue after bootstrap, and clean up. Pending shares survive only in process memory.
- Parity. Reed-Solomon over GF(256), two parity shards per four part stripe, generated at finalization, stored on device. Health repair rebuilds missing parts, reads them back, and updates refs. Restored databases have no parity rows until sync stores them. 310 tests.
- Backup rules. Wi-Fi only and charging only gates inside the queue with persisted wait reasons, plus a camera folder scanner that enqueues new media on open and resume. Device scoped storage behavior is untested.
- Benchmarks. Desktop_v1 seeded runs at 20k, 200k, and 1M nodes with a CI gate. Root folder open and selective search pass their targets at 1M on desktop. A wide 100k folder, broad search, and recent paging still miss phone targets. Recent was rebuilt on an index after measuring seconds, now about 111 ms p95 first emission at 200k.
- TDLib gateway. Production gateway, update router, transport, and metadata gateway implemented behind the existing interfaces. Flood parsing, caption limits, ranged downloads, history paging, and temp cleanup are tested with a scripted fake. Telegram sign-in is wired into onboarding. Credentials save only after ready. Environment selection opens TDLib gateways for telegram-backed vaults and provisions the channel. The TDLib database uses a per-install random key from secure storage. Release builds package the arm64 `libtdjson.so`. Live behavior is unproven.
- Paging. Folder listing loads 100 rows per page through a row-value cursor on the v3 index. Deep page queries measured about 1.1 ms mean on desktop at 200k. The screen resets to page one on any nodes change.
- Restore discovery. With no stored chat id, opening a telegram vault pages the chat list, filters Orbit Vault channels, and trial-decrypts metadata. The first channel with real vault content wins and is persisted. Only authenticated failures move to the next candidate. Sign-in no longer clears a stored chat id.
- Bundling. Files at or under 64 KiB pack into one encrypted bundle stream up to 16 MiB. Thirty tiny files measured as one stored part instead of thirty. Snapshots carry bundle rows and entries, and a fresh restore reads bundled members byte exact.
- UI. Production onboarding, Orbit icon, four tab shell, redesigned Library with filters and grid toggle, Recent, live Transfers, Settings, Health, immersive viewer, search polish.
- CI. Flutter analyze, full test suite, native crypto floor, debug APK build. Java 17 pinned.

## Blocked

- Live Telegram sign in needs `api_id`, `api_hash`, and a throwaway account.
- No physical arm64 device test yet. The arm64 binaries are packaged and symbol checked.
- Terms risk remains unverified. No explicit ban was found for encrypted storage in your own channels, but clauses 1.3 and 3.3 need a definitive reading. See ADR-005.

## Next units

- Snapshot compaction. Snapshots are written, but old ops stay in the log.
- Device proof for PDF rendering, background transfer completion, and SQLCipher open on Android.
- Phone benchmark gates for the 1M node targets. Desktop gates exist.
- Terms reading for ADR-005.

## Known limitations

- Telegram sync is not connected. Uninstalling deletes the local vault.
- Imports stream through a persistent queue with a 4 GiB guard. Plaintext staging copies exist in app private storage for paused or failed jobs. A foreground service keeps imports running in the background with a throttled notification.
- PDF preview decrypts to a private temp file and deletes it on close. That plaintext copy exists only while the viewer is open. Rendering was not device-verified. The emulator died under memory pressure during the check. Widget tests cover page controls, errors, retry, and temp deletion with a fake renderer.
- The local index is encrypted with SQLCipher using a key derived from the master key. Migration from plaintext databases preserves rows and removes the plaintext copy best effort. On-device Android open was not run in the implementing pass.
- Video and audio preview work through the encrypted loopback stream.
- The old pre-bootstrap `orbit-demo` folder is not migrated.
- No independent security audit.
