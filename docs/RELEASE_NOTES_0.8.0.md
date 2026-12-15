# Orbit 0.8.0

Share to Orbit, and lost parts can be repaired.

## New

- Android share target. Share a file from your gallery or file manager to Orbit. It lands in Transfers, encrypted like every other import.
- Erasure parity. Orbit now stores two parity shards per four part stripe. If a part goes missing, open Settings, Health, and tap Repair missing parts. Orbit rebuilds the part from the surviving data and parity, then reads it back to prove it.
- Repair is honest. If parity is missing, too many parts are gone, or a part is corrupt but present, Orbit says so and changes nothing.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Updating from an earlier build keeps your vault. The database migrates on first open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Telegram sync is not connected yet. Files stay on this phone and uninstalling deletes them.
- Parity is stored on this phone today. A second channel arrives with live Telegram sync.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 24 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `67c056a0e5f446b3fd36356422dd9d3f37807552fec23c5c297f590024807b4b`
