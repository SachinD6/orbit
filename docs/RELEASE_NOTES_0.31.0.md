# Orbit 0.31.0

Orbit 0.31.0 introduces a complete Material 3 × One UI redesign across the app,
bringing a new radial storage dial, jewel-tonal category cards, dynamic
wallpaper colors on Android 12+, smoother motion, and bundled Plus Jakarta Sans
typography.

## What changed

- **New Material 3 × One UI design system:** calmer light (`#F3F5F9`) and
  true-dark OLED (`#080808`) surfaces with sculptural rounded focus blocks,
  refreshed dual-state outlined/filled icons, and bundled Plus Jakarta Sans
  typography with Devanagari fallback for Hindi.
- **260° radial storage dial:** both Home and Storage now display a rounded
  category-colored gauge with live byte counts and a subtle shield anchor
  instead of a straight progress bar.
- **Jewel-tonal category cards & editorial Home:** compact category cards with
  tinted gradients and glowing icon badges sit right above the floating dock,
  paired with a two-tier header, clean search pill, magazine-style Recent
  strip, integrated Import and New folder controls, and a unified
  Sort | Filter | View capsule over grouped file rows.
- **Dynamic wallpaper colors (Android 12+):** Orbit can adapt its accent color
  from your device wallpaper while keeping text contrast WCAG AA legible. Turn
  it on or off anytime in **Settings > Appearance** with a live accent swatch.
- **Refined Viewer, Gallery & Settings:** balanced single-rim glass chrome,
  drag-up-for-details with spring snap-back, crisp filmstrip spacing, M3
  Expressive tonal filter pills with 4dp masonry gutters, a compact Settings
  Vault Status Hero card, bottom-anchored confirmation dialogs on phones,
  concentric halo rings on Welcome, and matching light/dark Android launch
  screens with no flash.

## Verification

- Release APK: 56,355,208 bytes (56.4 MB), versionCode 40, versionName 0.31.0,
  signed with the Orbit release key (`CN=Orbit`, certificate SHA-256
  `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`),
  arm64-v8a and x86_64, `libtdjson.so` arm64 only, minSdk 26, targetSdk 34.
- SHA-256 of `Orbit.apk`: da03be41ef527f12742c6685dfbcee72e4a08037ff773891a76783be02a64e04
- Built-in credential check: both `ORBIT_TELEGRAM_API_ID` and
  `ORBIT_TELEGRAM_API_HASH` are present in `lib/arm64-v8a/libapp.so`.
- Full app suite: 870 tests passed, 2 skipped by design
  (`tdlib_ffi_spike_test.dart` and `benchmark_gate_test.dart`; host SQLCipher
  ran and passed). `flutter analyze` and `dart format` gate (228 files) clean.
- Not verified live on a physical Android 12+ device: wallpaper accent
  extraction, cold-launch splash transition, 120Hz scroll/spring feel, hardware
  Devanagari rendering in dark mode, and live Telegram large transfers,
  process-kill resume, second-device restore, and restored remote video
  playback.

## Notes

- Existing vaults, files, and settings stay intact. No database schema change.
- Same Orbit release signing key as 0.30.1, so updates install in place.
- Android 8.0 or newer and a 64-bit phone are required, as in 0.30.1.
