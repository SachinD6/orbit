# Orbit agent guide

This guide gives coding agents the context and workflows that used to live in
one maintainer's head. Read `AGENTS.md` and `CONTRIBUTING.md` first, then this
file before changing behavior.

## Goal and current release

Orbit is a local-first encrypted file vault for Android. Files are encrypted on
the phone before they reach storage. Optional Telegram backup stores ciphertext
in channels the user owns. The app has no Orbit-run server, no analytics, and no
crash reporting SDK.

The current release is named in `app/pubspec.yaml`. Pre-live work for the next
release is tracked in `docs/RELEASE_NOTES_<version>.md` once written.

## Read order

1. `AGENTS.md` for non-negotiable invariants.
2. `CONTRIBUTING.md` for setup, commands, and the ship pipeline.
3. This file for architecture, subsystem ownership, and debugging recipes.
4. `docs/DESIGN_SYSTEM.md` and `docs/UX_RESEARCH.md` before visual or motion
   changes.
5. `docs/DATA_FORMAT.md` and the relevant ADR in `docs/adr/` before storage,
   crypto, schema, or gateway changes.
6. `docs/RELEASE.md` before a release, version bump, or signing change.

## Toolchain

The repository pins Flutter 3.24.5 and Dart 3.5.4 in CI. Confirm the local SDK:

```bash
export PATH="$HOME/flutter-sdk/bin:$PATH"   # adjust if your SDK lives elsewhere
flutter --version
dart --version
```

Requirements for full local verification:

- Flutter 3.24.5 and Dart 3.5.4.
- Android SDK, platform tools, and an Android 8.0 (API 26) or newer emulator
  for APK and e2e work.
- Host libsodium (`libsodium23` on Debian or Ubuntu) for native crypto tests.
- Host SQLCipher for encrypted database tests. `app/test/sqlcipher_host.dart`
  searches `$ORBIT_SQLCIPHER_LIB`, `app/build/sqlcipher_host/libsqlcipher.so`,
  and system library paths. Without it, database tests skip and the output
  reports skipped tests. A skipped database test is not proof.

CI is the source of truth for the pinned toolchain. Copy its versions from
`.github/workflows/ci.yml` when local output differs.

## Verification commands

Run commands from the listed directory.

App checks (`app/`):

```bash
flutter pub get
find lib test -name '*.dart' -not -path 'lib/l10n/gen/*' -print0 \
  | xargs -0 dart format --output=none --set-exit-if-changed
flutter analyze
flutter test --concurrency=1
flutter build apk --debug
```

Recovery CLI checks (`tool/orbit_cli/`):

```bash
dart pub get
dart format --output=none --set-exit-if-changed bin test
dart analyze
dart test
```

Focused test runs are fine while working. Before handoff, run the full suite
with `--concurrency=1`. Several widget tests are timing sensitive in parallel.

Golden refresh:

```bash
cd app
flutter test --update-goldens test/responsive_layout_test.dart
```

Open the updated PNG and check the diff before keeping it.

Android e2e (`app/e2e/`, needs a booted emulator with `sample.mp4` in
`Download/`):

```bash
cd app
flutter build apk --debug --dart-define=ORBIT_E2E=1
cd e2e
npm install
npm test
```

## Architecture at a glance

### Boot and vault open

`app/lib/main.dart` owns the provider graph and the bootstrap state machine.

- `OrbitRoot` paints a branded loading frame while it resolves the support
  directory, then hands off to `Bootstrap`.
- `Bootstrap` reads the master key from `SecretStore`, creates a
  `VaultSession` from it, and opens one `VaultEnvironment`.
- `VaultEnvironment.open` in `app/lib/vault/vault_environment.dart` creates
  `orbit/<vaultId>/` under app support, opens the SQLCipher database, chooses
  local or Telegram gateways from stored credentials, and resolves the vault
  channel.
- `VaultOpenIntent` has three values: `createNew`, `restoreFromPhrase`, and
  `reopen`. Only `createNew` may provision a Telegram channel. Restore and
  reopen trial-decrypt stored or discovered channels and throw
  `VaultNotFoundException` when none matches.
