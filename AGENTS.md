# AGENTS.md

Read `CONTRIBUTING.md` and `docs/AGENT_GUIDE.md` before the first edit. This
file holds the rules that must hold on every run and the fastest path to the
right subsystem.

## Start here

1. Read `CONTRIBUTING.md` for setup, commands, tests, and the ship pipeline.
2. Read `docs/AGENT_GUIDE.md` for architecture, data flows, task recipes,
   debugging steps, and the test map.
3. Read the pointer doc for the area you touch before editing it.
4. Make the smallest change that fully solves the task, with a test that fails
   when the behavior breaks.
5. Run the verification commands below and report what ran, what passed, and
   what remains unproven on a real device.

## Hard invariants

- Existing vaults stay readable. Format or schema changes ship with a migration
  and a test vector.
- `main` takes pull requests only. Done means `flutter analyze` clean, format
  clean, relevant tests green, full app suite green, and PR checks green.
- Widget keys and semantics labels are contracts. Change them only with their
  tests and e2e in the same PR.
- Destructive actions confirm first with `OrbitConfirmDialog`. Waiting actions
  show a busy state and ignore double taps.
- New strings land in English, Spanish, and Hindi in the same PR, followed by
  `flutter gen-l10n`. Commit `app/lib/l10n/gen/` with the ARB files.
- No secrets in git. No analytics, telemetry, or hosted backend without an ADR.
  Android backup stays off.
- Never commit keystores, passwords, `app/android/key.properties`, or `.mjs`
  migration and helper scripts.
- Errors say what happened, what the app is doing, and one next action. Empty
  states explain the next action.
- Every non-folder file row shows a thumbnail when one can be generated.
- Use shared tokens, theme colors, and feedback widgets from `app/lib/ui/`. Do
  not add a second snackbar helper, dialog style, or hardcoded color.

## Pointers (read when the branch fires)

- Visual, spacing, motion, home, or grid work: read `docs/DESIGN_SYSTEM.md`,
  then `docs/UX_RESEARCH.md`.
- Release, version bump, or signing: read `docs/RELEASE.md` and follow its
  checklist in order.
- Storage format, crypto, schema, or restore format: read
  `docs/DATA_FORMAT.md` and the matching ADR in `docs/adr/`. Also read
  `SECURITY.md` and `THREAT_MODEL.md`.
- Telegram behavior, captions, discovery, or terms risk: read
  `docs/TELEGRAM_CONSTRAINTS.md` and
  `docs/adr/ADR-005-telegram-terms-risk.md`.
- Viewer, media streaming, or playback: read the streaming and playback
  sections of `docs/AGENT_GUIDE.md`.
- Tests, harnesses, or flaky widget tests: read the testing map and debugging
  recipes in `docs/AGENT_GUIDE.md`.

## Commands

App checks from `app/`:

```bash
flutter pub get
find lib test -name '*.dart' -not -path 'lib/l10n/gen/*' -print0 \
  | xargs -0 dart format --output=none --set-exit-if-changed
flutter analyze
flutter test --concurrency=1
flutter build apk --debug
```

Recovery CLI checks from `tool/orbit_cli/` when touched:

```bash
dart pub get
dart format --output=none --set-exit-if-changed bin test
dart analyze
dart test
```

If `flutter` and `dart` are not on `PATH`, locate the pinned SDK before giving
up. On this machine it may live under `$HOME/flutter-sdk/bin`. Confirm with
`flutter --version`; CI pins Flutter 3.24.5 and Dart 3.5.4. The app and CLI use
the same Dart SDK.

## Architecture in one screen

- `app/lib/main.dart` owns providers, bootstrap, update checks, and camera scan.
- `app/lib/vault/vault_environment.dart` opens one vault directory, SQLCipher
  database, and local or Telegram gateways. Only `VaultOpenIntent.createNew`
  may provision a channel. Restore and reopen trial-decrypt existing channels.
- `app/lib/vault/vault_service.dart` is the use-case layer over the database and
  gateway. UI talks to this service, not to raw crypto or TDLib.
- `app/lib/vault/metadata_sync.dart` encrypts operation logs and snapshots.
  Restore loads the latest snapshot, seeds the reducer, then replays later ops.
