# Orbit 0.10.0

The Telegram engine is built. Wide folders open instantly.

## New

- A production TDLib gateway behind the same interface the local vault uses. Channel creation, encrypted part upload with caption headers, ranged download, history scan for resume, FloodWait parsing, and metadata transport are implemented and tested against a scripted fake TDLib. Live account use is still blocked on API credentials, so this build still stores files on the phone.
- Folder listing is paged. A folder with 100,000 children shows its first 100 rows immediately and loads more as you scroll.
- Recent is rebuilt on a proper index after benchmarks showed the old query walking the whole vault.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Telegram sync is not connected yet. Files stay on this phone and uninstalling deletes them.
- Imports are guarded at 4 GiB.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 24 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `09c75871c0a39e2f92b14e4789cbef71ce8bfc9f85bddb70b40806b01ac4b66d`