- A phrase restore also runs `MetadataSync.restoreInto(db)` during environment
  open. Reopen relies on the local index and restores from metadata when the
  index is empty.
- `BootstrapReady` builds a `ProviderScope` with the database, session,
  gateways, metadata gateway, and app directory. `OrbitApp` then builds
  `OnboardingScreen` when there is no session, or `AppShell` when a vault is
  open.

### Keys, ciphertext, and metadata

- `app/lib/vault/recovery_phrase.dart` encodes the 32-byte master key as 24
  BIP39 words and validates checksums.
- `app/lib/vault/secret_store.dart` derives the vault id and purpose-specific
  keys through HKDF-SHA256. Never persist raw file keys.
- `app/lib/core_crypto/` implements XChaCha20-Poly1305 block sealing and the
  native libsodium backend. Keep the pure Dart and native outputs compatible.
- `app/lib/core_transfer/transfer.dart` splits files into encrypted parts,
  reassembles ranges, and verifies stored parts.
- `app/lib/telegram_gateway/part_envelope.dart` encrypts the part header into
  the Telegram caption. Captions must not carry plaintext names.
- `app/lib/vault/metadata_sync.dart` encrypts operation logs and compacted
  snapshots. Restore loads the latest snapshot, seeds the reducer, then applies
  later operations in clock order. Add fields to both serialization and parsing
  with a compatibility path for older payloads.

### Local index

`app/lib/db/database.dart` is a Drift database using SQLCipher, currently at
schema version 6. The local database is a cache of encrypted durable state,
not the only copy.

Important tables:

- `nodes` for files and folders, including tombstones.
- `file_versions`, `parts`, `bundles`, and `bundle_entries` for encrypted
  content layout. `PartRef.remoteFileId` and the part geometry are durable.
- `favorites`, `hidden_nodes`, `node_tags`, `node_ocr`, `playback_positions`,
  `settings`, and search history for local features.
- `jobs` for the transfer queue.

Any schema version bump needs an `onUpgrade` path and migration tests covering
each step. Existing vaults must stay readable.

### Gateways and transfers

`app/lib/telegram_gateway/gateway.dart` is the storage boundary.
`LocalGateway` stores ciphertext parts in app-private files. `TdlibGateway`
stores the same parts in the user's Telegram channel through TDLib JSON FFI.
Both implement `downloadRange(remoteFileId, offset, limit)`.

`app/lib/transfers/transfer_queue.dart` persists import jobs, runs up to three
jobs with parallel parts, supports pause, resume, retry, prioritize, cancel,
and resumes staging after process death. `foreground_service.dart` keeps long
uploads alive with a notification.

`app/lib/vault/resilient_channel.dart` and `parity.dart` hold optional parity
shards and the separate parity channel binding.

### Streaming playback

Video and audio never load the whole file into memory. The path is:

1. `ViewerScreen` opens `MediaView` for audio and video.
2. `MediaView` calls `VaultService.openMediaStream(nodeId)`.
3. The service creates a `LocalStreamServer` bound to `127.0.0.1` with a random
   port and session token.
4. `GatewayBlockSource` maps HTTP byte ranges to cipher blocks, fetches one
   contiguous ciphertext run per needed block range, decrypts only overlapping
   blocks, and keeps a small plaintext block cache.
5. Android Media3 (`OrbitMedia3Bridge.kt`) plays the loopback URL.

TDLib range reads have two protocol constraints that caused restore playback
bugs:

- `localFile.downloaded_prefix_size` is measured from `download_offset`. Never
  reuse cached progress from a different offset.
- The `getFileDownloadedPrefixSize` response uses the field `size`, not
  `downloaded_prefix_size`. `getRemoteFile` also takes `file_type` (null is
  valid).

When a restored Telegram video fails, inspect `TdlibGateway.downloadRange`, the
part refs in the restored snapshot, and the `GatewayBlockSource` request range.
Add scripted tests in `app/test/tdlib_gateway_test.dart` for the exact JSON
shape TDLib returns.

