# Orbit

Your private encrypted drive. Android first, Flutter. No server we operate.

## Download for Android

Easiest. Open **[sachind6.github.io/orbit](https://sachind6.github.io/orbit/)** on your phone and tap the big download button.

Direct APK. **[Download Orbit.apk](https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk)**

<img src="docs/download-qr.png" width="200" alt="QR code to download Orbit">

Android 8 or newer, 64-bit phone. No account needed.

1. Open the link on your phone.
2. Tap download, then open the file.
3. If Android asks, allow installs from this source.
4. Install and open Orbit.

If Play Protect warns about an unknown app, choose More details, then Install anyway. This is a self-signed demo, not a Play Store release.

Full steps and troubleshooting. [docs/INSTALL.md](docs/INSTALL.md)

The current demo stores encrypted files only on the phone. Telegram sync is not enabled yet. Uninstalling deletes the vault. Keep your originals elsewhere.

Status. Phase 1 demonstrable on Android with a local ciphertext backend. The live Telegram gateway is blocked on an `api_id` and `api_hash`. See STATUS.md and ROADMAP.md for exact evidence and gaps.

## What works now

- 24 word recovery phrase with BIP39 checksum validation and three word confirmation.
- Master key in the platform keystore wrapper, zeroizing in-memory session keys.
- Per block XChaCha20-Poly1305, native libsodium on Android and desktop. 15 to 26 times faster than the pure Dart backend on the same corpus.
- HKDF derived metadata, snapshot, file wrapping, dedup, and vault id keys.
- Encrypted append-only metadata log and snapshots. Fresh install restore proven against the fake gateway.
- Import, image and text viewer, Trash with restore and purge, Undo on delete, export of the decrypted tree.
- Search as you type over FTS5. Rewind timeline that replays the op log and restores deleted items or old names.
- Loopback HTTP range server that decrypts only overlapping blocks, tested with real HTTP requests.
- Health scan that samples one block per part and reports missing or unreadable parts honestly.
- TDLib 1.8.72 built from pinned source and proven through Dart FFI on Android. Authorization state machine and encrypted part header envelope are tested without live credentials.
- 189 tests, analyzer clean, CI with a native crypto performance floor and a debug APK build.

## Run it

```
cd app
flutter pub get
flutter test --concurrency=1
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Host tests expect libsodium. On Debian or Ubuntu, `sudo apt-get install libsodium23`. Android libraries for arm64-v8a and x86_64 are committed under `app/android/app/src/main/jniLibs`.

## Security in one paragraph

Names, folders, and contents are encrypted on device before storage. Telegram sees random blobs, part counts, sizes, and timing. The local SQLite cache holds names in plaintext today; it is a cache on the unlocked device, not the durable copy. The recovery phrase is the master key. Anyone with the phrase and your Telegram login can rebuild the vault. Read THREAT_MODEL.md and the ADRs before trusting it with real data.

## Layout

- `app/lib/core_crypto` block AEAD, key derivation, hashing.
- `app/lib/core_transfer` chunking, parts, resume.
- `app/lib/core_sync` op log reducer.
- `app/lib/core_index` in-memory prefix index, superseded by Drift FTS.
- `app/lib/db` Drift schema, FTS5, migrations.
- `app/lib/telegram_gateway` gateway interface, fake, local demo, part envelope, TDLib auth.
- `app/lib/vault` recovery phrase, secret store, metadata sync, health, vault service.
- `app/lib/streaming_server` loopback range server.
- `app/lib/library`, `app/lib/viewer` UI.
- `docs` ADRs, data format, constraints, benchmarks, demo.

## Documentation

- STATUS.md current state and blockers.
- ROADMAP.md phase status and next units.
- docs/DATA_FORMAT.md wire and storage format.
- docs/TELEGRAM_CONSTRAINTS.md verified limits and terms risks with sources.
- docs/BENCHMARKS.md measured numbers and harness.
- docs/PHASE1_DEMO.md what was proven on device.
- THREAT_MODEL.md adversaries and controls.
