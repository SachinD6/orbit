# Orbit 0.17.0

Faster imports, indexed browsing, and a bolder premium interface.

## New

- **Imports start instantly.** Picker and share cache files move into staging on the same volume, so the transfer row and progress bar appear without a copy first. Staging rows persist their source and resume after the process is recreated. The engine stays attached when the activity leaves while the foreground service keeps an upload alive.
- **Uploads do less work.** Parity shards are built from encrypted parts as they upload, encoded on a background isolate, instead of downloading the finished file back from the gateway. Only parts missing from a resumed upload fall back to download. Dedup hashing uses libsodium HMAC-SHA256, and ephemeral TDLib temp files skip fsync.
- **Faster encryption hot path.** libsodium reuses native scratch buffers and writes the nonce prefix directly into the output buffer. Desktop encrypt throughput rose from 162 to 255 MB/s at 256 KiB blocks and from 280 to 397 MB/s at 1 MiB blocks.
- **Faster index and browsing.** Schema v4 adds an indexed extension column with partial live and trash indexes, version and part indexes, and wider ordering indexes. At 200,000 nodes on desktop, Library summary fell from 1,090 ms to 23.9 ms, Recent first emission from 93 ms to 7.0 ms, and bounded broad-prefix search from 209 ms to 3.7 ms. Library pages now carry child counts and file sizes, so scrolling stops resubscribing growing ID lists. Recent batches ancestor checks and keeps scanning past a page of trashed files. Search returns the top 200 matches from a capped FTS candidate set.
- **Faster startup and scrolling.** The first frame is a branded loading screen while the support directory and vault key resolve. Vault readiness uses an EXISTS probe instead of loading every node. ThemeData is cached. Tabs build lazily on first visit and stay mounted under Transfers, so returning keeps scroll position and loaded pages. Thumbnails share in-flight work, keep a memory LRU, use targeted node and version queries, and decode at 256 px. Camera folder scans throttle to once a minute. Share inbox tolerates a cleared cache directory.
- **Premium interface refresh.** CRED-inspired dark and pastel light themes with an aurora backdrop, three-stop brand gradient, large display type, glassy gradient cards, tinted category tiles with bold counts, press-scale targets with haptics, gradient transfer bars, floating glass navigation, an animated Transfers overlay, a redesigned welcome flow with stacked glass sheets and a gradient primary action, and a branded launch screen.
- **Telegram sign-in.** Resend code button with an inline hint.

## Verified

- 431 tests pass, 2 skipped by design. `flutter analyze` is clean.
- On an Android 14 x86_64 emulator debug build, a 600 MB file imported through the Android picker and listed in Library at 600.0 MB. A second 600 MB import was sent to Home while the foreground notification was active; the notification stayed up for 7 more seconds, cleared on completion, the process stayed alive, and reopening Orbit showed 7 files including the 600 MB file.
- Light and dark themes, Welcome, Library, Recent, Settings, and Transfers checked on the emulator. Screenshots in `docs/img` are refreshed from this build.
- Desktop benchmarks with run counts and limiter notes are in `docs/BENCHMARKS.md`.

## Still open

- Live Telegram proof still covers single-part sign-in, channel setup, upload, and read-back from 0.13.0. Multi-GB uploads, resume after process death, FloodWait, and second-device vault discovery need a fresh login code.
- Physical arm64 phone proof is pending. The packaged arm64 `libtdjson.so`, PDF rendering, background transfers, and benchmarks ran on an x86_64 emulator or desktop.
- Telegram API Terms clauses 1.3 and 3.3 still need a written answer from Telegram. See `docs/adr/ADR-005-telegram-terms-risk.md`.
- Local vaults live on this phone only and are removed on uninstall. Telegram-backed vaults upload to your own channel. Keep originals elsewhere.
- This build is self-signed. Android may ask you to allow installs from your browser or confirm with Play Protect.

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

SHA-256 of `Orbit.apk`. `240b1d9c26cd9af832e337ddd77392a6c69082b8ea79060806130480233bdf9d`
