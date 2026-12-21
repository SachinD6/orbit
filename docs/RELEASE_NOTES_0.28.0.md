# Orbit 0.28.0

Orbit 0.28.0 fixes backup restore and finishes the gallery pass. A recovery phrase restore now either opens the real Telegram vault or says plainly that no backup was found for that phrase. It never presents an empty vault as a successful restore. Photo grids show each image at its own aspect instead of cropping everything into squares. The video player drops its skip buttons, centers pause, and groups its remaining controls.

## What changed

### Backup restore

- Phrase submit keeps a stored Telegram backend and credentials instead of silently downgrading to a local vault. The local downgrade read an empty on-device folder and reported success with zero files.
- Channel discovery now unions chat search, server search, and the full chat list, and trial-decrypts the stored channel before trusting it. A missed discovery can no longer provision a new empty channel over the real one.
- Only creating a new vault may provision a channel. Restore and reopen never do.
- A phrase that finds no vault data shows a not-found screen with the real reason and Retry. Retry keeps the restore intent, which covers the case where Telegram has not synced the chat list yet after a fresh sign-in.
- Signed in with Telegram, then pick your phrase on the restore step. If you then tap Create vault, that generates a new phrase and a new empty vault by design.

### Photos and files

- Category and Recent grids keep their columns and 2dp gaps, but tiles now render at each thumbnail's natural aspect, clamped between 0.5 and 2.0. Nothing is cropped inside the clamp, and reading order inside date groups stays row by row.
- Aspect comes from the JPEG header of the thumbnail the tile already holds. No database change and no new dependency.
- Home category cards, collection cards, and the category empty state now use per-type icon tints. Images blue, videos violet, audio cyan, documents amber, other slate, tuned for both themes. Icons only, labels unchanged.

### Video player

- The Back 10 seconds and Forward 10 seconds buttons are gone. The seek bar, horizontal scrub, and double-tap side seeks stay.
- Play and pause is the single centered control.
- Vertical swipes now cover the full halves of the screen. Left half sets brightness, right half sets volume. Horizontal drags only scrub.
- Mute, fullscreen, speed, tracks, fit, background, PiP, orientation, and lock sit in one glass cluster instead of spreading across the overlay.

### Build

- Gradle 8.10.2, AGP 8.7.3, and Kotlin 2.0.21. The majors behind them need a newer Flutter SDK than the pinned 3.24.5.

## Verification

- Release APK: 55,695,859 bytes (55.7 MB), versionCode 32, versionName 0.28.0, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26.
- SHA-256 of `Orbit.apk`: eb724854c05227e40486a33545b000e4c0a3ded268eb6e75186ba27173b92227
- App suite: 819 tests pass, 2 skipped by design. `flutter analyze` clean. Format gate clean.
- Restore, grid, nav, and video gestures are covered by widget tests, including nav geometry and text scaling at S24 logical width. No device or emulator smoke run was done for this build, and live Telegram restore still needs a real-device check against a backed-up vault.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change and no new dependencies.
- Same Orbit release signing key as 0.27.0, so 0.27.0 updates in place.
- Android 8.0 or newer required, as in 0.27.0.
