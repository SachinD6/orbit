# Status

## Release

Orbit 0.16.0 is public.

- Repo. https://github.com/SachinD6/orbit
- Site. https://sachind6.github.io/orbit/
- Direct APK. https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk
- APK. About 36 MB, arm64-v8a and x86_64, signed with the Orbit release key. Release packages `libtdjson.so` for arm64 only. Debug packages the x86_64 library for emulators.
- SHA-256. `765f84d54954715d2d0ab43349739d2fdc1066048691fc81dfd947efc59bac37`
- Install guide. docs/INSTALL.md

0.16.0 proofs on Android 14 x86_64 emulator debug build. Generated brief.docx imported through the Android picker and opened in the viewer showing DOCX badge, headings, and table text. Modern indigo/violet UI checked on device in light and dark themes, Settings, Transfers, and Welcome. Restore discovery title search and fallback are covered by 8 discovery tests. Visual regression covered by light golden and dark 200 percent text gallery test. Full suite 419 tests passed, 2 skipped by design.

0.15.0 proofs on Android 14 x86_64 emulator debug build. PDF proof: imported demo.pdf through the Android picker, opened it in the viewer, and saw the rendered page with the PDF text and circle plus Page 1 of 1. Background transfer proof: imported a 120 MB bin, pressed Home within 2 seconds, observed the foreground service and Orbit is transferring notification at 5 and 10 seconds, saw both clear by 15 seconds while the process stayed alive, then reopened Orbit and saw 5 files including bg-big.bin at 120.0 MB. Terms ADR-005 refreshed against the official Telegram API Terms and Sponsored Messages pages, in-app Telegram API disclosures added. Wide layout uses a NavigationRail tested at 900 px. Design gallery with light golden test added. 397 tests passed, 2 skipped by design.

0.14.0 UI verified on Android 14 x86_64 emulator debug build. Local vault with 3 selected files imported through the Android picker in one action, encrypted and listed with thumbnails. Dark mode switched in Settings, persisted across relaunch, and checked on Library and Settings. Transfers opened from the top bar with completed cards. Image viewer opened, decoded, double-tap zoomed to 250 percent, and showed zoom reset. `flutter analyze` clean. 394 tests passed, 2 skipped by design.

Live Telegram proof on 0.13.0 debug build, Android 14 x86_64 emulator with a throwaway account. Signed in with a real code and password, saved credentials only after ready, scanned the main chat list through `getChats` and `getChat`, provisioned an `Orbit Vault` channel with `createNewSupergroupChat`, imported `orbit-live.txt` (128 KiB) as one encrypted part, synced encrypted metadata, then opened the file in the viewer and read the decrypted text back. Imported `sunset.jpg` the same way; the encrypted thumbnail was generated and the full image decrypted from Telegram in the viewer. Health verified 2 parts at 100 percent. Three live bugs were found and fixed: TDLib FFI response truncation at 8 KiB that hung chat discovery, `inputDocument.document` field shape, and `messageDocument.document.document` response nesting in TDLib 1.8.72. Still not live-proven: multi-GB file, resume after process kill, FloodWait, new-device trial discovery finding an existing vault, and background completion.

The 0.2.0 release build was installed on an Android 14 emulator. The welcome flow, the four tab shell, Library, Recent, image viewer, Settings, and Health were checked on device. A folder set with photos and documents imported through the Android picker, decrypted in the viewer, and passed the health scan.

0.3.0 adds streaming video and audio playback through the loopback range server. A generated 8 second H.264 and AAC video imported into a debug build on the emulator, played, sought to 0:04, and resumed. The full suite has 218 tests.

## What is done

