# Contributing

Thanks for helping Orbit. This is a privacy tool, so correctness and honesty matter more than speed.

## Before you start

- Open an issue for anything larger than a small fix. Design decisions get an ADR in `docs/adr/`.
- Do not commit secrets, API credentials, keystores, or `app/android/key.properties`.
- Never add analytics, telemetry, or a backend without an explicit design discussion.

## Setup

```
cd app
flutter pub get
flutter test --concurrency=1
flutter analyze
```

Host tests need libsodium. On Debian or Ubuntu, `sudo apt-get install libsodium23`. Android libraries for arm64-v8a and x86_64 are in `app/android/app/src/main/jniLibs`.

Build a debug APK with `flutter build apk --debug`.

## Rules

- Keep the dependency direction inward. UI does not import gateways or crypto directly when a use case exists.
- The database is the source of truth for the UI. Network work is background reconciliation.
- Every failure says what happened, what the app is doing, and one next action.
- Tests assert user-visible behavior, not private helpers.
- Run the analyzer and the full suite before opening a pull request.
- Do not hardcode Telegram limits. Read them from TDLib options or the current official docs.
- New crypto formats need a test vector and a version bump.

## Pull requests

Include the problem, the approach, and what you verified. Note anything you could not test on a real device. Screenshots help for UI work.

By contributing you agree that your work is licensed under the MIT license.
