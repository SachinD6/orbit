# Contributing to Orbit

Orbit is a privacy tool. Correctness, honesty, and keeping existing vaults readable matter more than speed. Most contributors are agents; this file is written as steps with checkable done-states, not prose advice.

## Start here (in order)

1. Read this file fully, then `AGENTS.md` (invariants, ten lines).
2. Open an issue first for anything larger than a small fix. Design decisions get an ADR in `docs/adr/`.
3. Make a branch. `main` accepts pull requests only.
4. Run the verification commands below. Green means exit 0 and the stated output.
5. Open the pull request with the template filled in.

Done state for a change: analyze clean, full relevant tests green, PR checks green.

## Setup and verification commands

Flutter is pinned in CI (`.github/workflows/ci.yml`); match it locally when output differs. `flutter` and `dart` must be on PATH.

```
cd app
flutter pub get
dart format --output=none --set-exit-if-changed \
  $(find lib test -name '*.dart' -not -path 'lib/l10n/gen/*')
flutter analyze            # done: "No issues found!"
flutter test --concurrency=1   # done: "All tests passed!", 0 failures
flutter build apk --debug  # done: debug APK produced
```

Recovery CLI (touch `tool/orbit_cli/`):

```
cd tool/orbit_cli
dart pub get
dart format --output=none --set-exit-if-changed bin test
dart analyze
dart test                  # done: "All tests passed!" (6 tests)
```

End-to-end (needs a booted emulator with `sample.mp4` in `Download/`):

```
cd app && flutter build apk --debug
cd app/e2e && npm install && npm test
```

Golden tests: `flutter test --update-goldens test/responsive_layout_test.dart` refreshes `app/test/goldens/design_gallery_light.png`. Eyeball the diff before committing it.

Host tests need libsodium (`sudo apt-get install libsodium23` on Debian/Ubuntu). Local database tests skip silently when host SQLCipher is absent; CI builds it, so a local skip proves nothing about those paths.

## Repo map

| Path | What lives there | Reach for it when |
|---|---|---|
| `app/lib/ui/` | Theme, tokens, shared widgets, `orbit_feedback.dart` (toast, confirm dialog, busy button) | Any visual or interaction change. Read `docs/DESIGN_SYSTEM.md` first. |
| `app/lib/library/` | File manager screens and actions | Browsing, selection, move/copy, trash, search, tags |
| `app/lib/viewer/` | Media, PDF, document, OCR viewers; `legacy_office.dart` | Preview or playback work |
| `app/lib/vault/` | VaultService, crypto-facing storage, thumbnails, environments | Storage, thumbnails, restore, sync. Highest care. |
| `app/lib/onboarding/` | Welcome, restore, Telegram sign-in | Anything before first unlock |
| `app/lib/telegram_gateway/`, `app/android/.../kotlin/` | TDLib gateway, Android bridges | Telegram or native-channel work |
| `app/lib/l10n/` | `app_en.arb` (source), `app_es.arb`, `app_hi.arb`, `gen/` (generated) | New UI strings. Add to all three ARBs, then `flutter gen-l10n` in `app/`. |
| `app/lib/db/` | Drift/SQLCipher schema | Schema work needs a migration test per version step |
| `tool/orbit_cli/` | Offline recovery CLI | Phrase-to-export tooling |
| `app/test/` | Widget, unit, golden tests (helpers: `ui_harness.dart`, `bootstrap_harness.dart`) | Every behavior change lands a test here |
| `docs/` | `DESIGN_SYSTEM.md`, `UX_RESEARCH.md`, `RELEASE.md`, `DATA_FORMAT.md`, ADRs | Design tokens, release steps, format specs, decisions |

Dependency direction points inward: UI calls vault/use-case code, use cases call crypto and gateways. UI never imports gateways or crypto directly when a use case exists.

## Invariants (break = reject)

- Existing vaults stay readable. No format change lands without a migration path and a test vector. Schema version bumps require migration tests.
- The local database is the UI's source of truth. Network work is background reconciliation, and browsing never waits on a spinner for the network.
- Errors say what happened, what the app is doing, and one next action. Empty states explain the next action instead of showing blank space.
- Widget `Key`s and semantics labels are contracts with tests and e2e. Rename them only with their tests in the same PR.
- Destructive actions confirm first (`OrbitConfirmDialog`). Actions that wait show a busy state (`OrbitBusyButton` or equivalent) and ignore double taps.
- Toasts go through `OrbitToast` so position stays fixed above bottom bars and media controls.
- Every non-folder row shows a thumbnail when one can be generated (`FileTile`/`ThumbnailImage`); swipe image galleries stay image-only.
- New strings land in English, Spanish, and Hindi together, then `flutter gen-l10n`. Generated files in `lib/l10n/gen/` are committed and excluded from the format gate.
- No analytics, telemetry, or hosted backend without an explicit ADR. No secrets, API hashes, keystores, or `app/android/key.properties` in git. Android backup stays off.
- Migration/helper `.mjs` scripts stay local; do not commit them to a PR.

## How changes ship

1. Branch, change, verify with the commands above.
2. Pull request using `.github/PULL_REQUEST_TEMPLATE.md`: problem, approach, verification output, screenshots for UI, risk and rollback note. CODEOWNERS requests review automatically.
3. CI gates merge: format check, `flutter analyze`, full suite, debug APK, CLI tests, CodeQL, secret scan. `main` requires the `test` and `cli` checks green.
4. Maintainers only: bump `version:` in `app/pubspec.yaml`, add `docs/RELEASE_NOTES_<version>.md`, update size/version lines in `README.md`, `docs/index.html`, and `STATUS.md`, run the pre-live checklist in `docs/RELEASE.md`, tag `v<version>`. The release workflow signs, verifies, and publishes.

## Common traps

- `flutter test` without `--concurrency=1` can flake on timing-sensitive widget tests. Match CI.
- A test that awaits real async work inside `testWidgets` stalls on the fake clock. Warm caches inside one `tester.runAsync(...)` block.
- Changing a shared helper changes every caller. Grep all callers before editing, then fix once in the shared code.
- `gen-l10n` output differs when ARB files drift. Regenerate and commit `gen/` in the same PR as the ARB change.
- Release builds fail in Gradle without a complete `app/android/key.properties`. Debug builds work without it. Never add a debug-key fallback.

By contributing you agree that your work is licensed under the MIT license.
