# Roadmap

## Phase 0. Spike and decisions. Substantially complete.

Done.

- Telegram and TDLib facts verified from official sources with pinned commit hashes. See docs/TELEGRAM_CONSTRAINTS.md.
- TDLib 1.8.72 built for Android arm64-v8a and x86_64 from pinned source. Loaded through Dart FFI on an emulator and reported its version.
- Range download support confirmed in `downloadFile` offset and limit.
- Crypto backend benchmarked. Native libsodium 257 to 298 MB/s encrypt and 366 to 443 MB/s decrypt on desktop, 15 to 26 times pure Dart.
- Part size and block format decided; DATA_FORMAT.md written.
- Loopback range server proven with real HTTP 206 responses.

Live-tested on an x86_64 emulator debug build.

- Sign in with a real code and password, chat list scan, `Orbit Vault` channel creation, encrypted single-part upload, metadata sync, and decrypted read-back.

Still unproven live.

- Multi-GB upload, resume after process kill, and FloodWait against a real account.

## Phase 1. Core vault. Demonstrable on Android with the local demo backend.

Done.

- Onboarding, recovery phrase, confirmation, keystore wrapper.
- Crypto, chunking, parts, resume, per block AEAD.
- Drift schema with FTS5 and migrations.
- Encrypted metadata log, snapshots, fresh install restore test.
- Import, viewer, Trash, restore, purge, export, Undo.
- On-device proof on the emulator. Create vault, import 360 KiB file, open, delete, restore, restart.

Gaps.

- Phrase restore after a real reinstall against a live channel is not yet run end to end.
- Local SQLite names were plaintext in 0.5.0; SQLCipher now seals the index and migrates old files.
- Import cap was removed with streaming uploads and the persistent queue.

## Phase 2. Scale and polish. Complete except device proof.

Done.

