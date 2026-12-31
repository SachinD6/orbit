# CI performance and quality

This document records what CI cost before the December 2026 rework, what
changed, the measurements behind each choice, and why the remaining time is a
floor rather than an oversight. Numbers labelled "GitHub median" come from
the 12 most recent successful `ci` runs on GitHub at the time of writing
(step timings read through `gh run view`). Numbers labelled "local" come
from a clean checkout of `main` on a development machine; they prove
structure (what runs, what passes, what a gate catches), not absolute
GitHub timings.

## Baseline: one serial job did almost everything

The old `test` job ran format, analyze, the full test suite, and the debug
APK build one after another. Median step times, GitHub, n=12:

| Step | Median | Share of job |
| --- | ---: | ---: |
| `flutter test --concurrency=1` | 287s | 48% |
| `flutter build apk --debug` | 227s | 41% |
| Build host SQLCipher | 26s | 4% |
| Install Android NDK and CMake | 24s | 4% |
| `flutter analyze` | 22s | 4% |
| Flutter setup (`flutter-action`) | 10s | 2% |
| `flutter pub get` | 8s | 1% |
| Install libsodium | 4s | 1% |
| Format check, checkout, upload, setup | ~11s | 2% |

The job took about 559s at the median and 9 to 14 minutes across observed
runs. The `cli` job already ran in parallel and took about 60s, so the
`test` job alone set the wall clock. Two facts drove the design:

1. Tests plus the APK build are 89% of the job, and they do not depend on
   each other. Running them in parallel converts their sum into their max.
2. Everything else is setup. Jobs that split work pay setup again, so
   splitting only wins while each piece stays larger than its setup.

Two reliability findings came from the same history:

- The nightly run on 2026-12-29 failed only at `flutter build apk --debug`
  with `Could not resolve com.squareup:javawriter:2.5.0`, a transient Maven
  download failure, after every test passed. Gradle dependency caching plus
  one retry on the build step address exactly this failure.
- The weekly secret scan failed with one gitleaks finding:
  `telegramFloodWaitSettingKey = 'telegram.flood_wait_until_ms_v1'` in
  `app/lib/vault/vault_environment.dart`, flagged by `generic-api-key`. The
  value is a SQLCipher settings-row name, not a credential. See
  "Quality changes" below.

## New layout

```text
lint ────────┐
app-test (0) ─┤
app-test (1) ─┼──> test (gate)   cli (unchanged, parallel)
build ────────┘
```

| Job | Does | Needs at setup |
| --- | --- | --- |
| `lint` | pub get (lockfile enforced), format, analyze with `--fatal-infos --fatal-warnings`, generated-localization drift check | Flutter only; no Java, NDK, libsodium, or SQLCipher |
| `app-test` shard 0/1 | libsodium, host SQLCipher (cached), `flutter test --concurrency=1 --total-shards=2 --shard-index=N` | Flutter and the cached SQLCipher library |
| `build` | Gradle-cached Java, Flutter, NDK/CMake (cached), `flutter build apk --debug` with one retry, APK upload | Java, Android SDK |
| `cli` | unchanged checks with `dart pub get --enforce-lockfile` | Flutter (for its Dart) |
| `test` | aggregate gate; passes only when `lint`, `app-test`, and `build` all succeed | nothing; runs a shell check |

Branch protection on `main` requires checks named `test` and `cli`
(verified through the GitHub API before the change). Job ids were chosen so
those exact names still report: `cli` is untouched in name, and the gate job
has id `test` with `if: always()` so it reports failure whenever any job it
needs fails, is cancelled, or is skipped. No repository settings change is
needed or wanted.

### Gate equivalence

Every old gate still runs, in the same form, plus the additions marked new:

| Old step | New home | Change |
| --- | --- | --- |
| Format check (app) | `lint` | same command |
| `flutter analyze` | `lint` | stricter: `--fatal-infos --fatal-warnings` (new) |
| `flutter pub get` | `lint`, `app-test`, `build` | `--enforce-lockfile` (new) |
| `flutter test --concurrency=1` | `app-test` shards | same suite, split by the test runner's own sharding; per-shard concurrency still 1 |
| Host SQLCipher build | `app-test` | cached; build only when the cached library is missing or fails to load |
| NDK/CMake install | `build`, CodeQL, release | cached; install only on cache miss |
| `flutter build apk --debug` | `build` | Gradle cache (new), one retry on failure (new) |
| APK artifact upload | `build` | unchanged name, path, and retention |
| CLI format, analyze, test | `cli` | `--enforce-lockfile` (new) |
| Release analyze and test | `release` | format check added (it was missing), lockfile enforced, caches and build retry added |
| CodeQL (3 languages) | `analyze` matrix | Gradle and NDK caches, lockfile enforced, build retry, PR path filter, superseded PR runs cancelled |

