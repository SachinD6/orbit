# Orbit app

Flutter Android client for Orbit. Read the repository
[`CONTRIBUTING.md`](../CONTRIBUTING.md) and
[`docs/AGENT_GUIDE.md`](../docs/AGENT_GUIDE.md) before changing code.

## Local checks

Run from this directory:

```bash
flutter pub get
find lib test -name '*.dart' -not -path 'lib/l10n/gen/*' -print0 \
  | xargs -0 dart format --output=none --set-exit-if-changed
flutter analyze
flutter test --concurrency=1
flutter build apk --debug
```

Localization updates:

```bash
flutter gen-l10n
```

Android e2e tests live in `e2e/` and need a booted emulator with `sample.mp4`
in `Download/`. See `e2e/README.md`.

## Structure

- `lib/main.dart` and `lib/app_shell.dart`: providers, bootstrap, tabs.
- `lib/vault/` and `lib/db/`: SQLCipher index, metadata sync, restore, vault
  service, thumbnails, parity.
- `lib/core_crypto/`, `lib/core_transfer/`, `lib/streaming_server/`: block
  crypto, part upload and reassembly, loopback range streaming.
- `lib/telegram_gateway/` and `lib/transfers/`: local and TDLib gateways,
  persistent transfer queue, foreground service.
- `lib/library/`, `lib/viewer/`, `lib/onboarding/`, `lib/settings/`: screens.
- `lib/ui/`: tokens, theme, shared widgets, masonry grid, feedback widgets.
- `lib/l10n/`: English, Spanish, and Hindi ARB sources plus generated code.
- `android/app/src/main/kotlin/com/sachind6/orbit/`: native bridges.

Release signing requires `android/key.properties` and the release keystore.
Debug builds work without it. Never commit keys or `key.properties`.