- Native crypto.
- Video and audio preview over the encrypted loopback range stream.
- FTS search as you type with a polished search field.
- Rewind timeline and rename restore.
- Loopback range server and benchmark harness.
- CI with a native crypto floor.
- One-tap onboarding with hidden recovery phrase and brand icon.
- Light Files-style UI. Library home with search bar, encrypted summary card, category tiles with real counts, filters, grid toggle, folder counts, and relative dates.
- Three-tab shell. Library, Recent, Settings. Transfers opens from the top bar and progress pill.
- Prompt pause and cancel during imports, coalesced progress writes, non-blocking TDLib receive loop, sized thumbnail decoding.
- Light and dark themes with persisted Appearance setting; redesigned Transfers screen and three-tab bottom bar.
- Concurrent imports (3 jobs, 2 parallel parts each), multi-file picker, fresh-upload channel lookup skip.
- Rich file row menu: Rename, Details, Save a copy, Delete. Immersive image viewer with zoom pill; polished video and audio controls.
- Design gallery with light golden baseline and dark 200 percent text widget test.
- Modern indigo and violet visual refresh across theme, shell, library, onboarding, settings, health, transfers, and media chrome.
- Offline previews for DOCX, XLSX, PPTX, ODT, ODS, ODP, RTF, EPUB, SVG, code/text formats, legacy Office best-effort text, and hex fallback.
- PDF rendering and background transfer completion proven on an x86_64 emulator.
- Health screen with verified ring and an honest issue list.
- Immersive viewer with zoom and Undo.
- Persistent transfer job engine with part map, pause, resume, prioritize.
- Android foreground service for background transfers.
- Encrypted thumbnails with an average color placeholder.
- Encrypted bundling of small files, restored from snapshots.
- Paged folder listing and an indexed Recent query.
- SQLCipher local index with plaintext migration.
- Desktop benchmark gates at 20k, 200k, and 1M nodes.
- 0.17.0 performance pass. Instant picker and share staging with source resume, parity built from upload parts on a background isolate, libsodium workspace reuse and prefix output, native HMAC dedup hashing, schema v4 indexes, indexed summary and recent, bounded search, page query counts and sizes, cached ThemeData, lazy tabs, preserved tab state under Transfers, thumbnail dedup and LRU, immediate branded first frame.
- 0.17.0 premium UX refresh. CRED-inspired aurora backdrop, three-stop gradients, glass cards, bold category tiles, press-scale haptics, gradient progress bars, floating glass navigation, animated Transfers overlay, stacked-sheet welcome logo, gradient onboarding CTA, and refreshed screenshots.
- 0.17.1 large import fix. Native Android Storage Access Framework picker streams straight into staging with a 1 MiB buffer, fused HMAC-SHA256 dedup hash, 150 ms byte progress, persistable URI grants, and crash resume. Parity collector caps out-of-order buffered parts at four and falls back to one download pass on overflow. Dart staging copies fuse the dedup hash into the copy loop.
- 0.21.0 file manager and viewers. Full library navigation persistence, wide sidebar, favorites/hidden, selection batch move/copy/duplicate/rename/share/compress/delete, drag-to-move, sort/filter/view memory, action parity on all screens, search scopes/filters/persisted recents/paths/actions, first-class Trash with Empty Trash, outbound Share and Open with plaintext guardrails and scoped FileProvider, streaming export/temp, ZIP archive browse/extract/create, per-file history, storage dashboard, tags manager, schema v6 favorites/hidden/recent-search/playback tables. Continuous pdfrx/PDFium PDF viewer with search/text selection/outline/links/password/night/page memory; native Media3 1.8.1 ExoPlayer texture with audio/subtitle tracks, cues, PiP, background MediaSessionService, speed/fit/gestures/lock/fullscreen/resume; image viewer action sheet, bounded cache, HEIC extension handling, rotate, dimensions; document font controls and find. Optional device-credential app lock with auto-lock timeout and screenshot protection. Localization extended in English/Spanish/Hindi; CI installs NDK/CMake for pdfrx.
- 0.20.0 gallery, polish, localization, OCR, resilience, and hardening. Dedicated category pages with date grouping and sizes, swipeable photo viewer with preloading/page counter/accessible controls, iOS/One UI-inspired UI polish and motion, English/Spanish/Hindi localization, opt-in on-device ML Kit OCR plus SQLCipher v5 encrypted tags and combined search, optional encrypted parity in a bound separate `Orbit Parity` channel with remote repair/restore/purge, internal security audit hardening (updater, compaction, import resume, TDLib caps/timeouts, migration ordering, reset cleanup, temp sweeps, native buffer wiping), and the phone benchmark integration gate harness.
- 0.19.0 security and updates. Android backup and device transfer disabled in the manifest and backup rules for all app data domains. Release builds fail without key.properties and the Orbit signing key, with no debug fallback. In-app updater checks the latest GitHub release, shows a banner and Settings tile, streams the APK with SHA-256 verification, and installs through Android's package installer with the unknown-sources permission flow.
- 0.18.0 liquid glass UI. Flat neutral palette with a single blue accent, GlassSurface/GlassPill/GlassIconButton floating chrome with clamped backdrop blur and high-contrast fallback, flat cards and type tiles, refreshed design gallery golden and device screenshots in light and dark.
- 0.17.2 video playback pass. Decrypted block LRU cache, contiguous ciphertext range reads, binary-search part lookup, yields between block decrypts, streaming backpressure, controls-only player updates, RepaintBoundary video isolation, faster TDLib polling, and expanded video/audio container MIME routing.

Remaining.

- Run the 1M-node phone benchmark integration gate on a physical device; harness landed and a 100k emulator smoke passed.
- Physical arm64 proof of the new benchmark gate and live TDLib Resilient parity channel. The project owner reported physical-device app testing working.

## Phase 3. Signature features. Complete except live proof.

Done.

- Op log, last write wins reducer, Time Travel replay core, Rewind UI, Undo.
- Health scan core with honest missing and unreadable reporting.
- Export everything decrypted.
- Two device conflict simulation tests.
- Encrypted part header envelope.
- TDLib auth state machine, production gateway, and Telegram sign-in in onboarding.
- Restore discovery by trial decryption. Title search plus chat-list fallback. Chat list scan and channel creation ran live; existing-vault discovery tested with fakes.
- Snapshot compaction. Snapshots record applied op ids; old ops and snapshots prune after 64 ops on local, in-memory, and TDLib gateways.
- Parity backed Repair. Reed-Solomon, two shards per four part stripe, stored on device.
- Backup rules. Wi-Fi only, charging only, camera folder scan.
- Android share target.
- Offline CLI that recovers a vault from a phrase file.
- Live Telegram sign-in, channel provisioning, encrypted upload, metadata sync, and decrypted read-back on an emulator.
- Optional Resilient mode. Encrypted parity shards mirror to a separate bound `Orbit Parity` channel, remote repair and fresh-restore parity recovery work, and purge deletes parity shards. Fake-gateway tests cover binding, repair, restore, and purge.