- `app/lib/db/database.dart` is Drift with SQLCipher at schema version 6. The
  local index is a cache, not the only durable copy.
- `app/lib/streaming_server/` and `app/lib/vault/` serve encrypted range reads
  over a loopback server with a token. Video and audio stream through
  `MediaView` and Android Media3.
- `app/lib/telegram_gateway/` holds the gateway interface and local and TDLib
  implementations. TDLib returns `fileDownloadedPrefixSize.size` and measures
  `downloaded_prefix_size` from `download_offset`.
- `app/lib/library/` owns home, categories, recent, search, trash, tags,
  storage, and rewind. `app/lib/viewer/` owns image, video, audio, PDF,
  document, and OCR views.
- `app/lib/ui/` owns tokens, theme, components, the masonry grid, and feedback
  widgets.

## Task map

| Task | Read first | Main files | Add tests in |
| --- | --- | --- | --- |
| Home redesign or responsive layout | `docs/DESIGN_SYSTEM.md` | `app/lib/library/library_screen.dart`, `app/lib/ui/components.dart` | `library_shell_test.dart`, `accessibility_ux_test.dart`, `ux_polish_test.dart` |
| Category or Recent grid | `docs/DESIGN_SYSTEM.md` | `app/lib/ui/masonry_grid.dart`, `category_screen.dart`, `recent_screen.dart` | `masonry_grid_test.dart`, `category_screen_test.dart`, `recent_test.dart` |
| Video or audio playback | `docs/AGENT_GUIDE.md` | `app/lib/viewer/media_view.dart`, `vault_service.dart`, `streaming_server/`, `tdlib_gateway.dart` | `media_view_test.dart`, `media_stream_test.dart`, `tdlib_gateway_test.dart` |
| Restore or Telegram open | `docs/DATA_FORMAT.md`, ADR-002, ADR-007 | `vault_environment.dart`, `metadata_sync.dart`, `onboarding_screen.dart`, `main.dart` | `metadata_restore_test.dart`, `vault_discovery_test.dart`, `onboarding_test.dart` |
| Database schema | `docs/DATA_FORMAT.md` | `app/lib/db/database.dart` | Migration tests plus `database_test.dart` |
| Crypto, parts, or bundles | `SECURITY.md`, `THREAT_MODEL.md`, `docs/DATA_FORMAT.md` | `app/lib/core_crypto/`, `core_transfer/`, `part_envelope.dart` | The matching crypto, transfer, and bundle tests |
| New UI string | `docs/AGENT_GUIDE.md` | `app/lib/l10n/app_en.arb`, `app_es.arb`, `app_hi.arb` | `l10n_test.dart` when placeholders change |
| Settings, updates, sharing | relevant ADR or doc | `app/lib/settings/`, `updates/`, `sharing/`, `security/` | Matching feature test |
| README, site, screenshots | `docs/RELEASE.md` | `README.md`, `docs/index.html`, `docs/img/` | Eyeball every refresh |

## Common traps

- Run `flutter test --concurrency=1`. Parallel widget tests flake on timing.
- Preserve existing widget keys and semantics labels when refactoring. Tests and
  the e2e suite use them as public contracts.
- Host SQLCipher missing makes database tests skip silently. Check the test
  output for skipped tests before claiming a database path passes.
- Async work inside `testWidgets` needs `tester.runAsync(...)` when it touches
  real files, isolates, or platform timers.
- A finder below the fold still exists but cannot be tapped. Use
  `ensureVisible` or scroll before tapping after layout changes.
- `gen-l10n` output drifts if only one ARB changes. Regenerate and commit
  `app/lib/l10n/gen/` with all three ARB files.
- Release builds fail without `app/android/key.properties`. Debug builds work
  without it. Never add a debug-key fallback.
- Live Telegram proof covers single-part upload and read-back. Multi-GB upload,
  process-kill resume, FloodWait, second-device restore, and restored remote
  video still need real-device checks. Say so instead of claiming coverage.
- Screenshots and docs claims must match the build that lands them. Capture
  fresh images from the changed build and update version and size lines
  together.
