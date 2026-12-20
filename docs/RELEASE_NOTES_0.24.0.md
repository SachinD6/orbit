# Orbit 0.24.0

Orbit 0.24.0 is a UI/UX and format pass: compact Telegram-like themes, confirmations and busy states for actions, fixed toasts, universal encrypted thumbnails, fixed Office and document previews, and a faster video player.

## What changed

### UI and UX

- Refreshed light and dark palettes with a compact Telegram-like dark theme (`#0E1621` background, `#17212B` surface, `#1E2A38` raised, `#4C9AFF` accent), smaller radii, 16 px page padding, 48 dp buttons, 16 px dialogs, and 20 px sheets.
- Flat opaque cards and floating navigation. Removed backdrop blur from scrolling chrome so lists and tab switches stay light on low-end phones.
- Confirmations before destructive or irreversible actions: delete to trash, export decrypted, camera folder removal, cancel upload, plus the existing trash, tag, start-over, and plaintext confirmations.
- Busy and loading states across imports, folder creation, move and copy, selection actions, rename, export, settings saves, app lock, recovery reveal, health repair, favorites, hidden items, trash, tags, rewind, transfers, viewer actions, PDF, OCR, and updates. First loads use static skeletons.
- One fixed floating toast helper (`OrbitToast`) clears the current toast before showing the next and keeps clear of bottom navigation and media controls.
- Video player rebuilds are scoped to controls and seek state, controls and HUD animate cleanly, image decoding is bounded, and the PDF document reference is cached.
- New confirmation and destructive-action strings are localized in English, Spanish, and Hindi.

### Universal thumbnails

- Encrypted thumbnail generator covers images, video and audio through a native Android `MediaMetadataRetriever` bridge, PDF first pages through pdfrx, extracted document and ZIP content, and generated covers for other files.
- Generation is bounded, single-flight per node, negatively cached on failure, and invalidated on rename or version change. Raster sources over 16 MiB keep a generated cover.
- Every non-folder file row uses `FileTile`/`ThumbnailImage` and falls back to a neutral type tile only when no thumbnail exists.

### Documents and formats

- Preview dispatch sniffs magic bytes and handles PDF, images, DOC, DOCX, XLS, XLSX, PPT, PPTX, ODT, ODS, ODP, RTF, EPUB, SVG, and text.
- Legacy `.ppt` uses a PowerPoint record parser, legacy `.doc` uses a real OLE2/CFB reader, and PPTX/DOCX/XLSX/ODF/RTF/EPUB extraction is hardened with size, count, and character caps.
- Expanded format registry and improved extension detection. Legacy `.xls` remains best-effort CFB/binary text recovery.

## Verification

- Release APK: 55,979,953 bytes (56.0 MB), versionCode 28, versionName 0.24.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64. `libtdjson.so` stays arm64 only; PDFium, pdfrx, and Media3 libraries are packaged for both ABIs.
- SHA-256 of `Orbit.apk`: fe429b4502730f79c7dffec5ce8824b2da9cf0f4815661b4479b249e689493e6.
- App suite: 796 tests pass, 2 skipped by design. CLI: 6 tests pass. `flutter analyze` and `dart analyze` are clean.
- Release APK e2e on Android 14 x86_64 emulator: 3 of 3 tests passed in 114.5 seconds against the signed release build, covering vault creation, video import, relaunch persistence, video gestures and controls, orientation, fullscreen back handling, and Favorites.
- Android backup check on the release APK with a vault and imported video: `bmgr backupnow com.sachind6.orbit` returned `Backup is not allowed`. The release build installed, opened, and showed the imported `sample.mp4` with a real video thumbnail in Library.

## Notes

- Existing vaults, files, playback positions, and settings stay intact. No database schema change and no new dependencies.
- Same Orbit release signing key as 0.23.0, so 0.23.0 updates in-app. Users on 0.20.0 or 0.21.0 still need one manual install because of their own FileProvider bug.
- Video thumbnails ran on an emulator; PDF and HEIC thumbnail paths are fake-tested. Legacy XLS stays best-effort text recovery.
- The e2e suite requires `sample.mp4` in the emulator Download folder and resets app data for each test.