Remaining.

- Live Telegram proof for Resilient parity channel provisioning and discovery.
- Live proof for multi-GB uploads, resume after process kill, FloodWait, and second-device restore.

## Phase 4. Extras. In progress.

Done.

- Adaptive wide layouts with a NavigationRail from 720 px width.
- Localization to English, Español, and हिन्दी with Settings > Language.
- On-device opt-in OCR and encrypted tags with combined search (bundled ML Kit Latin model).

Remaining.

- Optional open folders readable inside Telegram. Deliberately not shipped yet: plaintext upload conflicts with the zero-knowledge model and needs terms review plus an explicit opt-in design.

## Phase 5. File manager and viewer maturity. Complete in 0.21.0; release packaging hotfix 0.21.2; viewer UI redesign 0.22.0.

Done.

- Real folder navigation with persisted folder/view/sort/filter and scroll restore.
- Selection mode with batch move/copy/duplicate/rename/share/compress/delete.
- Favorites, hidden items, per-file history, storage dashboard, tags manager.
- Outbound Share and Open with via scoped FileProvider with plaintext guardrails.
- ZIP archive browse/extract/create.
- Continuous pdfrx PDF viewer with search, text selection, outline, links, password, night mode, page jump.
- Media3 1.8.1 video/audio player with embedded tracks, cues, PiP, background playback, gestures, speed, fit, lock, fullscreen, resume.
- App lock with device credential/biometric prompt, timeout, and screenshot protection.
- Localization extended for all new UI in English/Spanish/Hindi.

Remaining.

- Physical-device verification of native biometric prompts, FLAG_SECURE, PiP, background notification, and video codec playback; emulator/host proofs passed in 0.21.0 and 0.22.0.

0.23.0 video gestures, landscape controls, and Favorites page. Left-side brightness and right-side volume drags with HUDs, double-tap seek with side HUD and hidden controls preserved, compact landscape controls, orientation menu with Auto rotate restored on exit, screen wake lock, video surface rebuild fix, dedicated Favorites page, recent-folder-only watch, accessibility labels, and a deterministic tester.army e2e Android suite. Release APK e2e passed 3 of 3; 749 app tests and 6 CLI tests pass.

0.22.0 viewer UI redesign. Native-style video player with full-screen stage, buffered progress bar, time row, one transport row, compact utility dock, and synced viewer chrome auto-hide. Immersive Spotify-style audio screen with large album art tile, format label, buffered seek bar, large white play/pause, skip 10, and speed/tracks/background pills. Samsung Gallery-style image viewer with black canvas, minimal top bar, bottom action bar, and zoom-only pill. Docs screenshots refreshed for video, audio, and viewer. Live update from 0.21.2 verified on the emulator; 742 app tests and 6 CLI tests pass.

0.21.2 hotfix. Release builds exclude the duplicate `net.sf.kxml:kxml2` jar pulled in by `integration_test`, fixing the R8-rewritten `XmlResourceParser` calls that hung `FileProvider.getUriForFile` in 0.20.0 and 0.21.0. Separate `UpdateFileProvider` and `OutboundFileProvider` subclasses let the updater and outbound share authorities publish independently, fixing outbound Share/Open with after 0.21.1.

## Hard blockers

- Physical arm64 hardware is needed to run the full 1M-node phone benchmark gate and live Telegram Resilient parity channel proof. The project owner reported physical-device app testing working; automated proofs in this repo ran on an x86_64 emulator and desktop.
- Terms risk reviewed in ADR-005 against official API terms. Clauses 1.3 and 3.3 still need a written answer from Telegram before promoting the storage backend broadly.
- Independent third-party security audit still pending; docs/SECURITY_AUDIT.md is an internal static audit.