### UI layer

- `app/lib/ui/tokens.dart`, `theme.dart`, and `components.dart` own colors,
  typography, spacing, radii, and shared widgets. Use tokens instead of literal
  colors in screens.
- `app/lib/app_shell.dart` owns the three tabs (Library, Recent, Settings),
  the floating bottom navigation and search circle, the Transfers overlay, and
  the update banner.
- `app/lib/library/library_screen.dart` owns the home surface and folder
  browsing. At the root it shows the search pill, Recent cards, six Category
  cards, Collections, and root file rows.
- `app/lib/library/category_screen.dart` and `recent_screen.dart` share the
  timeline layout: filter tabs, date headers, `OrbitMasonrySliver` for the
  natural-aspect grid, list mode, selection, and the month scrubber.
- `app/lib/library/library_view_store.dart` persists sort, filter, folder, and
  view settings, and holds `thumbnailAspectProvider`. Aspect ratios come from
  thumbnail JPEG headers.
- `app/lib/viewer/` owns image, video, audio, PDF, document, and OCR UI.
- `app/lib/ui/orbit_feedback.dart` owns shared toast, confirm dialog, busy
  button, loading block, and skeleton widgets.

Use Riverpod providers from `main.dart` or the feature file. Do not construct a
second `VaultService` or database inside a widget.

## Task recipes

### Change the home screen or grid

1. Read `docs/DESIGN_SYSTEM.md`.
2. Edit tokens or shared widgets only when the change applies across screens.
3. Keep widget keys and semantics labels that tests or e2e use. Add tests for
   new contract keys.
4. Check light and dark themes, 320 dp and 360 dp widths, wide layout, and 200
   percent text.
5. Update the golden only if the design gallery changed, then eyeball it.

Masonry grid rules live in `app/lib/ui/masonry_grid.dart`. Layout math is pure
and unit tested in `app/test/masonry_grid_test.dart`. Do not replace it with
uniform square crops. The design keeps each file's aspect ratio and packs tiles
into the shortest column.

### Add or change a UI string

1. Add the key to `app/lib/l10n/app_en.arb`, `app_es.arb`, and `app_hi.arb`.
2. Run `flutter gen-l10n` from `app/`.
3. Commit the generated files under `app/lib/l10n/gen/` with the ARB change.
4. Call `context.l10n.<key>` in widgets.

Never hand-edit `lib/l10n/gen/`. The format gate excludes that folder.

### Change a viewer or preview

- Image viewer: `app/lib/viewer/viewer_screen.dart`.
- Media player: `app/lib/viewer/media_view.dart` and `orbit_player.dart`.
- PDF: `pdf_view.dart` and `pdf_helpers.dart`.
- Documents, Office formats, and text: `document_preview.dart` and
  `document_reader.dart`.
- OCR: `ocr_sheet.dart` and `app/lib/ocr/`.

Tests live beside the behavior in `media_view_test.dart`,
`document_preview_test.dart`, `pdf_view_test.dart`, `viewer_gallery_test.dart`,
`viewer_ocr_test.dart`, and `media_stream_test.dart`. Media tests use fake
player factories and a fake stream service.

### Change the database schema

1. Update the Drift table or migration in `app/lib/db/database.dart`, then
   regenerate `database.g.dart` with `dart run build_runner build
   --delete-conflicting-outputs` from `app/`. The generated file is committed.
2. Bump `schemaVersion`.
3. Add migration tests covering every version step and reopening old vaults.
4. Update `docs/DATA_FORMAT.md` and add an ADR for format decisions.

Never delete or rewrite existing columns without a migration path.

### Change crypto or the data format

Read `docs/DATA_FORMAT.md`, `SECURITY.md`, `THREAT_MODEL.md`, and the relevant
ADR first. Changes need a version bump, an upgrade path, a test vector, and an
honest note in the release notes. Keep the native and Dart cipher backends
byte compatible. Never log keys, plaintext, or tokens.

### Change TDLib or gateway behavior

