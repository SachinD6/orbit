# Orbit 0.29.0

Orbit 0.29.0 refreshes the home screen and gallery, fixes video playback after a
Telegram phrase restore, and hands the repository to coding agents with a clear
guide set.

## What changed

### Home

- The root app bar now holds a search pill with the library menu on the left
  and a search action on the right, plus a 48 dp circular Transfers button.
- Recent shows large rounded photo cards with the encrypted thumbnail and a
  video play badge. Names stay in the semantic label.
- Categories has six cards in a two-column grid on phones: Images, Videos,
  Audio, Documents, Apps, and Other. Each card shows its icon tint, label, total
  size, and count when non-zero.
- Collections uses the same card style for Favorites and Safe folder. Both the
  card surfaces and spacing follow the updated design system tokens.
- The home sections still render with zero files, and root file rows stay below
  them.

### Gallery

- Category and Recent grids now use `OrbitMasonrySliver`, which keeps each tile
  at its natural aspect ratio from 0.5 to 2.0 and places the next tile in the
  shortest column.
- Tiles no longer leave blank bands under shorter files. Columns keep the 2 dp
  gap, lazy child construction, selection check overlays, and the month
  scrubber.
- List mode and the grid/list toggle are unchanged.

### Video after Telegram phrase restore

- `TdlibGateway` now reads the `fileDownloadedPrefixSize.size` field that TDLib
  returns. It previously read `downloaded_prefix_size`, which is always zero,
  so range reads timed out after the first offset.
- Range reads now track `download_offset` and never trust a cached prefix from
  a different offset. Fully downloaded files are treated as ready at any
  offset.
- `getRemoteFile` sends `file_type: null` as required by the TDLib API.
- Added scripted TDLib tests for the real response shape, offset changes, and
  completed files, plus an encrypted multi-part video stream test after a
  snapshot restore.

### Agent docs, site, and release

- Added `docs/AGENT_GUIDE.md` with architecture, data flows, task recipes,
  debugging steps, test map, and a file map.
- Expanded `AGENTS.md` and `CONTRIBUTING.md` with commands, task routing,
  invariants, and common traps. Replaced `app/README.md` with an Orbit-specific
  guide.
- Updated `docs/DESIGN_SYSTEM.md` for the search pill, home cards, and masonry
  grid.
- Refreshed README screenshots, site screenshots, and the static download site
  design and copy.

## Verification

- Release APK: 55,702,307 bytes (55.7 MB), versionCode 34, versionName 0.29.0,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of `Orbit.apk`:
  `b2109031c8a9543d81c51966494c7acad3fe3d89a580ab0e255100dffd748237`
- App suite: 827 tests pass, 2 skipped by design. `flutter analyze`
  clean. Format gate clean.
- Recovery CLI: 6 tests pass, `dart analyze` clean, and format gate clean.
- Debug APK built. The release APK passed signer, ABI, and backup checks.
- Emulator smoke on Android 14 x86_64: debug build captured fresh home,
  Images masonry, Recent, viewer, PDF, document, transfers, health, and
  settings screenshots in light and dark. The release APK was installed, opened
  to Welcome, created a vault, imported `sample.mp4` and a 13.3 MB video, and
  played the large video to completion through the loopback stream in Orbit.
  Backup check returned `Backup is not allowed`.
- Not verified on a live Telegram account in this build: restored remote video
  playback, large transfers, process-kill resume, FloodWait, and second-device
  restore.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change
  and no new dependencies.
- Same Orbit release signing key as 0.28.1, so 0.28.1 updates in place.
- Android 8.0 or newer required, as in 0.28.1.
