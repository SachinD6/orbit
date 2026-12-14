# Phase 1 demo

What works today, proven on an Android emulator with a debug APK.

1. Install the debug APK on an Android device or emulator.
2. Launch Orbit. Onboarding shows a fresh 24 word recovery phrase with a copy control.
3. Continue, enter the three requested words, create the vault. The master key is stored in the platform keystore wrapper.
4. The Library opens on an empty folder.
5. Close and relaunch. Onboarding is skipped because the key is stored.
6. Choose "I already have a recovery phrase", paste 24 words, restore. The key is validated by BIP39 checksum and the library opens. With the local demo backend, this does not recover bytes after an uninstall; that needs the live channel.
7. Import a file through the Android document picker. A 360 KiB text file imported and appeared in the library.
8. Open the file. The viewer decrypted and showed the text.
9. Delete the file. It moved to Trash and disappeared from Library.
10. Restore it from Trash. It returned.
11. Force stop and relaunch. The file was still there.

The local backend stores only ciphertext parts and encrypted metadata. The viewer decrypts on read.

What is proven by tests and not by the live UI yet.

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

- Live Telegram is not wired. File bytes and metadata use the local demo backend. A reinstall loses that local ciphertext, so phrase restore only proves the live path once TDLib is connected.
- Import is capped at 32 MiB because the upload path holds the whole file in memory.
- Local SQLite stores names in plaintext. Telegram messages are encrypted.
- Native libsodium is wired for block crypto but no on-device import has been re-run to measure it. The desktop gain is 15 to 26 times.
- The local streaming server is implemented and tested but not started by the app. Video, audio, and PDF previews are not wired.
- The recovery phrase is held in memory during onboarding and cannot be scrubbed from a Dart String.
- Export uses the directory picker and is tested in code, not exercised on a device yet.
- New vault creation over existing app data with a different phrase is not isolated per vault yet.
