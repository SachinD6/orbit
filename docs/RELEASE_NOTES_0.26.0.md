# Orbit 0.26.0

Orbit 0.26.0 rebuilds the design system around Google Photos. Neutral surfaces replace the navy palette, the Library home drops its title and search rows for a Photos-style top stack, category cards fit the screen as pinned medallions, and the bottom navigation becomes a segmented pill capsule with a detached search button.

## What changed

### Design system

- Dark palette moves from deep navy to Google neutral tones: background `#131314`, surface `#1E1F20`, raised `#282A2D`, bright blue accent `#A8C7FA` with deep blue content.
- Light palette moves to white and `#F0F4F9` with accent `#0B57D0`.
- Radii move to the Material 3 large range. Cards 24, dialogs and sheets 28, tiles 16, navigation capsule 32.
- Audio artwork gradients move from navy to neutral slate. Every text and semantic color pair still clears WCAG AA in both themes.

### Library home

- The big Library title and the search bar row are gone. The top bar now opens with the encrypted status pill on the left and circular search, transfers, and overflow buttons on the right.
- Categories sit in a section header with a blue View all action. Cards fit the width in three columns (five on wide layouts) with large medallions, outline icons, and bottom-left labels. Nothing bleeds off the screen.
- Folder mode keeps its title and regained a search entry in the top bar.

### Navigation

- The bottom bar is rebuilt custom to match Photos. The capsule sits at full pill radius. The selected destination renders as a wide horizontal pill with icon plus label. Unselected destinations show the icon only.
- A detached circular search button sits at the right edge of the capsule and opens vault-wide search.
- The wide layout rail keeps selected-only labels.

## Verification

- Release APK: 55,824,086 bytes (55.8 MB), versionCode 30, versionName 0.26.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64, minSdk 26, compressed jniLibs.
- SHA-256 of `Orbit.apk`: 7b597d73c509b87166217819fe921019e9308cc8f0bbbf3610fb0d4da8068601
- App suite: 797 tests pass, 2 skipped by design. CLI: 6 tests pass. `flutter analyze` and `dart analyze` clean. Format gate clean.
- Signed release APK smoke-checked on the Android 14 emulator. Light and dark Library screenshot-verified, including the fitted category grid, the pill top bar, and the segmented navigation with moving active pill.

## Notes

- Existing vaults, files, playback positions, and settings stay intact. No database schema change and no new dependencies.
- Same Orbit release signing key as 0.25.0, so 0.25.0 updates in-app. Users on 0.20.0 or 0.21.0 still need one manual install because of their own FileProvider bug.
- Android 8.0 or newer required, as in 0.25.0.
