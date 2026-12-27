# Orbit 0.33.0

Orbit 0.33.0 scales Orbit for very large vaults (100,000+ files), makes imports
and large video playback much faster, hardens Telegram rate-limit protection,
adds guided personal Telegram API key setup, and fixes homepage label truncation
and the Transfers badge counter.

## What changed

- **Built for huge vaults:** Category browsing now pages smoothly through
  100,000+ files with month navigation and bounded memory, faster database
  indexes, multi-core encryption workers, and a smarter cancellable thumbnail
  pipeline that keeps scrolling responsive.
- **Instant local-first imports & 32 MiB storage:** Newly imported files are
  encrypted locally and appear, open, and stream right away while uploading to
  Telegram in the background. Larger 32 MiB parts, small-file bundling, batched
  metadata logs, and chunked compressed snapshots cut Telegram API traffic
  dramatically while keeping existing 4 MiB and mixed vaults fully readable.
- **Lower memory usage & faster backups:** Parity recovery now streams in small
  slices so large files use far less RAM, local vault metadata appends safely
  with crash recovery instead of rewriting the whole index, and restored
  thumbnails heal automatically.
- **Faster large video playback:** Improved prioritized streaming and download
  cancellation make seeking and starting playback on files over 1 GB noticeably
  quicker.
- **Stronger Telegram rate-limit safety:** All uploads, metadata syncs, and
  reads now share one gentle pace limiter that saves Telegram cooldown timers
  across app restarts. Long or repeated rate limits automatically pause sync
  with a clear banner and manual **Resume** button in Transfers.
- **Guided personal Telegram API key sign-in:** New Telegram sign-ins walk
  through creating your own free API key on `my.telegram.org` with one-tap
  clipboard paste and live validation so your account stays isolated from
  shared traffic. Existing users keep working seamlessly and can switch in
  **Settings > Backup > Bring your own Telegram API key** without losing files
  or channel data.
- **Homepage label & badge fixes:** Category and collection labels on 360 dp
  screens no longer clip with ellipses across English, Spanish, and Hindi, and
  the Transfers badge cleanly caps at `99+` without overflowing the top bar
  (#49, #58).

## Verification

- Release APK is built, signed (`CN=Orbit`), verified (arm64-v8a and x86_64,
  `libtdjson.so` arm64 only), and published by `.github/workflows/release.yml`
  on tag `v0.33.0`.
- SHA-256 of `Orbit.apk`: stamped automatically by the release workflow.
- Local signed verification build: `0.33.0+45` (`CN=Orbit`, `16c7f9a8...bece23`,
  `arm64-v8a` and `x86_64`, `libtdjson.so` arm64 only, `58,810,322` bytes,
  SHA-256 `f8a709ed51f166f0ee3771ca97c0d404ff45298f7be85ea880d03f237f1f57e8`).
- Local verification: `dart format` clean (249 app files, 2 CLI files, 0
  changed), `flutter analyze` clean, `dart analyze` clean, full
  `flutter test --concurrency=1` green (1,100 passed, 23 opt-in skipped, 0
  failed, 0 SQLCipher skips), and `tool/orbit_cli` `dart test` green (10/10
  passed).
- Screenshots in `docs/img/` remain from Orbit 0.32.0 (video player from the
  unchanged Media3 emulator build).
- Not verified live on a physical ARM64 Android device or live Telegram account:
  SQLCipher timings, scroll frame rates, and peak RAM with 100k real photos;
  360 dp / 200% text-scale visual check of the guided BYO sign-in screen and
  Settings BYO card; live `my.telegram.org` clipboard flow; Settings API key
  switch against an existing `Orbit Vault`; multi-GB 32 MiB upload and
  process-kill resume; persisted live `FLOOD_WAIT` cooldown across restarts; and
  restored remote video playback.

## Notes

- Existing vaults, files, and settings stay intact. Database schema upgrades
  automatically from version 6 to version 7 with additive nullable columns and
  indexes.
- Existing 4 MiB vaults, mixed 4 MiB / 32 MiB vaults, legacy plain-JSON
  snapshots, single-op logs, and flat thumbnail caches stay readable.
- Same Orbit release signing key as 0.32.0, so updates install in place.
- Android 8.0 or newer and a 64-bit phone are required.
