# Orbit 0.18.0

A calmer interface. Flat neutral surfaces replace the aurora gradients, and liquid glass now carries the floating chrome: bottom navigation, transfers pill, viewer controls, and onboarding sheets.

## Changed

- **Flat neutral palette.** Light mode moves to a gray background (`#F3F4F6`) with white cards and a single blue accent (`#2563EB`). Dark mode moves to near-black gray (`#111317`) with the same blue family. Hero panels, cards, and list rows no longer paint gradients or glow shadows.
- **Liquid glass components.** New `GlassSurface`, `GlassPill`, and `GlassIconButton` in `app/lib/ui/liquid_glass.dart`. Backdrop blur is clamped to sigma 18, a soft top-left sheen and thin rim give the glass edge, and high contrast mode switches the surface to opaque with a strong border and no blur. Tappable pills and icon buttons keep a 48dp minimum hit target, and press scale turns off when animations are disabled.
- **Floating navigation capsule.** The bottom bar sits in a glass capsule with 26 radius, blurred content behind it, and a soft shadow. The transfers pill floats above it in the same treatment.
- **Quieter file tiles.** Type tiles and icon badges are flat neutral surfaces now. Folders keep the accent icon, other file types use secondary gray, and filled badges use solid accent. Category and filter tints follow the same rule.
- **Flatter chrome everywhere.** Buttons lose elevation and accent shadows, the loading mark and onboarding logo are solid accent, snack bars match the neutral palette, and the design gallery gains a liquid glass section with a refreshed light golden.

No changes to crypto, storage, transfers, or the Telegram gateway in this release. Vaults, keys, and metadata formats are untouched, so an existing install updates in place.

## Verified

- 449 tests pass, 2 skipped by design. `flutter analyze` is clean. Eleven new liquid glass tests cover blur defaults, high contrast fallback, dark and light pills and icon buttons, 48dp hit targets, disabled state, 200 percent text, and press scale gating.
- Android 14 x86_64 emulator debug build. Light and dark Library, Recent, Settings, Transfers, Welcome, and vault creation checked on device. Health verified 4 parts at 100 percent on the existing demo vault. Image viewer rendered the decrypted photo, and the PDF preview showed Page 1 of 1. Screenshots refreshed in `docs/img`.
- Release APK built for arm64-v8a and x86_64, signed with the Orbit release key (`CN=Orbit`), with `libtdjson.so` packaged for arm64 only. The release APK was installed on the emulator and launched to the Welcome screen.

## Still open

- Physical arm64 phone proof is still pending. All device checks ran on the x86_64 emulator.
- Blur is confined to small floating surfaces, but a physical low-end phone run remains untested.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone. About 37 MB.

## Verify the download

Size. About 37 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `1f9b6c65a29b12de79b11e4738a25c124ce51d5462942e7fbf57b79ece24cbaf`
