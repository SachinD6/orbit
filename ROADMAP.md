# Roadmap

## Phase 0. Spike and decisions. Substantially complete.

Done.

- Telegram and TDLib facts verified from official sources with pinned commit hashes. See docs/TELEGRAM_CONSTRAINTS.md.
- TDLib 1.8.72 built for Android arm64-v8a and x86_64 from pinned source. Loaded through Dart FFI on an emulator and reported its version.
- Range download support confirmed in `downloadFile` offset and limit.
- Crypto backend benchmarked. Native libsodium 257 to 298 MB/s encrypt and 366 to 443 MB/s decrypt on desktop, 15 to 26 times pure Dart.
- Part size and block format decided; DATA_FORMAT.md written.
- Loopback range server proven with real HTTP 206 responses.

Blocked.

- Live sign in, multi-GB upload, resume after process kill, and FloodWait against a real account. Needs `api_id`, `api_hash`, and a throwaway account.

## Phase 1. Core vault. Demonstrable on Android with the local demo backend.

Done.

- Onboarding, recovery phrase, confirmation, keystore wrapper.
- Crypto, chunking, parts, resume, per block AEAD.
- Drift schema with FTS5 and migrations.
- Encrypted metadata log, snapshots, fresh install restore test.
- Import, viewer, Trash, restore, purge, export, Undo.
- On-device proof on the emulator. Create vault, import 360 KiB file, open, delete, restore, restart.

Gaps.

- Phrase restore after a real reinstall needs the live channel.
- Local SQLite names are plaintext. ADR-004 open.
- Import is capped at 32 MiB and memory bound. Streaming upload is Phase 2.

## Phase 2. Scale and polish. Complete except device proof.

Done.

- Native crypto.
- Video and audio preview over the encrypted loopback range stream.
- FTS search as you type with a polished search field.
- Rewind timeline and rename restore.
- Loopback range server and benchmark harness.
- CI with a native crypto floor.
- Production onboarding flow and brand icon.
- Four tab shell. Library, Recent, Transfers, Settings.
- Redesigned Library with filters, grid toggle, folder counts, and relative dates.
- Health screen with verified ring and an honest issue list.
- Immersive viewer with zoom and Undo.
- Persistent transfer job engine with part map, pause, resume, prioritize.
- Android foreground service for background transfers.
- Encrypted thumbnails with an average color placeholder.
- Encrypted bundling of small files, restored from snapshots.
- Paged folder listing and an indexed Recent query.
- SQLCipher local index with plaintext migration.
- Desktop benchmark gates at 20k, 200k, and 1M nodes.

Remaining.

- Phone benchmark gates for the 1M node targets. Desktop gates exist and pass for root open and selective search.
- Full design system and gallery with golden tests.
- Background transfer completion proven on a real device.
- PDF rendering proven on a real device.

## Phase 3. Signature features. Complete except live proof.

Done.

- Op log, last write wins reducer, Time Travel replay core, Rewind UI, Undo.
- Health scan core with honest missing and unreadable reporting.
- Export everything decrypted.
- Two device conflict simulation tests.
- Encrypted part header envelope.
- TDLib auth state machine, production gateway, and Telegram sign-in in onboarding.
- Restore discovery by trial decryption.
- Parity backed Repair. Reed-Solomon, two shards per four part stripe, stored on device.
- Backup rules. Wi-Fi only, charging only, camera folder scan.
- Android share target.
- Offline CLI that recovers a vault from a phrase file.

Remaining.

- Snapshot compaction. Snapshots are written but old ops are not pruned from the log yet.
- Optional Resilient mode with erasure coded parity in a separate channel.
- Live multi-device sync against a real account.

## Phase 4. Extras. Not started.

- Tablet and desktop layouts.
- Localization.
- On device OCR and tagging.
- Optional open folders readable inside Telegram.

## Hard blockers

- Live Telegram needs an `api_id` and `api_hash` from my.telegram.org and a throwaway account. Until then sign-in, upload, resume, FloodWait, and new-device restore stay tested only against fakes.
- Physical arm64 hardware is needed to prove the packaged `libtdjson.so`, PDF rendering, background transfer completion, SQLCipher open, and phone benchmarks.
- Terms risk is unread. See ADR-005. Clauses 1.3 and 3.3 need a definitive reading before recommending the Telegram backend.
