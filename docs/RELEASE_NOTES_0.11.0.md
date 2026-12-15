# Orbit 0.11.0

Telegram sign-in is in the app.

## New

- The welcome screen gains "Sign in with Telegram". Enter your own `api_id` and `api_hash` from my.telegram.org, then your phone number, code, and password when asked. Credentials are saved only after Telegram accepts the sign-in.
- A vault created this way opens with the production TDLib gateway. Orbit provisions your encrypted vault channel automatically.
- The TDLib database now has its own encrypted key, generated once per install and stored in the platform keystore.
- Release builds package `libtdjson.so` for arm64 phones. Debug builds package the x86_64 library for emulators.

## Honest limits

- Live sign-in has not been proven against a real account yet. The flow is tested with a scripted fake. Your first real sign-in is the test.
- QR sign-in and new account registration are not in this build.
- Restoring a Telegram-backed vault from a phrase on a new device is not wired yet. The local vault path restores as before.
- Telegram sync still defaults to the local demo store unless you sign in with Telegram in onboarding.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Files stay on this phone unless you sign in with Telegram.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 36 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `f448214f419e48c97d494447f34c3296f5f790e2140d536e`