- Android first with Flutter. Source is MIT licensed.
- Onboarding. One tap creates a vault. The 24 word recovery phrase is not shown during onboarding. Restore accepts the phrase and can connect a Telegram account first for Telegram-backed vaults. The phrase is available in Settings behind an explicit reveal with copy support.
- UI and UX. Modern indigo and violet light and dark themes backed by one token set, following the system by default with a persisted Settings > Appearance choice. Library home has a card search field, gradient encrypted-on-this-phone hero summary that opens Health, category tiles in an adaptive wrap with icon badges and real live counts, pill filters, grid/list toggle, card file rows with rounded thumbnails, breadcrumb and back arrow. Bottom bar floats with three tabs: Library, Recent, Settings. Transfers opens over the current tab from the top-bar arrow, progress pill, import snackbar, or Settings tile with a back button. Recent, Transfers, Settings, Health, Search, Trash, Rewind, Onboarding, and Viewer share the palette. 200 percent text layout covered. Golden light gallery baseline.
- Transfers redesign. Active and completed cards show type tile, state color, rounded progress bar, part map for multi-part files, parts and byte counts, live speed and ETA, and icon action buttons. Completed files group under COMPLETED. Empty state explains the queue and offers Browse library.
- File actions. Three-dot row menu offers Rename, Details, Save a copy, and Delete. Details is a bottom sheet with type, size or item count, location, modified date, and encryption note. Save a copy writes decrypted plaintext to a chosen folder without overwriting an existing file.
- Import throughput. Multi-file picker queues every selected file. Transfer queue runs up to 3 jobs at once with 2 parallel part encrypt-and-send workers per job (bundle uploads use 2 workers). Fresh uploads skip the channel history part lookup; retries and resumes list existing parts. Dedup hash reports asynchronously and persists before the first part so crash recovery stays duplicate free. Larger 256 KiB copy and dedup chunks. Tests prove two imports overlap while a third waits at the cap and parallel parts overlap and reassemble byte exact.
- Telegram credential helper. Onboarding Telegram step has Open my.telegram.org through an Android VIEW intent, inline three-step guide, and clipboard parsing on resume that fills API ID and 32-hex API hash without pasting. Parses labeled or standalone values and ignores phone numbers. Own-credential fields remain; bundled Orbit credentials are not shipped.
- Viewer and player. Image viewer uses an immersive dark canvas with white chrome, tap to hide or show controls, double-tap zoom, pinch zoom, live zoom percent pill, and reset zoom. Video controls use white-on-black gradient with custom slider, mute, and paused indicator. Audio player uses a gradient artwork circle, card, seek slider, play/pause, and 10 second skip controls. Existing playback, range streaming, lifecycle pause, and error retry tests still pass.
- Metadata compaction. Snapshots record applied op ids. After 64 ops, saving a snapshot compacts applied ops and older snapshots through MutableMetadataGateway on local files, in-memory tests, and TDLib deleteMessages. Newer snapshot selection follows message order so restore is correct after compaction resets counts. Compaction tests prove old entries are removed and fresh restore still reads file bytes and later deletes.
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
- Document and file previews. Offline extraction for DOCX, XLSX, PPTX, ODT, ODS, ODP, RTF, and EPUB; legacy DOC, XLS, and PPT printable text best effort; SVG via flutter_svg with source fallback; expanded code and text formats; hex excerpt fallback for unknown binaries. Caps on archive size, entry count, extracted characters, sheets, rows, columns, cells, slides, and chapters. Text cap 1 MiB. Extraction over 512 KiB runs in an isolate.
- Modern UI refresh. Indigo and violet palette with gradient hero surfaces, rounded cards and pill buttons, floating bottom navigation, icon badges, gradient type tiles, refreshed onboarding, settings, health ring, transfers cards, audio video and PDF chrome. All existing keys and tests kept.
- Restore discovery speed. TdlibGateway.findVaultChannelCandidates searches known chats then server by exact Orbit Vault title before paging the main chat list as fallback.
- Background transfers. Android foreground service with notification permission requested at start, live name and percent text, one second update throttle, and clean stop when the queue empties. Background completion proven on an x86_64 emulator in 0.15.0 with a 120 MB local import while the app was in the background.
- PDF. In-app preview with page controls and pinch zoom. pdfx is pinned to 2.8.0 because 2.9 and 2.10 need a newer Flutter embedding than 3.24.5 ships. Rendering proven on an x86_64 emulator in 0.15.0. Physical arm64 still unproven.
- Thumbnails. Encrypted per-vault thumbnail cache with an average-color placeholder, generated on device from images up to 16 MiB, shown in Library and Recent, deleted with the file. 270 tests.
- Local index encryption. SQLCipher with an HKDF derived raw key, plaintext migration with verification, typed failure instead of a silent plain fallback. 273 tests.
- Recovery CLI. Offline export from phrase file and vault data folder with manifest and typed exit codes. 6 CLI tests.
- Share target. Android SEND and SEND_MULTIPLE copy shared streams into private staging, enqueue through the transfer queue after bootstrap, and clean up. Pending shares survive only in process memory.
- Parity. Reed-Solomon over GF(256), two parity shards per four part stripe, generated at finalization, stored on device. Health repair rebuilds missing parts, reads them back, and updates refs. Restored databases have no parity rows until sync stores them. 310 tests.
- Backup rules. Wi-Fi only and charging only gates inside the queue with persisted wait reasons, plus a camera folder scanner that enqueues new media on open and resume. Device scoped storage behavior is untested.
- Benchmarks. Desktop_v1 seeded runs at 20k, 200k, and 1M nodes with a CI gate. Root folder open and selective search pass their targets at 1M on desktop. A wide 100k folder, broad search, and recent paging still miss phone targets. Recent was rebuilt on an index after measuring seconds, now about 111 ms p95 first emission at 200k.
- TDLib gateway. Production gateway, update router, transport, and metadata gateway implemented behind the existing interfaces. Flood parsing, caption limits, ranged downloads, history paging, and temp cleanup are tested with a scripted fake. Telegram sign-in is wired into onboarding. Credentials save only after ready. Environment selection opens TDLib gateways for telegram-backed vaults and provisions the channel. The TDLib database uses a per-install random key from secure storage. Release builds package the arm64 `libtdjson.so`. FFI response reading no longer truncates at 8 KiB. The receive loop drains messages non-blocking in small bursts and yields between bursts. Schemas match TDLib 1.8.72 `inputDocument.document` and `messageDocument.document.document`. Live-tested for sign-in, channel provisioning, single-part upload, metadata sync, and decrypted read-back on an x86_64 emulator debug build.
- Paging. Folder listing loads 100 rows per page through a row-value cursor on the v3 index. Deep page queries measured about 1.1 ms mean on desktop at 200k. The screen resets to page one on any nodes change.
- Restore discovery. With no stored chat id, opening a telegram vault searches known chats and the server for the exact Orbit Vault title, verifies channel type, then falls back to paging the main chat list. Candidates are trial-decrypted; the first channel with real vault content wins and is persisted. Only authenticated failures move to the next candidate. Sign-in no longer clears a stored chat id. The chat list scan and channel creation ran live on an emulator; title search and existing-vault discovery are covered by scripted tests and await a live new-device test.
- Bundling. Files at or under 64 KiB pack into one encrypted bundle stream up to 16 MiB. Thirty tiny files measured as one stored part instead of thirty. Snapshots carry bundle rows and entries, and a fresh restore reads bundled members byte exact.
- Responsive layout. Screens 720 px wide and up use a NavigationRail with constrained content instead of the bottom NavigationBar. Narrow layouts keep the three-tab bar.
- Design gallery. Settings > Design gallery shows colour swatches, typography, buttons, chips, file tiles, progress, and empty state. Tested at 200 percent text in dark mode and covered by a light golden baseline.
- Terms review. ADR-005 updated from the official Telegram API Terms of Service and Sponsored Messages pages. Clauses 1.3 and 3.3 remain an open risk for a storage-only client. In-app Telegram API and no-affiliation disclosures added to onboarding and Settings. Recommendation: keep Telegram as early preview until Telegram answers in writing.
- CI. Flutter analyze, full test suite, native crypto floor, debug APK build. Java 17 pinned. Latest suite: 419 passed, 2 skipped.

