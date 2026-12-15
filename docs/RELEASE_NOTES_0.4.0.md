# Orbit 0.4.0

Imports now stream through a real transfer queue.

## New

- Import queues the file and returns to the app immediately. Files are encrypted part by part, so Orbit no longer needs to hold a whole file in memory. The 32 MiB import cap is gone. The queue accepts files up to 4 GiB.
- The Transfers tab shows every job with a segmented part map, parts and bytes done, live speed, and ETA.
- Pause, resume, retry after a failure, cancel, and prioritize.
- Jobs persist in the vault database. If the app closes mid import, Orbit resumes from the parts already sent when it opens again, without duplicates.
- A small progress pill sits above the navigation bar while work is active. Tap it to open Transfers.
- Flood waits are honored for their exact duration before the same part is retried.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Full steps and troubleshooting. [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Still true

- Transfers run while Orbit is open. An Android foreground service for background transfers is not in this build yet.
- Telegram sync is not connected yet. Files stay on this phone and uninstalling deletes them.
- PDF preview is not ready.
- This build is self-signed and not from Google Play. Play Protect may ask you to confirm.

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

Size. About 19 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `bb5306334cfaa46c5f4019c844acc12dd85435521df398f6b928260b2fa0df3f`
