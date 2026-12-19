# Orbit 0.23.0

Orbit 0.23.0 improves the video viewer gestures and landscape layout, moves favorites to their own page, and adds a deterministic Android end-to-end suite.

## What changed

### Video viewer

- Left-side vertical drag adjusts window brightness and right-side vertical drag adjusts volume. Both show an icon, percentage, and level bar. Brightness is app-window scoped, uses a native Android channel, and restores the system brightness when the viewer closes.
- Double tap on the left or right seeks back or forward 10 seconds and shows a side HUD. Hidden controls stay hidden during the seek, including through short buffering. Double tap in the center toggles play and pause reliably.
- Landscape controls are compact: one seek row with elapsed and total time, then one row with transport and utility controls at 92dp tall instead of covering about 40 percent of the video. The viewer top bar also compacts in landscape.
- Added a single orientation menu with Auto rotate, Portrait, and Landscape. Auto orientation is restored when the viewer closes.
- System back exits fullscreen first, unlocks controls second, then closes the viewer.
- Video playback keeps the screen awake while a video is playing.
- The video surface now listens only to video dimensions instead of rebuilding on every 200ms playback tick.
- Media controls, the library overflow menu, and favorite remove buttons now expose Android accessibility labels and stable semantics identifiers.

### Favorites and library

- Favorites moved to a dedicated page with folder and file opening, one-tap unfavorite, live updates, and an empty state. Open it from the sidebar tile or the library overflow menu.
- Removed the favorites row from the Library home and the inline favorites list from the wide sidebar.
- Library no longer watches the full `nodes` table. Recent folders watch only their small ID set, and favorites use a joined live query.
- Selection bar actions no longer duplicate their accessibility label on Android.
- New strings are localized in English, Spanish, and Hindi.

### End-to-end tests

- Added a deterministic Android e2e suite in `app/e2e` built with e2e 0.25.0 and @e2e-dev/mobile 0.12.9.
- Tests cover vault creation, video import, relaunch persistence, brightness and volume gestures, hidden-control double-tap seeking, orientation switching, compact landscape layout, fullscreen back handling, and the dedicated Favorites page.
- Run instructions are in `app/e2e/README.md`.

## Verification

- Release APK: 55,391,647 bytes (55.4 MB), versionCode 27, versionName 0.23.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64. `libtdjson.so` stays arm64 only; PDFium, pdfrx, and Media3 libraries are packaged for both ABIs.
- SHA-256 of `Orbit.apk`: 64b6116446817bb4df43cafe5d47dae799b702f45bc8a9d0f8bf1e96ca6ab525.
- App suite: 749 tests pass, 2 skipped by design. CLI: 6 tests pass. `flutter analyze` and `dart analyze` are clean.
- Release APK e2e on Android 14 x86_64 emulator: 3 of 3 tests passed in 107.4 seconds against the signed release build.
- Android backup check on the release APK with a vault and imported video: `bmgr backupnow com.sachind6.orbit` returned `Backup is not allowed`. Uninstalling and reinstalling opened Welcome with no vault restored.

## Notes

- Existing vaults, files, playback positions, and settings stay intact. No database schema change and no new dependencies.
- Same Orbit release signing key as 0.22.0, so 0.22.0 updates in-app. Users on 0.20.0 or 0.21.0 still need one manual install because of their own FileProvider bug.
- The e2e suite requires `sample.mp4` in the emulator Download folder and resets app data for each test.
