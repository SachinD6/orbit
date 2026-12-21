# Orbit 0.28.1

Orbit 0.28.1 makes first-time onboarding easier to start. Welcome no longer presents three equal actions under feature rows and a note card. Create vault is the one clear primary action, Restore vault stays secondary, and Telegram sign-in is a quiet optional text button. A new user can now tell at a glance that Telegram is not required to begin.

## What changed

- Welcome drops its three feature rows and its note card. The first screen is the brand, the claim pill, and the actions.
- Sign in with Telegram is a tertiary text button with the line "Optional. Only for Telegram backup." under it. Its key and behavior are unchanged.
- After Telegram sign-in, the connected restore step says plainly that Telegram is connected, and creating a new backed-up vault is a full button instead of a quiet text link under a card. New users who sign in first no longer land on a phrase screen with no obvious way forward.
- Local create stays one tap. The sign-in wizard, phrase restore, and the recovery phrase in Settings are unchanged.

## Verification

- Release APK: 55,696,999 bytes (55.7 MB), versionCode 33, versionName 0.28.1, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of `Orbit.apk`: cd2882bf2920d10e88f78a95cbc1380dd353207845e3fe0bcb0a3393c08bba90
- App suite: 819 tests pass, 2 skipped by design. `flutter analyze` clean. Format gate clean.
- Welcome hierarchy, connected restore landing, and one-tap create are covered by widget tests. No device or emulator smoke run was done for this build.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change and no new dependencies.
- Same Orbit release signing key as 0.28.0, so 0.28.0 updates in place.
- Android 8.0 or newer required, as in 0.28.0.
