# Release process

## Signing key

The release key lives outside the repository.

- Keystore. `~/.orbit-signing/orbit-release.jks`
- Alias. `orbit`
- Password. `~/.orbit-signing/password.txt`, owner read only.
- Android reads it from `app/android/key.properties`, which is gitignored.

Back up both files somewhere safe and offline. If the key is lost, future builds cannot update installed copies. Users would have to uninstall and reinstall, losing local data.

Never commit the keystore, the password, or `key.properties`.

## Build a release

```
cd app
flutter build apk --release --target-platform android-arm64,android-x64
cp build/app/outputs/flutter-apk/app-release.apk ../Orbit-<version>.apk
sha256sum ../Orbit-<version>.apk
```

Release builds require `app/android/key.properties` and fail in Gradle when it is missing or incomplete. There is no debug-key fallback. Debug builds still work without it. Check the signer before uploading.

```
$ANDROID_HOME/build-tools/35.0.0/apksigner verify --print-certs Orbit-<version>.apk
```

## Publish

1. Bump `version:` in `app/pubspec.yaml`.
2. Update `docs/INSTALL.md` if behavior changed.
3. Commit and push to main.
4. Create a tag and release.

```
gh release create v<version> Orbit-<version>.apk \
  --title "Orbit <version>" \
  --notes-file docs/RELEASE_NOTES_<version>.md \
  --latest
```

The stable download link stays `https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk`. Upload the asset with the exact name `Orbit.apk` so the link keeps working. The in-app updater reads this latest release, picks the `Orbit.apk` asset, and expects its SHA-256 in the asset digest or in the release notes line ``SHA-256 of `Orbit.apk`. `<hash>` ``. Keep that line in every release note.

## Checks before upload

- Install on a real arm64 phone or emulator.
- Create a vault, import a file, open it, delete it, restore it, restart the app.
- Confirm the signer says `CN=Orbit`.
- Confirm `libtdjson.so` is packaged for arm64-v8a only, with the x86_64 copy kept to debug builds.
- Confirm the APK only contains arm64-v8a and x86_64.
- Confirm Android backup stays off. The manifest sets `allowBackup="false"` and excludes every data domain in `backup_rules.xml` and `data_extraction_rules.xml`. On an emulator, `adb shell bmgr backupnow com.sachind6.orbit` should not back up the app, and a reinstall must not restore a vault.
- Confirm README and `docs/INSTALL.md` mention the automatic GitHub update check and that Android backup is off.
- Confirm the release notes include the ``SHA-256 of `Orbit.apk`. `<hash>` `` line, or the APK asset has a SHA-256 digest. The in-app updater refuses a release with no SHA-256, and a release build fails without `app/android/key.properties`.
