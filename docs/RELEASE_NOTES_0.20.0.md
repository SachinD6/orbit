# Orbit 0.20.0

The big finish before going live. Dedicated media pages, swipeable photo browsing, a polished iOS/One UI-inspired interface, localization, on-device OCR with encrypted tags, optional resilient parity in a second channel, a phone benchmark gate, and the full internal security audit clean-up.

## Gallery and browsing

- **Dedicated category pages.** Tapping Images, Videos, Audio, Documents, or Other opens its own page instead of filtering the Library list in place. Images uses a rounded photo grid, Videos uses large dark play cards, Audio has quick play rows, and Documents and Other use clean type rows. Date headers group items under Today, Yesterday, and dates; the header shows loaded file count and total size.
- **Swipeable photo viewer.** Opening a photo from a category, folder, or Library passes the current image set into the viewer. Swipe left and right to move between photos, with adjacent images preloaded, a `1 of 2` glass counter, accessible previous and next buttons, page announcements for screen readers, zoom reset on page change, and swipe locking while zoomed. Delete advances to the next photo while keeping Undo available.
- **Search across text and tags.** Full-text search now also matches saved tags and OCR text, with gallery handoff preserved for image results.
- **Library layout.** Category tiles now form a tidy 3-column phone grid (5 columns on wide screens) with counts, chevrons, singular/plural semantics, and no orphan row. The list/grid toggle moved to a compact control above files.

## Interface polish

- **iOS/One UI-inspired surfaces and motion.** New fade-and-slide page transitions, rounded bottom sheets with grabbers, cleaner dialogs, floating snackbars, refined radius tokens, grouped inset cards and dividers, soft tinted icon badges, press-scale haptics on tiles and glass buttons, and accessible 48dp targets.
- **Recents, Search, Settings, Health, Transfers, Onboarding.** Grouped day cards with counts, framed search result cards with thumbnails, centered wide-screen layouts, refreshed empty states, and a smoothly animated health ring.
- **Motion and contrast.** Reduced-motion handling across route transitions, tab fades, and onboarding steps. Light and dark palette pairs meet WCAG AA for main text and accent pairs; dark accents use deep navy content.
- **Design docs and golden.** `docs/UX_RESEARCH.md` records the iOS Photos / Samsung One UI research and applied patterns; `docs/DESIGN_SYSTEM.md` and the design gallery golden were refreshed.

## Localization

- **English, Español, and हिन्दी.** 381 localized keys across the shell, Settings, recovery phrase, onboarding, Library and category pages, Recent, Search, Trash, Rewind, Health, Viewer, Transfers, updates, and bootstrap errors.
- **Settings > Language.** Choose System, English, Español, or हिन्दी. The choice persists in the encrypted settings table. Unknown device locales fall back to English.
- Recovery phrase words and BIP39 validation stay English; only surrounding UI strings are translated. Internal gateway and parser diagnostics remain English.

## On-device OCR and encrypted tags

- **Opt-in OCR.** Settings > On-device OCR is off by default. When enabled, images and PDFs show a viewer action that runs bundled ML Kit text recognition entirely on the phone, with no network code in the OCR path.
- **OCR sheet and tags.** The sheet shows recognized text, suggested tags, editable custom tags, and a Save action. Text and tags stay in the encrypted SQLCipher database (schema v5 adds `node_ocr` and `node_tags`); purge removes them, while Trash delete/restore keeps them.
- **Caps and privacy.** 16 MiB image cap, 5 PDF pages, 30 second timeout, one OCR call at a time, 50k character cap, 32 tags per node, temp OCR files deleted in `finally`. OCR text and tags are never logged.
- The bundled Latin ML Kit model adds native libraries; the release APK is about 48.5 MB.

## Resilient parity mode

- **Optional second channel.** Settings > Resilience adds an opt-in toggle for Telegram-backed vaults. When enabled, Reed-Solomon parity shards for multi-part files are mirrored, encrypted, to a separate private `Orbit Parity` channel. The primary gateway never receives parity shards.
- **Authenticated channel binding.** Parity channels are accepted only when an AEAD binding document decrypts under the vault metadata key and matches `vaultId`, primary chat id, and parity chat id. Title-only matches are rejected.
- **Remote repair and restore.** Health repair falls back to remote parity shards when local parity files are missing, and can rebuild after a fresh metadata restore by deriving parity geometry and resolving shards from the parity channel. Purge removes remote parity shards through `PartDeletionGateway`; tombstone delete keeps them.
- Local-only vaults and Resilient mode off keep the previous behavior. Live TDLib parity-channel creation and discovery are covered by scripted gateway tests; a live Telegram account run remains unverified.

## Security and robustness hardening

