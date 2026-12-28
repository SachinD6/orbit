# Orbit 0.33.2

Orbit 0.33.2 recovers existing vaults that showed "No backup was found" after
updating to 0.33.1, and includes all of the upload, playback, and import fixes
prepared for 0.33.1.

## What changed

- **Vaults reopen in place:** Existing vaults now open from the encrypted local
  library without waiting on a remote channel check, so updating no longer
  lands on "No backup was found for this phrase in your Telegram channels" when
  that check fails or is rate-limited. Queued and in-progress transfers stay in
  your library.
- **Fixed Telegram uploads failing at 100%:** Uploads, small-file bundles,
  metadata sync, and fresh playback or thumbnails no longer hit "File is not
  inside the cache" after sending encrypted parts. Orbit checks that a file is
  actually in its local cache before reading it directly, falls back cleanly to
  downloading when needed, cancels timed-out uploads with real message
  deletion, ignores unsent failed messages in channel history, and retries
  transient rate limits cleanly.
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
  on tag `v0.33.2`.
- SHA-256 of `Orbit.apk`: stamped automatically by the release workflow.
- Local signed verification build: `0.33.2+47` (`CN=Orbit`, `16c7f9a8...bece23`,
  `arm64-v8a` and `x86_64`, `libtdjson.so` arm64 only, `58,853,094` bytes,
  SHA-256 `83dc5ecc60fc8978c750d6f1aebe31453a290502275800629b2da0cf16976b04`).
- Local verification: `dart format` clean (changed files, 0 changed),
  `flutter analyze` clean, full `flutter test --concurrency=1` green (1,131
  passed, 23 opt-in skipped, 0 failed, 0 SQLCipher skips), and `tool/orbit_cli`
  `dart format`, `dart analyze`, and `dart test` green (10/10 passed).
- Not verified live on a physical ARM64 Android device or live Telegram account:
  in-place update from 0.33.1 over an affected vault, real TDLib non-cache
  `Full` file transition, `deleteMessages` on timed-out/failed uploads, multi-GB
  upload/resume, live `FLOOD_WAIT` persistence, restored remote video playback,
  extensionless SAF/share imports, and Activity recreation during active
  staging, open PDFs, or incoming shares.
