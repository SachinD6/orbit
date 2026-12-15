# Orbit 0.15.0

Device checks for PDF and background transfers, wide-screen layout, a design gallery, and refreshed Telegram terms notes.

## New

- **PDF rendering verified on an emulator.** Imported `demo.pdf` through the Android picker and opened it in the viewer. The rendered page showed the PDF text, circle, and Page 1 of 1.
- **Background transfer completion verified on an emulator.** Imported a 120 MB file, pressed Home within 2 seconds, and watched the foreground service and `Orbit is transferring` notification run at 5 and 10 seconds. Both cleared by 15 seconds while the process stayed alive. Reopening Orbit showed 5 files including the 120 MB file.
- **Wide-screen layout.** Screens 720 px and wider use a NavigationRail with centered content instead of the bottom NavigationBar. Phones keep the three-tab bottom bar.
- **Design gallery.** Settings > Design gallery shows the palette, type scale, buttons, chips, file tiles, progress, and empty state. Widget-tested in dark mode at 200 percent text and covered by a light golden baseline.
- **Telegram API disclosure.** Onboarding and Settings now say Orbit uses the Telegram API and is not affiliated with or endorsed by Telegram.
- **Terms review recorded.** ADR-005 was refreshed against the official Telegram API Terms of Service and Sponsored Messages pages. Clauses 1.3 and 3.3 remain an open risk for a storage-only client. Keep Telegram sign-in as an early preview until Telegram answers in writing.

## Still honest

- Live Telegram proof still covers single-part sign-in, channel setup, upload, metadata sync, and read-back from 0.13.0. Multi-GB uploads, resume after process kill, FloodWait, and restore on a second device are not live-proven yet.
- Physical arm64 phone checks are still pending. PDF and background transfer proofs ran on an x86_64 emulator.
- Orbit asks for your own API ID and hash. Bundled Orbit credentials are not shipped.
- Local vaults stay on this phone only and are deleted on uninstall. Telegram-backed vaults upload to your own channel. Keep originals elsewhere.
- This build is self-signed. Android may ask you to allow installs from your browser or confirm with Play Protect.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone. About 36 MB.

## Verify the download

Size. About 36 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `c9dc8f7deb55701c4309c7f675b2f932bb00bfc00f40c2c2c1ad2d5f95ced73b`
