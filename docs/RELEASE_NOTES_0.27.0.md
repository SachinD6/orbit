# Orbit 0.27.0

Orbit 0.27.0 finishes the Google Photos redesign. The Library home becomes Recent cards, Categories wide rows, and Collections. Inner pages become the Photos timeline with label tabs, a square edge-to-edge grid, weekday date headers, and a right-edge month scrubber. The bottom navigation matches the Photos capsule with a detached search button.

## What changed

### Home

- The title, search bar, and summary pill rows are gone. The top bar is just transfers and overflow actions.
- Recent leads with horizontal photo cards and a View all action that opens the Recent tab.
- Categories are two-column wide rows with outline icons, labels, size subtitles, and trailing counts. Apps is a lens over APK files in Other for now.
- Collections holds Favourites and a Safe folder placeholder card that toasts coming soon.
- Sections always render, even in an empty vault. Empty home distributes the sections to fill the screen instead of showing a void. Folder mode keeps its empty state.
- Health moved into the library overflow menu.

### Inner pages

- Label tabs for All, Images, Videos, Audio, Documents, and Other sit under the app bar with an accent underline on the active tab.
- Category and Recent grids are full-bleed square tiles with 2dp gaps and no corner radius. Size badges sit at the top-right. Selection swaps the badge for check circles.
- Section headers show the real date (weekday, day, month) with a check-circle button that selects the whole section.
- A month pill floats at the right edge while scrolling. Dragging it scrubs the timeline proportionally.
- Recent groups by calendar day and gained the same grid mode.

### Navigation

- The capsule sits at full pill radius with the search circle overlapping its right edge, no gap.
- Tab icons are photo library, history, and settings glyphs. The selected segment is a horizontal pill with icon plus label.

## Verification

- Release APK: 55,849,910 bytes (55.8 MB), versionCode 31, versionName 0.27.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64, minSdk 26, compressed jniLibs.
- SHA-256 of `Orbit.apk`: be141c3efd8ceb4c6ece9e7ffbeb3773ad9463af91d73cb010c8af1cae02df18
- App suite: 800 tests pass, 2 skipped by design. `flutter analyze` clean. Format gate clean.
- Signed release APK smoke-checked on the Android 14 emulator. Empty home fills the screen with sections. Inner timeline grid, tabs, and date headers verified in light and dark.

## Notes

- Existing vaults, files, playback positions, and settings stay intact. No database schema change and no new dependencies.
- Same Orbit release signing key as 0.26.0, so 0.26.0 updates in-app. Users on 0.20.0 or 0.21.0 still need one manual install because of their own FileProvider bug.
- Safe folder is a placeholder card for now. Nothing is locked behind it yet.
- Android 8.0 or newer required, as in 0.26.0.