- **Updater.** Mandatory published SHA-256 (asset digest or release notes), HTTPS GitHub host allowlist with redirect validation, strict semver pre-release validation (no path traversal), 1 MiB release JSON cap, APK size caps and length matching, connection/idle/stream timeouts, and retry that redownloads when the cached APK is gone.
- **Vault integrity.** Metadata snapshots record only locally applied op ids and skip compaction when the channel has unseen remote ops. Upload resume verifies part geometry and decrypts first/last blocks against the source plaintext; single-part, multi-part, and bundle finalization read back stored parts before saving nodes or deleting staging. Export path checks resolve symlinks. `openMediaStream` stops its loopback server if setup throws.
- **TDLib.** Configurable request timeouts clean up pending completers, bounded chat history and metadata document counts/sizes, metadata messages tagged with `orbit-meta-v1` while legacy empty-caption documents remain accepted, bounded coalesced update queue, lower FFI string bound with malloc null checks.
- **Platform cleanup.** Start over closes TDLib, deletes its database directories and key, and clears credentials. Plaintext-to-SQLCipher migration replaces the database atomically before scrubbing sidecars, preserving the original on failure. Startup sweeps temp/PDF/bundle residue and stale Android share/picker cache files. Android `openUrl` allows only HTTPS `my.telegram.org`; picker bridge validates destination containment and builds immutable progress maps; network config sets base cleartext false; foreground notification hides filenames and uses private visibility; stream server clears registrations on stop.
- **Native memory.** libsodium `sodium_memzero` wipes native key/nonce/input/output/AAD and HMAC buffers before reuse or free.
- **Audit and docs.** `docs/SECURITY_AUDIT.md` records the internal static audit. `THREAT_MODEL.md`, `SECURITY.md`, `README.md`, `docs/INSTALL.md`, and `docs/RELEASE.md` now match actual controls and remove unimplemented app-lock/biometric/crash-reporting/phrase-confirmation claims.

## Benchmarks

- **Phone benchmark gate harness.** `app/integration_test/phone_benchmark_test.dart` seeds a file-backed SQLCipher index and gates 1M-node folder page p95 under 50 ms, wide folder first page under 50 ms, and selective bounded search under 100 ms, plus informational Recent timing. Documented in `docs/BENCHMARKS.md`. A 100k-node smoke run passed on an Android 14 x86_64 emulator; the full 1M gate still needs a physical device run.

## Verified

- 616 tests pass, 2 skipped by design. `flutter analyze` is clean. New coverage includes category queries and pages, swipe gallery and accessible controls, UX polish, localization parity and live language switching, schema v5 OCR/tag storage and migration, OCR sheet widgets, resilient parity mirroring/repair/restore/purge/binding, updater hardening, vault resume verification, TDLib limits, startup cleanup, migration ordering, and crypto wiping.
- Android 14 x86_64 emulator debug build: created a vault, imported 3 images, a video, and a DOCX via the native picker. Tapped Images to open the dedicated page, opened a photo, swiped from `1 of 2` sunset to `2 of 2` mountain, and saw prev/next controls. Switched Settings to Español and back. Enabled on-device OCR, ran it on a generated image, and saw `Orbit OCR test / Invoice 2026` with tags orbit, test, invoice.
- Release APK built for arm64-v8a and x86_64 (48.5 MB), signed with the Orbit release key (`CN=Orbit`), versionCode 22. `libtdjson.so` remains arm64 only.
- In-app update proof on the Android 14 x86_64 emulator. The public 0.19.0 release showed the `Orbit 0.20.0 is available` banner and pinned-footer sheet, downloaded and verified the 48.5 MB APK, opened Android's Install unknown apps screen, auto-resumed to the package installer on return, installed 0.20.0 (versionCode 22), and reopened the existing vault on Library.

## Still open

- Physical arm64 proof for the new 1M benchmark gate and live Telegram Resilient parity channel. Physical device testing of the app itself was reported working by the project owner.
- Live Telegram gaps: multi-GB upload, resume after process kill, FloodWait, second-device discovery and restore, background completion on a live account.
- Written Telegram answer on API terms clauses 1.3 and 3.3 (ADR-005).
- Optional open folders readable inside Telegram is deliberately not shipped: it would upload plaintext to Telegram and conflicts with the current zero-knowledge model and unresolved terms review.
- Independent third-party security audit (the internal audit in `docs/SECURITY_AUDIT.md` is not a substitute).

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Existing 0.19.0 installs can update from the in-app banner or Settings > App updates.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

SHA-256 of `Orbit.apk`. `49d75200d5ae54730e1d44a8a8f272f1eda51819cd5552986a5f2f1b31c74a02`
