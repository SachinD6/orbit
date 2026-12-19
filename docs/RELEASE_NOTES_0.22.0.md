# Orbit 0.22.0

Orbit's video, audio, and image viewers now follow native Android media app patterns. Playback controls no longer stack into a button card, music gets a full immersive now-playing screen, and photos use a clean black gallery canvas with actions in a bottom bar.

## What changed

### Video player

- Full-screen black stage with a single gradient chrome layer instead of a rounded control card.
- Buffered seek bar with elapsed and total time under the thumbnail, driven by Media3 buffered position.
- One transport row: mute, -10 seconds, large white play/pause/replay button, +10 seconds, fullscreen.
- One compact utility dock: speed, audio/subtitle tracks, fit mode, background playback, Picture-in-Picture, and lock controls.
- Parent viewer chrome (back, title, delete, more) now fades with the player controls and returns on tap, so playing video is edge-to-edge.
- Cleaner buffering overlay, loading, error, replay, scrub preview, and toast placement that does not cover controls.
- All existing Media3 formats keep the same player: MP4/M4V/F4V, MOV/QT, WebM, MKV/MK3D, 3GP/3G2, TS/M2TS/MTS, FLV, AVI/DivX, WMV/ASF, MPG/MPEG/M2V/VOB, and OGV.

### Music and audio player

- Full-bleed dark now-playing layout with a large gradient album tile, large track title, and format label (MP3, WAV, FLAC, M4A, OGG, OPUS, AAC, AMR, and other supported audio formats).
- Thin white seek bar with buffered track, elapsed/duration row, large white play/pause/replay button, and -10/+10 second skip buttons.
- Compact utility row for speed, audio/subtitle tracks, and background playback.
- Works at 200 percent text scaling without overflow.
- Top bar shows "Audio" while the body shows the full file name.

### Image viewer

- Black gallery canvas with a minimal top bar: back, file name, size or page count, and more.
- Bottom action bar for Share, Rotate, OCR (when enabled), Details, and Delete. OCR and Rotate moved out of the top bar.
- Zoom pill appears only while zoomed and shows the current percentage with a 48dp reset control.
- Cleaner page indicator for galleries, edge navigation that respects zoom, dark loading and error states.
- Same image engine and formats as before: PNG, JPG/JPEG, GIF, WebP, BMP, HEIC, and HEIF, plus SVG and document previews.

### Shared

- Error, loading, and empty states for media now render on a dark stage with readable white text.
- Background and playback snackbars float above the controls instead of landing on top of them.
- Album artwork and controls scale cleanly from small phones to tablets.
- Manifest and release signing configuration unchanged.

## Verification

- Release APK: 55,344,797 bytes (55.3 MB), versionCode 26, versionName 0.22.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64. `libtdjson.so` stays arm64 only; PDFium and pdfrx are packaged for both ABIs.
- SHA-256 of `Orbit.apk`: 3958a72cd640813cc28076aee6752337ec2cd2eeefa21a8f7e1efa726b59eb22.
- App suite: 742 tests pass, 2 skipped by design; CLI 6 tests pass; `flutter analyze` clean. New widget test covers the video chrome visibility callback.
- Live in-app update on Android 14 x86_64 emulator. Public 0.21.2 showed "Orbit 0.22.0 is available", downloaded 55,344,797 bytes, opened Android's Install unknown apps screen, auto-resumed to the package installer after Allow, installed versionCode 26 versionName 0.22.0, and reopened the vault with sample.mp4 intact. The release build opened sample.mp4 through Media3 1.8.1 and rendered the new controls and dock.
- Debug emulator smoke opened sample.mp4, sample.mkv, sample.webm, a generated 30 second tone.wav, and ocr-test.png. Video controls and the viewer top bar auto-hid after 3 seconds and returned on tap; replay restarted at 0:00; audio showed the dark now-playing layout at 0:02 / 0:30; the image viewer showed the black canvas with top and bottom bars. Screenshots are in docs/img/video.png, docs/img/audio.png, and docs/img/viewer.png.

## Notes

- 0.20.0 and 0.21.0 cannot self-update because of their own FileProvider bug; install 0.22.0 manually once from the APK link. 0.21.1 and 0.21.2 update to 0.22.0 in-app.
- Existing vaults, files, playback positions, and settings stay intact. The UI redesign changes layout only and adds no new dependencies.
