# Phase 1 demo

What works today.

1. Install the debug APK on an Android device or emulator.
2. Launch Orbit. Onboarding shows a fresh 24 word recovery phrase with a copy control.
3. Continue, enter the three requested words, create the vault. The master key is stored in the platform keystore wrapper.
4. The Library opens on an empty folder.
5. Close and relaunch. Onboarding is skipped because the key is stored.
6. On another install, choose "I already have a recovery phrase", paste 24 words, restore. The key is validated by BIP39 checksum and the library opens.

What is proven by tests and not by the UI yet.

- A file round trips byte exact through the fake gateway with per block AEAD and per file key wrapping.
- Parts resume after a mid upload failure with the same upload id and no duplicates.
- A fresh database restores nodes, versions, and part refs from the encrypted metadata channel using only the recovery phrase, and reassembles the file byte exact.
- Raw metadata messages contain neither folder nor file names.
- A snapshot plus later ops keeps every node and applies renames correctly.
- Range streaming serves byte exact 206 responses and decrypts only overlapping blocks.
- TDLib 1.8.72 loads through Dart FFI on Android and reports its version.

## Demo commands

```
cd app
flutter test --concurrency=1
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n com.sachind6.orbit/.MainActivity
```

## Known limitations

- Live Telegram is not wired. All transfers and metadata run against in-memory fakes.
- File import, viewer, transfers UI, trash, and export are not in the app yet.
- Local SQLite stores names in plaintext. Telegram messages are encrypted.
- Pure Dart crypto measured about 16.8 MB/s. Native libsodium is built but not wired.
- The local streaming server is not started by the app yet.
- The recovery phrase is held in memory during onboarding and cannot be scrubbed from a Dart String.
