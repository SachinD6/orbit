# Orbit 0.30.0

Orbit 0.30.0 is a visual and interaction refresh: a calmer photo viewer, faster
gallery browsing, a compact video player, a new icon family, and clearer
update notes.

## What changed

### Viewer

- Photos open with floating top controls, a page position chip, and a bottom
  action pill for Favorite, Rotate, Details, Share, and Delete.
- A thumbnail filmstrip above the action pill shows nearby photos and jumps to
  any image on tap.
- Secondary actions open in a compact dark menu with dotted separators.
- Drag a photo down to close the viewer. A short drag springs back, and zoomed
  photos stay put.
- Details now show a preview, date, name, folder, format, size, dimensions,
  created and modified times, encryption status, and a Rename button.
- Viewer settings live in a bottom sheet: show the thumbnail strip, autoplay
  videos, and loop videos.

### Gallery and file lists

- Date headers stay pinned while scrolling through Images, Recent, and
  category pages.
- List mode groups each day into an inset card with rounded thumbnails, file
  name, size, time, and a clear selection state.
- Selecting files shows one floating action pill with icons and labels for
  Move, Copy, Rename, Share, Favorite, Hide, Compress, and Delete.
- Home category cards and file tiles use the new rounded line icons.

### Video player

- The player now uses one thin seek row with elapsed and total time plus one
  compact bottom pill: play and pause, mute, speed, tracks, and More.
- Fit mode, screen orientation, background playback, Picture in picture, Lock
  controls, and Fullscreen open from More in a dark bottom sheet.
- Landscape mode keeps the same controls in one compact row.
- Brightness and volume gestures, double tap seek, playback speed, subtitles,
  background audio, and resume points work as before.

### Icons and branding

- A new rounded line icon family replaces the old icons across the viewer,
  video player, home categories, file rows, search, settings, PDF and OCR
  screens, onboarding, security, and transfers.
- The launcher icon, Welcome logo, README mark, and site icon use a new orbit
  ring and lock on a deep ink tile.

### Simpler updates

- The in-app update sheet now shows only user-facing release highlights.
- Build sizes, checksums, test counts, emulator notes, and internal
  identifiers are filtered out, with a short fallback line when a release has
  no user-facing notes.

## Verification

- Release APK: 56,009,591 bytes (56.0 MB), versionCode 38, versionName 0.30.0,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of `Orbit.apk`: 2649a99df77d7b52b26ca97cf86be09235f21803d5e59a737b2503a79f2a1385
- Built-in credential check: both `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` are present in `lib/arm64-v8a/libapp.so`.
- Full app suite: 862 tests passed, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran and passed). `flutter analyze` clean; `dart format` gate clean.
  Recovery CLI: 6 tests passed, `dart analyze` clean.
- Android 14 x86_64 emulator smoke on the debug build covered fresh install,
  vault creation, importing 23 images, videos, PDF, DOCX, and TXT, light and
  dark home, pinned date headers, masonry and grouped list modes, floating
  selection, image viewer, drag-down dismiss, Details, Viewer settings, video
  playback, compact player pill, More sheet, and the Pixel launcher icon.
- The signed release APK was installed fresh on the same emulator and
  reported versionName `0.30.0`, versionCode 38. Welcome showed only
  **Sign in with Telegram** and **Restore vault**; `bmgr backupnow` returned
  `Backup is not allowed`. Not verified live: completing phone/code sign-in,
  arm64 release sign-in on a physical phone, live Telegram transfers,
  process-kill resume, FloodWait, second-device restore, and restored remote
  video playback.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change
  and no new dependencies.
- Same Orbit release signing key as 0.29.3, so updates install in place.
- Android 8.0 or newer and a 64-bit phone are required, as in 0.29.3.