## Blocked

- No physical arm64 device test yet. The arm64 binaries are packaged and symbol checked. Live Telegram ran on x86_64 emulator debug build.
- Live gaps. Multi-GB upload, resume after process kill, FloodWait, trial discovery finding an existing vault on a new device, background completion.
- Terms risk remains unverified. No explicit ban was found for encrypted storage in your own channels, but clauses 1.3 and 3.3 need a definitive reading. See ADR-005.

## Next units

- Phone benchmark gates for the 1M node targets. Desktop gates exist.
- Phase 4 extras: localization, on-device OCR and tagging, optional open folders readable inside Telegram, optional Resilient mode in a separate channel.
- Independent security audit.
- Live Telegram written answer on clauses 1.3 and 3.3.

## Known limitations

- Local vaults live on this phone only. Uninstalling deletes them. Telegram-backed vaults upload to the user's own channel; live proof covers single-part files, not multi-GB or interrupted transfers yet.
- Imports stream through a persistent queue with up to 3 concurrent jobs and a 4 GiB guard. Parallel parts and jobs use more memory and upload connections than the old one-at-a-time queue. Plaintext staging copies exist in app private storage for paused or failed jobs. A foreground service keeps imports running in the background with a throttled notification.
- Metadata compaction keeps ops applied by the latest snapshot and removes older snapshots. A device that adopts remote ops without applying them to its local database could include unseen ids in a snapshot; live multi-device reconciliation is not wired yet.
- PDF preview decrypts to a private temp file and deletes it on close. That plaintext copy exists only while the viewer is open. Rendering verified on an x86_64 emulator; physical arm64 phone still untested. Widget tests cover page controls, errors, retry, and temp deletion with a fake renderer.
- The local index is encrypted with SQLCipher using a key derived from the master key. Migration from plaintext databases preserves rows and removes the plaintext copy best effort. SQLCipher open ran on the emulator debug build in 0.13.0.
- Video and audio preview work through the encrypted loopback stream.
- The pre-bootstrap `orbit-demo` prototype folder is not migrated. It existed only in unreleased development builds; 0.1.0 already used vault-scoped storage.
- No independent security audit.