1. Start from the TDLib API reference for the exact method response shape.
2. Extend the scripted transport responder in `app/test/tdlib_gateway_test.dart`.
3. Test both success and timeout or error behavior.
4. Remember live Telegram gaps: multi-GB transfer, process-kill resume,
   FloodWait, second-device restore, and restored remote video need device
   verification and are not proven by unit tests.

### Update the README, site, or screenshots

- README lives at `README.md`.
- Site lives at `docs/index.html` and is static. Keep it self-contained and
  offline-friendly.
- Screenshots live in `docs/img/`. Capture fresh 1080x2400 screenshots from a
  build that includes the change.
- On the emulator, install the debug APK, seed files through the picker, take
  `adb exec-out screencap -p > docs/img/<name>.png`, and confirm the result.
- Update the version, size, and screenshots in `README.md`,
  `docs/index.html`, and `STATUS.md` together.

## Testing map

| Area | Tests |
| --- | --- |
| Crypto blocks and native backend | `block_crypto_test.dart`, `sodium_crypto_test.dart`, `crypto_wipe_test.dart`, `performance_floor_test.dart` |
| Database and schema | `database_test.dart`, `database_encryption_test.dart`, `job_dao_test.dart` |
| Import and transfer queue | `transfer_test.dart`, `streaming_upload_test.dart`, `transfer_queue_test.dart`, `finalize_import_test.dart`, `bundled_files_test.dart`, `bundle_test.dart` |
| Restore and metadata | `metadata_restore_test.dart`, `metadata_compaction_test.dart`, `bootstrap_test.dart`, `onboarding_test.dart`, `vault_discovery_test.dart`, `telegram_environment_test.dart` |
| TDLib gateway | `tdlib_gateway_test.dart`, `tdlib_transport_test.dart`, `tdlib_auth_test.dart`, `metadata_gateway_tdlib` coverage in gateway tests |
| Media streaming | `media_stream_test.dart`, `stream_server_test.dart`, `range_parser_test.dart`, `open_media_stream_leak_test.dart` |
| Viewer and players | `media_view_test.dart`, `media3_player_test.dart`, `document_preview_test.dart`, `document_reader_test.dart`, `pdf_view_test.dart`, `viewer_gallery_test.dart`, `viewer_ocr_test.dart` |
| Library home, grid, folders | `library_shell_test.dart`, `library_file_manager_test.dart`, `category_screen_test.dart`, `recent_test.dart`, `masonry_grid_test.dart`, `search_rewind_test.dart`, `archive_screen_test.dart`, `trash_screen_test.dart` |
| Design, accessibility, layout | `ux_polish_test.dart`, `accessibility_ux_test.dart`, `responsive_layout_test.dart`, `shell_accessibility_test.dart`, `l10n_test.dart` |
| Updates, lock, sharing | `update_test.dart`, `app_lock_test.dart`, `share_service_test.dart`, `share_inbox_test.dart` |
| Recovery CLI | `tool/orbit_cli/test/orbit_recover_test.dart` |

Harness notes:

- `app/test/ui_harness.dart` builds a full app with an in-memory or temp vault.
- `app/test/bootstrap_harness.dart` drives the bootstrap state machine with
  fakes.
- `app/test/sqlcipher_host.dart` loads host SQLCipher before the first sqlite3
  call. Tests that need it skip when it is missing.
- `app/test/fixtures/` holds generated Office fixtures.
- Async work inside `testWidgets` needs `tester.runAsync(...)` when it touches
  real files, isolates, or platform timers.
- Media3 playback is faked in widget tests. Real Media3 is covered only by the
  Android e2e suite.

## Debugging recipes

### Restored vault shows files but a file will not open or play

1. Confirm the restore created versions and parts: check
   `MetadataSync.restoreInto` and `db.allVersionsWithParts()`.
2. For video or audio, call `VaultService.openMediaStream(nodeId)` in a test
   and fetch byte ranges through the loopback URL. See
   `media_stream_test.dart` for the restored multi-part video test.