### Why two shards and not more

Wall clock after the split is `max(lint, slowest shard, build) + gate`.
With GitHub medians, a shard costs about 287/2 + ~28s setup ≈ 175s, and
the build about 227 + ~45s setup ≈ 270s before its cache savings. The build
is therefore the bottleneck: a third or fourth shard would cut shard time
that is already below the build, buying zero wall clock while paying full
setup (Flutter, libsodium, cached SQLCipher, pub) per extra shard. Two is
the largest shard count that can still change the result. Local runs
confirm the suite splits evenly enough for this: see "Measurements".

## Quality changes

Each addition was tested against a case it must catch and a case it must
pass. A gate that cannot fail is not a gate.

1. **`flutter analyze --fatal-infos --fatal-warnings`.** Clean `main`
   reports "No issues found", so the stricter gate costs nothing today and
   fails the build on the first future info-level regression.
2. **Generated-localization drift check.** `lint` runs `flutter gen-l10n`
   and fails if `lib/l10n/gen` differs from what is committed. Verified
   locally: the clean tree passes; editing one ARB value without
   regenerating fails (the `AGENTS.md` drift trap is now enforced).
3. **`--enforce-lockfile` everywhere.** This immediately caught a real
   stale lockfile: `tool/orbit_cli/pubspec.lock` still recorded
   `orbit 0.33.3+48` after the app moved to `0.33.4+49`. Plain
   `dart pub get` had been silently rewriting it in CI. The lockfile is
   regenerated in this change (one-line version sync), and both packages
   now prove lockfile sync on every run.
4. **One retry on APK builds.** Bounded to a single retry and announced
   with a `::warning::`. A real compile error still fails; the 2026-12-29
   transient Maven failure class no longer fails a green tree.
5. **`.gitleaks.toml` false-positive fix.** The config keeps the full
   default rule set (`[extend] useDefault = true`; without this a custom
   config silently disables every rule, which a planted-secret control
   caught during testing) and allowlists only the two exact settings-key
   assignments. Verified with gitleaks 8.30.0: full-history scan of 490
   commits goes from 13 findings (all the same two constants) to zero; a
   planted `AKIA…` secret is still flagged; the same constant name holding
   a real secret value is still flagged; the false-positive line alone is
   suppressed only with the config.
6. **CodeQL pull-request paths.** CodeQL is not a required check, and its
   languages cover only `app/`, `tool/`, and `.github/`. Docs-only pull
   requests now skip an 8-minute scan of unchanged code; every code change
   still gets the full matrix, as do pushes to `main` and the weekly run.

## Measurements (local, clean checkout)

Clean checkout of `main` (commit `12d053a`), Flutter 3.24.5, host
SQLCipher and libsodium installed. The machine was shared with another
test process, so absolute times are inflated versus GitHub; the counts,
pass/fail results, and ratios are the evidence.

| Check | Result |
| --- | --- |
| Full suite, `--concurrency=1 --machine` | 1050 tests, 1050 passed, 8m59s |
| Shard 0 of 2, same flags plus `--total-shards=2 --shard-index=0` | 558 tests, 558 passed, 6m04s |
| Shard 1 of 2 | 492 tests, 492 passed, 6m29s |
| Shard partition | overlap 0; union 1050, exactly the unsharded set; nothing missing, nothing extra |
| `flutter analyze` | "No issues found" in 16.7s; also clean with `--fatal-infos --fatal-warnings` |
| Format check | 240 files, 0 changed, 4.0s |
| `flutter gen-l10n` drift gate | clean tree passes; one edited ARB value fails |
| `flutter pub get --enforce-lockfile` (app) | exit 0 |
| `dart pub get --enforce-lockfile` (CLI) | exit 65 before the lockfile regeneration in this change, exit 0 after |
| Cold Gradle build (first build on the machine) | 377.7s for `assembleDebug` |
| Warm fat build, both ABIs (GitHub does this) | 79.9s |
| Warm single-ABI build (`--target-platform android-arm64`) | 79.2s, and the APK still packages both ABIs' plugin libraries |
| Gate shell logic | exit 0 when all needs succeed; exit 1 on a failed shard and on a cancelled job |
| SQLCipher cache smoke test | the cached `libsqlcipher.so` loads through `ctypes.CDLL`; a library that fails to load falls back to a verified rebuild |
| gitleaks 8.30.0 full-history scan | 13 findings without `.gitleaks.toml`, 0 with it; planted secrets still found (see Quality changes) |

