# Status

## Release

Orbit 0.13.0 is public.

- Repo. https://github.com/SachinD6/orbit
- Site. https://sachind6.github.io/orbit/
- Direct APK. https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk
- APK. About 36 MB, arm64-v8a and x86_64, signed with the Orbit release key. Release packages `libtdjson.so` for arm64 only. Debug packages the x86_64 library for emulators.
- SHA-256. `7d2d5d320a4763653856ddf66e954b0afe2f98583d504feb916f87a33e032fa3`
- Install guide. docs/INSTALL.md

Live Telegram proof on 0.13.0 debug build, Android 14 x86_64 emulator with a throwaway account. Signed in with a real code and password, saved credentials only after ready, scanned the main chat list through `getChats` and `getChat`, provisioned an `Orbit Vault` channel with `createNewSupergroupChat`, imported `orbit-live.txt` (128 KiB) as one encrypted part, synced encrypted metadata, then opened the file in the viewer and read the decrypted text back. Imported `sunset.jpg` the same way; the encrypted thumbnail was generated and the full image decrypted from Telegram in the viewer. Health verified 2 parts at 100 percent. Three live bugs were found and fixed: TDLib FFI response truncation at 8 KiB that hung chat discovery, `inputDocument.document` field shape, and `messageDocument.document.document` response nesting in TDLib 1.8.72. Still not live-proven: multi-GB file, resume after process kill, FloodWait, new-device trial discovery finding an existing vault, and background completion.

The 0.2.0 release build was installed on an Android 14 emulator. The welcome flow, the four tab shell, Library, Recent, image viewer, Settings, and Health were checked on device. A folder set with photos and documents imported through the Android picker, decrypted in the viewer, and passed the health scan.

0.3.0 adds streaming video and audio playback through the loopback range server. A generated 8 second H.264 and AAC video imported into a debug build on the emulator, played, sought to 0:04, and resumed. The full suite has 218 tests.

## What is done

- Android first with Flutter. Source is MIT licensed.
- Onboarding. One tap creates a vault. The 24 word recovery phrase is not shown during onboarding. Restore accepts the phrase and can connect a Telegram account first for Telegram-backed vaults. The phrase is available in Settings behind an explicit reveal with copy support.
- UI and UX. Light Material 3 theme close to Files by Google. Library home has a rounded search bar, encrypted-on-this-phone summary card that opens Health, tappable category tiles with real live counts, compact filters, grid/list toggle, clear rows with thumbnails, breadcrumb and back arrow. Recent, Transfers, Settings, Health, Search, Trash, Rewind, and Viewer use the same light language. Onboarding has a light theme with explicit status and navigation bar colors.
- Import responsiveness. Pause and cancel acknowledge in the UI immediately, persist the new state after a 150 ms grace when a part send is blocked, delete staging on cancel, and stop before the next block. Dedup hashing checks stop flags between chunks and yields the event loop each MiB. Progress writes are coalesced into one DB write. Resume reuses the persisted dedup hash and already-uploaded parts.
- Recovery phrase. 24 BIP39 words derived from the stored key. The key is generated only when the user chooses to create a vault.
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
- TDLib gateway. Production gateway, update router, transport, and metadata gateway implemented behind the existing interfaces. Flood parsing, caption limits, ranged downloads, history paging, and temp cleanup are tested with a scripted fake. Telegram sign-in is wired into onboarding. Credentials save only after ready. Environment selection opens TDLib gateways for telegram-backed vaults and provisions the channel. The TDLib database uses a per-install random key from secure storage. Release builds package the arm64 `libtdjson.so`. FFI response reading no longer truncates at 8 KiB. The receive loop drains messages non-blocking in small bursts and yields between bursts. Schemas match TDLib 1.8.72 `inputDocument.document` and `messageDocument.document.document`. Live-tested for sign-in, channel provisioning, single-part upload, metadata sync, and decrypted read-back on an x86_64 emulator debug build.
- Paging. Folder listing loads 100 rows per page through a row-value cursor on the v3 index. Deep page queries measured about 1.1 ms mean on desktop at 200k. The screen resets to page one on any nodes change.
- Restore discovery. With no stored chat id, opening a telegram vault pages the chat list, filters Orbit Vault channels, and trial-decrypts metadata. The first channel with real vault content wins and is persisted. Only authenticated failures move to the next candidate. Sign-in no longer clears a stored chat id. The chat list scan and channel creation ran live on an emulator. Finding an existing channel on a fresh device is covered by scripted tests only.
- Bundling. Files at or under 64 KiB pack into one encrypted bundle stream up to 16 MiB. Thirty tiny files measured as one stored part instead of thirty. Snapshots carry bundle rows and entries, and a fresh restore reads bundled members byte exact.
- UI. Light receiver across the app, Files-style Library home with summary card and category tiles, compact headers, refreshed screenshots, updated Settings copy for SQLCipher and Telegram storage, recovery phrase screen, restore Telegram connect.
- CI. Flutter analyze, full test suite, native crypto floor, debug APK build. Java 17 pinned. Latest suite: 383 passed, 2 skipped.

## Blocked

- No physical arm64 device test yet. The arm64 binaries are packaged and symbol checked. Live Telegram ran on x86_64 emulator debug build.
- Live gaps. Multi-GB upload, resume after process kill, FloodWait, trial discovery finding an existing vault on a new device, background completion.
- Terms risk remains unverified. No explicit ban was found for encrypted storage in your own channels, but clauses 1.3 and 3.3 need a definitive reading. See ADR-005.

## Next units

- Snapshot compaction. Snapshots are written, but old ops stay in the log.
- Device proof for PDF rendering and background transfer completion.
- Phone benchmark gates for the 1M node targets. Desktop gates exist.
- Terms reading for ADR-005.

## Known limitations

- Local vaults live on this phone only. Uninstalling deletes them. Telegram-backed vaults upload to the user's own channel; live proof covers single-part files, not multi-GB or interrupted transfers yet.
- Imports stream through a persistent queue with a 4 GiB guard. Plaintext staging copies exist in app private storage for paused or failed jobs. A foreground service keeps imports running in the background with a throttled notification.
- PDF preview decrypts to a private temp file and deletes it on close. That plaintext copy exists only while the viewer is open. Rendering was not device-verified. The emulator died under memory pressure during the check. Widget tests cover page controls, errors, retry, and temp deletion with a fake renderer.
- The local index is encrypted with SQLCipher using a key derived from the master key. Migration from plaintext databases preserves rows and removes the plaintext copy best effort. SQLCipher open ran on the emulator debug build in 0.13.0.
- Video and audio preview work through the encrypted loopback stream.
- The old pre-bootstrap `orbit-demo` folder is not migrated.
- No independent security audit.
