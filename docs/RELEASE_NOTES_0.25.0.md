# Orbit 0.25.0

Orbit 0.25.0 is a premium feel pass: a rebuilt onboarding flow, a fixed Telegram sign-in (country picker, real loading states, no more silent empty vaults), denser Library design with proper icons, and a production pipeline that gates and publishes every release.

## What changed

### Onboarding

- Welcome screen fills the viewport: gradient logo mark, value rows with tinted icon badges, icon buttons, and actions anchored at the bottom instead of a top cluster over dead space.
- Restore step keeps actions close to the phrase field and offers an explicit create-new path once Telegram is connected.
- The minimum Android version is now Android 8.0 (API 26), matching the published requirement. Native libraries stay compressed in the APK, so the download size did not grow.

### Telegram sign-in

- Searchable country-code picker on the phone step (defaults to +91). A national trunk zero is dropped before prefixing, and numbers already starting with + are kept as typed.
- Send code, Verify code, and Sign in show a busy spinner from tap until the next step or an error, and ignore double taps.
- Sign-in from Welcome no longer silently creates a brand-new vault. Phone sign-in proves the Telegram account; it cannot decrypt an existing vault. Returning users now land on Restore to enter their 24-word phrase, and first-time users get an explicit create option.

### Library and icons

- Filled rounded icons with per-category colors: blue photos, violet videos, green audio, amber documents, accent folders.
- Cards and the hero summary gain hairline borders and a quiet gradient; category tiles are denser with tinted icon badges, semibold labels, and counts.

### Pipeline and repo

- CI gains a format gate, nightly runs, least-privilege permissions, timeouts, and a debug APK artifact. CodeQL (Java/Kotlin via a manual Android build, JavaScript/TypeScript) and a gitleaks secret scan gate every PR. Dependabot proposes weekly updates.
- Releases are automated: pushing a `v<version>` tag builds the signed APK in `.github/workflows/release.yml`, verifies signer, ABIs, and version, stamps the SHA-256 into the release notes, and publishes the GitHub release.
- `main` is protected (pull requests only, `test` and `cli` checks required). PR and issue templates plus CODEOWNERS route review automatically.
- `CONTRIBUTING.md` is rewritten for agent contributors (exact commands with done-states, repo map, invariants, traps) and a root `AGENTS.md` carries the always-on rules with pointers to the design, release, and format docs.
- Metadata sweep: canonical repo description, homepage, and topics; README, site, INSTALL, and STATUS wording and sizes corrected.

## Verification

- Release APK: 55,845,270 bytes (55.8 MB), versionCode 29, versionName 0.25.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64, minSdk 26. `libtdjson.so` stays arm64 only; PDFium, pdfrx, and Media3 libraries are packaged for both ABIs with compressed jniLibs.
- SHA-256 of `Orbit.apk`: 6559a3ea8934fb60d35304493ffc62b89a997cb8d7ecbdc42c45c95dcc03d724
- App suite: 797 tests pass, 2 skipped by design. CLI: 6 tests pass. `flutter analyze` and `dart analyze` clean. Format gate clean.
- Release APK e2e on Android 14 x86_64 emulator: 3 of 3 tests passed in 88.6 seconds against the signed release build, covering vault creation, video import, relaunch persistence, video gestures and controls, orientation, fullscreen back handling, and Favorites.
- Release build smoke-checked on the emulator: welcome screen with distributed layout and value rows, Telegram credentials step with clustered form actions, no crashes in logcat.

## Notes

- Existing vaults, files, playback positions, and settings stay intact. No database schema change and no new dependencies.
- Requires Android 8.0 or newer. Devices on Android 5.1 to 7.1 should stay on 0.24.0.
- Same Orbit release signing key as 0.24.0, so 0.24.0 updates in-app. Users on 0.20.0 or 0.21.0 still need one manual install because of their own FileProvider bug.
- Returning Telegram users: after reinstalling, use Restore vault, connect the same Telegram account first, then enter your 24-word recovery phrase. Phone sign-in alone cannot decrypt your vault.