Two structural conclusions follow:

1. Sharding splits test execution, but both shards load almost every suite
   (107 and 101 of 107 files), so suite compilation is paid twice. A shard
   is therefore more than half the unsharded cost locally. Projected onto
   the GitHub median, a shard lands around 175 to 230s including setup:
   at or below the build job either way, which is all the design requires.
2. The warm single-ABI and fat builds are identical within a second,
   because Dart and Kotlin compilation dominate and `--target-platform`
   does not stop Gradle packaging both ABIs' plugin libraries. Splitting
   the build by ABI would duplicate the shared work and save nothing. The
   378s cold versus 80s warm gap shows what the Gradle cache is for.

## Rejected optimizations

| Idea | Why not |
| --- | --- |
| `flutter test --concurrency` above 1 | `docs/AGENT_GUIDE.md` and `AGENTS.md`: several widget tests are timing-sensitive in parallel. Sharding keeps per-runner concurrency at 1. |
| 3+ test shards | Build-bound; see "Why two shards". Extra shards add setup and runner minutes for zero wall-clock gain. |
| Build one ABI only | Measured locally: warm fat build 79.9s, warm `--target-platform android-arm64` build 79.2s, and the single-ABI APK still packages both ABIs' plugin libraries. There is no time to save, and the fat APK remains the only per-PR proof that the x86_64 (emulator) native build compiles. |
| Paths filters on `ci.yml` | `test` is a required check. A workflow that never starts reports no `test` check and blocks merge. The win would also be limited to docs-only PRs. CodeQL, which is not required, does use paths. |
| Standalone Dart for `cli` | The CLI tests resolve the app package through Flutter's Dart today. A second toolchain risks version drift from the pinned Flutter 3.24.5 / Dart 3.5.4 pair, and `cli` (about 60s, parallel) is never the bottleneck. |
| SQLCipher cache with `restore-keys` fallback | A prefix fallback could restore a library built against a different OpenSSL. The exact key plus a load test (`ctypes.CDLL`) before use means a bad cache entry triggers a rebuild instead of silently skipping the database tests, which is how a missing host library already degrades. |
| Larger or paid runners | Not a configuration-only change, and unnecessary: the bottleneck after this change is one Gradle invocation, which core count helps only modestly. |
| Coverage gate | No coverage baseline or threshold exists in the repo. Adding `--coverage` slows every shard to produce a number nothing enforces. Recorded as future work, not a gate. |
| Splitting the release job | Release runs per tag, not per PR, and its steps share one signing context. It received the same caches, lockfile, format, and retry changes without restructuring. |

## The remaining floor, and what would have to change to beat it

After this change the predicted wall clock is the build job: about 4.5 to
5 minutes (227s median build, plus roughly 45s of setup that caching then
shrinks), plus a few seconds of gate. That is a 40 to 50 percent cut from
the 559s median, at roughly 30 percent more runner-minutes because setup
runs once per parallel job. The repo is public, so runner-minutes are not
billed; on a private repo that trade would need re-weighing.

No remaining step can be removed without removing a gate, and no remaining
serial chain can be split further:

- The APK build is one Gradle invocation. Measured above, a single-ABI
  build takes the same time as the fat build and still packages both ABIs'
  plugin libraries, so splitting it by ABI would compile all Dart and
  Kotlin code twice, change the uploaded artifact from one fat APK to two
  split APKs, and save nothing.
- Test time is the suite itself. At two shards it sits below the build, so
  more parallelism cannot show up in the wall clock.
- Setup per job (checkout about 3s, Flutter about 10s, pub about 8s) is
  already cached by `flutter-action`; what remains is extraction and
  verification of those caches.

Beating this floor needs one of: fewer tests, a smaller native build
(single ABI, or dropping pdfrx's per-ABI compile from the PR path), bigger
runners, or accepting parallel widget tests and their flake risk. Each
trades away coverage, money, or reliability, which is why this change stops
here.

## Verify after merge

1. `gh run list --workflow=ci.yml --limit 10` and compare job durations
   with the baseline table; expect `test` (gate) to land near the `build`
   job time plus seconds, roughly half the old job.
2. Confirm the checks on a pull request are exactly `test` and `cli` as
   required, plus the informational `lint`, `app-test (0)`, `app-test (1)`,
   and `build`.
3. `/tmp` tooling used for this analysis (actionlint 1.7.7, gitleaks
   8.30.0) is not committed. Re-run `actionlint .github/workflows/` after
   any workflow edit.
4. Rollback is a plain revert of the workflow commits; branch protection
   was never changed, so a revert restores the old pipeline exactly.
