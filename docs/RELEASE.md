# Release process

Orbit ships like a normal production app: changes land through pull requests, CI gates every merge, and a tag-triggered workflow builds and publishes the signed APK. The maintainer still runs the pre-live checklist on a real device before tagging.

## Pipeline at a glance

1. **Branch.** Work on a branch. `main` is protected: pull requests only, and the `test` and `cli` status checks must pass.
2. **Pull request.** Fill in the PR template, run the checks below, attach screenshots for UI changes. CODEOWNERS requests review automatically.
3. **Merge.** Squash or merge once CI is green. Dependabot opens weekly dependency PRs the same way.
4. **Bump and tag.** Bump `version:` in `app/pubspec.yaml`, write `docs/RELEASE_NOTES_<version>.md`, update the size/version lines in `README.md`, `docs/index.html`, and `STATUS.md`, then push tag `v<version>`.
5. **Automated release.** `.github/workflows/release.yml` builds the signed APK on the tag, verifies the signer certificate, ABIs (`libtdjson.so` arm64 only), and version against the tag, prints the SHA-256, and publishes the GitHub release with asset `Orbit.apk` and the release notes. The stable link `https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk` keeps working, and the in-app updater reads the asset digest or the `SHA-256 of Orbit.apk` line in the notes.
6. **Write for two readers.** Keep `## What changed` in plain user language. Put build sizes, hashes, test counts, emulator results, and internal identifiers under `## Verification`. The in-app update sheet filters out verification sections and technical lines automatically, but clean notes still read better on GitHub and in update prompts.

## Signing key

The release key lives outside the repository.

- Keystore. `~/.orbit-signing/orbit-release.jks`
- Alias. `orbit`
- Password. `~/.orbit-signing/password.txt`, owner read only.
- Android reads it locally from `app/android/key.properties` (gitignored). In CI the workflow reconstructs both from repository secrets: `ORBIT_KEYSTORE_BASE64` (base64 of the keystore), `ORBIT_STORE_PASSWORD`, and `ORBIT_KEY_PASSWORD`.

Back up both files somewhere safe and offline. If the key is lost, future builds cannot update installed copies. Users would have to uninstall and reinstall, losing local data.

Never commit the keystore, the passwords, or `key.properties`.

## Bundled Telegram API credentials

Release builds compile Orbit's own Telegram API credentials into the app so
users sign in with their phone number and code instead of creating their own
API app at `my.telegram.org`. The release workflow reads them from two
repository secrets:

- `ORBIT_TELEGRAM_API_ID`
- `ORBIT_TELEGRAM_API_HASH`

Add or rotate them with `gh secret set ORBIT_TELEGRAM_API_ID` and
`gh secret set ORBIT_TELEGRAM_API_HASH`. The workflow writes a temporary
defines JSON under `$RUNNER_TEMP`, builds with `--dart-define-from-file`, and
deletes it after the build. If either secret is missing, the release job fails
before building.

For a local signed build, create `~/.orbit-signing/telegram_api.json` with
owner-only permissions (`chmod 600`) and pass it explicitly:

```
cd app
flutter build apk --release --target-platform android-arm64,android-x64 \
  --dart-define-from-file="$HOME/.orbit-signing/telegram_api.json"
```

Never commit that file. `.gitignore` ignores `telegram_api*.json`.

`api_hash` is an app identifier that ships inside every Telegram client and
can be extracted from any APK. GitHub secrets keep it out of git and CI logs,
not out of the installed app. If the credential is abused, register a new
Telegram API app, update both secrets, and publish a new signed build.
Builds without the defines keep the manual API ID and hash onboarding step.

## Pre-live checklist (maintainer device)

Run this before tagging. The release workflow rebuilds everything, but only a human on a real phone catches UX breakage.

1. `flutter analyze` and `flutter test --concurrency=1` clean in `app/`; `dart test` clean in `tool/orbit_cli/`.
2. Build the signed release APK locally exactly as the workflow does: `flutter build apk --release --target-platform android-arm64,android-x64 --dart-define-from-file="$HOME/.orbit-signing/telegram_api.json"`.
3. Install it **over** the current app on your phone (same signing key keeps the vault). Create a vault if needed, import a file of each main type, open it, rename it, delete it to Trash, restore it, then force-stop and reopen the app.
4. Confirm the signer: `$ANDROID_HOME/build-tools/35.0.0/apksigner verify --print-certs Orbit.apk` must say `CN=Orbit` with certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`.
5. Confirm the APK contains only `arm64-v8a` and `x86_64` libraries, with `libtdjson.so` under `arm64-v8a` only.
6. Confirm Android backup stays off: `adb shell bmgr backupnow com.sachind6.orbit` should return `Backup is not allowed`.
7. Run the e2e suite against the release build when practical: `cd app/e2e && npx e2e run --target orbit-android --reporter list` (needs `sample.mp4` in the emulator Download folder).

## Publishing

Push the tag and let automation publish:

```
git tag v<version>
git push origin v<version>
```

Or trigger the **release** workflow manually from the Actions tab with an existing tag. Manual fallback, only if automation is down:

```
cd app
flutter build apk --release --target-platform android-arm64,android-x64 --dart-define-from-file="$HOME/.orbit-signing/telegram_api.json"
cp build/app/outputs/flutter-apk/app-release.apk ../Orbit.apk
sha256sum ../Orbit.apk
gh release create v<version> ../Orbit.apk --title "Orbit <version>" --notes-file ../docs/RELEASE_NOTES_<version>.md --latest
```

Release builds require the keystore configured in `app/android/key.properties` and fail in Gradle when it is missing or incomplete. There is no debug-key fallback. Debug builds still work without it.

## Continuous checks

- Every PR and push to `main`: `flutter analyze`, full test suite, debug APK build, CLI analyze and tests.
- Nightly: full CI again, so slow bit-rot surfaces between releases.
- Weekly: CodeQL security scan and secret scan; Dependabot proposes dependency updates.
- Tags: signed release build, artifact verification, GitHub release publish.

The in-app updater refuses a release with no SHA-256 (asset digest or the notes line). Keep that line in every release note.