3. For Telegram-backed vaults, trace `TdlibGateway.downloadRange`:
   `getRemoteFile` returns a local file id, `downloadFile` takes the range, and
   `getFileDownloadedPrefixSize` reports progress from that offset.
4. Check the JSON response field shapes against the TDLib API reference. The
   common mismatch is `fileDownloadedPrefixSize.size` versus
   `downloaded_prefix_size`.

### A tile shows a type icon instead of a thumbnail

Check `VaultService.thumbnailEntryFor`, `ThumbnailGenerator`, and the native
`ThumbnailBridge.kt`. Video and audio frame extraction needs the loopback range
server and the Android media bridge. A cache hit intentionally works without
touching the gateway.

### Widget test overflows or misses a tap

- Text scaling is tested at 200 percent. Wrap labels with `Flexible`, use
  `FittedBox` only where the design allows it, and check scrolling content with
  `ensureVisible`.
- Finds below the fold are still in the tree but do not hit test. Scroll first.
- Fix the layout for small widths instead of weakening the test. Use the
  existing keys to locate widgets.

### Release build fails

Release builds require `app/android/key.properties` and the Orbit release
keystore. See `docs/RELEASE.md`. The release workflow reconstructs the keystore
from repository secrets. Never add a debug-key fallback and never commit the
keystore or passwords.

### Live Telegram restore still fails

Live device proof is separate from unit tests. Capture `adb logcat` for
`GatewayFailure`, TDLib errors, and Media3 errors. Do not paste keys, tokens,
loopback URLs, or vault paths into public issues. Use
`sanitizeMediaError` and `sanitizeOrbitPlaybackError` when surfacing details.

## Definition of done

Every change needs:

1. The behavior change and its tests.
2. `dart format` and `flutter analyze` clean.
3. Full `flutter test --concurrency=1` green, including CLI tests when touched.
4. Updated strings in English, Spanish, and Hindi with regenerated l10n.
5. Updated docs when behavior, format, release process, or design tokens
   change.
6. An honest verification note. Say what ran and what was skipped or unproven.

Never commit: keystores, passwords, `key.properties`, `.mjs` migration scripts,
generated plaintext, personal screenshots, or temporary logs.

## File map

| Path | Responsibility |
| --- | --- |
| `app/lib/main.dart` | Provider graph, bootstrap, update checks, camera scan |
| `app/lib/app_shell.dart` | Tab shell, bottom nav, search circle, update banner |
| `app/lib/db/database.dart` | Drift schema, migrations, SQLCipher, queries |
| `app/lib/vault/` | Vault service, environment, recovery phrase, metadata, thumbnails, parity, playback store |
| `app/lib/core_crypto/` | Block cipher, libsodium backend, HMAC |
| `app/lib/core_models/` | Shared models and file kind filters |
| `app/lib/core_sync/` | Operation reducer and log types |
| `app/lib/core_transfer/` | Part upload, download, reassembly, streaming upload |
| `app/lib/streaming_server/` | Loopback range server and block sources |
| `app/lib/telegram_gateway/` | Gateway interface, local and TDLib implementations, auth, transport |
| `app/lib/transfers/` | Queue, foreground service, transfer UI |
| `app/lib/viewer/` | Image, video, audio, PDF, document, OCR viewer |
| `app/lib/library/` | Home, categories, recent, search, trash, tags, storage, rewind, sidebar |
| `app/lib/onboarding/` | Welcome, restore, Telegram sign-in |
| `app/lib/security/` | App lock, lock screen, stores |
| `app/lib/updates/` | GitHub release checks and installer sheet |
| `app/lib/ui/` | Tokens, theme, components, gallery, masonry grid, feedback widgets |
| `app/android/app/src/main/kotlin/com/sachind6/orbit/` | Native bridges and services |
| `app/test/` | Flutter unit, widget, golden, and migration tests |
| `app/e2e/` | Android end-to-end suite |
| `tool/orbit_cli/` | Offline recovery CLI |
| `docs/` | Design, UX, release, format, recovery, ADRs, site |
