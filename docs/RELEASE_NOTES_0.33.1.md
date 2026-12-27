# Orbit 0.33.1

Orbit 0.33.1 fixes Telegram upload failures reported as "File is not inside the
cache", fixes media playback and rename errors on newly imported files, and
hardens background transfers, vault reopening, and Android file imports.

## What changed

- **Fixed Telegram uploads failing at 100%:** Uploads, small-file bundles,
  metadata sync, and fresh playback or thumbnails no longer hit the
  `File is not inside the cache` error after sending encrypted parts. Orbit now
  verifies that a file is actually inside the local cache before reading
  directly, falls back cleanly to downloading when needed, cancels timed-out
  uploads with real message deletion, ignores unsent failed messages in channel
  history, and retries transient rate limits cleanly.
- **Fixed media playback and rename errors:** Missing items now report a clear
  "item no longer exists" error instead of claiming the file type cannot be
  played. Playing a newly imported file stays smooth even if its background
  upload finishes while you are watching, renaming a gallery photo keeps
  rotation and swipe-to-dismiss working, renaming a PDF to a text file switches
  to the document preview instead of crashing, and huge unrecognized files no
  longer try to load wholly into memory.
- **Safer transfers and vault reopening:** Rate-limit pauses and background
  waits no longer remove newly imported local files, each verification rate
  limit is counted once, reopening a new Telegram vault with pending uploads no
  longer reports "vault not found", Wi-Fi/charging backup waits no longer start
  duplicate uploads, cancelling one file in a bundle no longer fails the rest,
  and failed imports keep their retry input so **Retry** works.
- **More reliable Android picker and sharing:** Background picking and incoming
  shares keep working across Activity recreation, open PDFs stay intact when
  the screen recreates, extensionless picked or shared media infer their file
  extension from MIME type so they play and preview properly, and **Open with**
  passes the file's real MIME type (falling back to Android's extension lookup
  for generic types).

## Verification

- Release APK is built, signed (`CN=Orbit`), verified (arm64-v8a and x86_64,
  `libtdjson.so` arm64 only), and published by `.github/workflows/release.yml`
  on tag `v0.33.1`.
- SHA-256 of `Orbit.apk`: stamped automatically by the release workflow.
- Local signed verification build: `0.33.1+46` (`CN=Orbit`, `16c7f9a8...bece23`,
  `arm64-v8a` and `x86_64`, `libtdjson.so` arm64 only, `58,854,794` bytes,
  SHA-256 `cdc2e749c140a41c84ded73bf877e80076883904e1b04f71b4fcef1690469a0f`).
- Local verification: `dart format` clean (249+ app files, 2 CLI files, 0
  changed), `flutter analyze` clean, `dart analyze` clean, full
  `flutter test --concurrency=1` green (1,130 passed, 23 opt-in/screenshot
  skipped, 0 failed, 0 SQLCipher skips), and `tool/orbit_cli` `dart test` green
  (10/10 passed).
- Screenshots in `docs/img/` remain from Orbit 0.32.0 (video player from the
  unchanged Media3 emulator build).
- Not verified live on a physical ARM64 Android device or live Telegram account:
  real TDLib non-cache `Full` file transition and cache-eviction fallback,
  `deleteMessages` on timed-out or failed uploads, multi-GB upload and
  process-kill resume, live `FLOOD_WAIT` cooldown persistence across restarts,
  restored remote video playback, extensionless SAF and incoming-share imports,
  and Activity recreation during active staging, open PDFs, or incoming shares.

## Notes

- Existing vaults, files, and settings stay intact with no database schema or
  storage format change (stays on schema version 7).
- Same Orbit release signing key as 0.33.0, so updates install in place.
- Android 8.0 or newer and a 64-bit phone are required.
