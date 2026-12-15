# Orbit 0.12.0

Small files bundle. Telegram vaults can be found again.

## New

- Tiny files now pack into one encrypted bundle stream. Thirty small text files that used to mean thirty messages now upload as one part. Each file stays individually readable and seekable by range.
- Bundles survive a fresh restore. Snapshots now carry bundle rows and member entries, so a restored vault reads bundled files byte exact.
- Telegram restore discovery. On a new device, sign in with Telegram, restore your phrase, and Orbit searches your channels for the vault whose metadata decrypts with that phrase. It only creates a new channel when none matches.
- Sign-in no longer throws away a stored vault channel.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Live Telegram use is still unproven against a real account. The gateway and discovery are tested with a scripted fake.
- The default vault still stores files on this phone unless you sign in with Telegram in onboarding.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 36 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `1a6e27d130266f3be27a7bd9ce7ce590d3f28e2be28fd2db3fed70482e4b5804`
