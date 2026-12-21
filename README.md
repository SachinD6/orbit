<p align="center">
  <img src="docs/img/logo.png" width="88" height="88" alt="Orbit">
</p>

<h1 align="center">Orbit</h1>

<p align="center">
  A private, local-first file vault for Android.<br>
  Files are encrypted on your phone before they touch storage.
</p>

<p align="center">
  <a href="https://github.com/SachinD6/orbit/releases/latest"><img src="https://img.shields.io/github/v/release/SachinD6/orbit?style=flat-square&color=6C8CFF" alt="Latest release"></a>
  <a href="https://github.com/SachinD6/orbit/actions/workflows/ci.yml"><img src="https://github.com/SachinD6/orbit/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Android-8%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8 or newer">
</p>

<p align="center">
  <a href="https://sachind6.github.io/orbit/"><strong>Download for Android</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/INSTALL.md">Install help</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/SachinD6/orbit/releases">Releases</a>
</p>

<p align="center">
  <img src="docs/img/welcome.png" width="240" alt="Orbit welcome screen">
  &nbsp;
  <img src="docs/img/library.png" width="240" alt="Orbit library screen">
  &nbsp;
  <img src="docs/img/viewer.png" width="240" alt="Orbit image viewer">
</p>

> [!NOTE]
> Orbit is an early preview. Version 0.28.1 simplifies first-run onboarding: Welcome drops its feature rows and note card, Telegram sign-in is a quiet optional text button, and creating a new Telegram-backed vault after sign-in is a full button. It keeps the 0.28.0 backup restore fix, natural-size photo grids, tinted type icons, separated nav search button, and centered video play control with grouped secondary controls and vertical volume and brightness swipes. It keeps the rebuilt onboarding with country-code picker and real loading states, Telegram sign-in that restores instead of silently creating an empty vault, and the automated CI/release pipeline. It keeps the compact Telegram-like themes, confirmations, busy states, fixed toasts, encrypted thumbnails for images, video, audio, PDF, documents, and archives, and previews for PPT/PPTX, DOC/DOCX, XLS/XLSX (legacy XLS best-effort), PDF, ODT/ODS/ODP, RTF, EPUB, SVG, and text. Requires Android 8.0 or newer. Local vaults stay on the device; Android backup is off, so reinstalling after uninstall needs the recovery phrase. Live Telegram proof still covers single-part upload and read-back on an emulator. Large Telegram transfers, resume after a process kill, FloodWait, and restore on a second device are not live-proven yet. Users on 0.20.0 or 0.21.0 should install 0.25.0 manually once because their in-app installer hangs; 0.21.2 and newer update in-app. Do not use this build as the only copy of anything important.

## Why Orbit

Most cloud drives ask you to trust the server. Orbit is built the other way around.

- **Encrypted before storage.** Files are split into blocks and sealed with XChaCha20-Poly1305 on the device. Names, folders, and metadata are encrypted too.
- **No server we operate.** There is no account, no backend, no Orbit-run server, and no analytics or crash reporting SDK. Startup update checks contact GitHub at `api.github.com`, sending your IP address and the `Orbit` User-Agent; there is no setting to turn that check off yet. The vault works offline.
- **Recoverable by design.** A 24 word recovery phrase derives the vault keys. A new device rebuilds from the phrase and the encrypted channel.
- **Local-first.** The UI reads only from the local database. Network work is background reconciliation, never a spinner in your way.

## What works now

| Area | Status |
| --- | --- |
| Encrypted vault, recovery phrase, keystore storage | Available |
| One-tap onboarding with the recovery phrase hidden until opened in Settings | Available |
| Telegram-like compact light and dark themes with floating navigation, confirmations, busy states, and fixed toasts | Available |
| Dedicated Images, Videos, Audio, Documents, and Other pages with date groups | Available |
| Swipeable photo viewer with prev/next controls, page counter, and zoom-aware paging | Available |
| English, Español, and हिन्दी localization with Settings > Language | Available |
| Opt-in on-device OCR with encrypted tags and text/tag search | Available. ML Kit Latin script; emulator proof |
| Optional Resilient mode mirroring encrypted parity to a separate private channel | Available. Fake-gateway tested; live Telegram channel unverified |
| Phone benchmark gate harness for 1M nodes | Available. 100k emulator smoke passed; 1M device run pending |
| In-app updates from the latest GitHub release with SHA-256 check and system installer | Available |
| File manager: selection, batch move/copy/duplicate/rename/delete, drag to move, sort/filter/view memory, favorites, hidden items, Trash, per-file history | Available |
| Outbound Share and Open with through a scoped FileProvider with plaintext warning and temp cleanup | Available |
| Storage dashboard and tags manager | Available |
| ZIP archive browse, extract, and create | Available |
| PDF continuous viewer with pinch/double-tap zoom, search, text selection, outline, links, password prompt, night mode, page jump | Available. pdfrx/PDFium; emulator host-tested, native run pending |
| Media3 video and audio: speed, fit modes, brightness and volume gestures, double-tap seek, orientation menu, compact landscape controls, lock, fullscreen, subtitles and audio tracks, PiP, background playback, resume | Available. Emulator e2e passed |
| Dedicated Favorites page with unfavorite and folder/file opening | Available |
| App lock with device credential/biometric prompt, auto-lock timeout, and optional screenshot protection | Available |
| Android backup and device transfer disabled for keys, index, and staging | Available |
| Release builds fail without the Orbit signing key | Available |
| Multi-file picker that queues every selected file together and shows progress immediately | Available |
| Native picker streaming into staging with 1 MiB buffer, fused dedup hash, progress, and crash resume | Available |
| Parity built from encrypted upload parts on a background isolate | Available |
| File actions: Rename, Details, Save a copy, Delete | Available |
| Compacted encrypted metadata snapshots | Available |
| Wide-screen NavigationRail layout for tablets and foldables | Available |
| Design gallery with a light golden baseline and dark 200 percent check | Available |
| Import from the Android picker | Available |
| Image, text, markdown, and code preview | Available |
| DOC, DOCX, XLS, XLSX, PPT, PPTX, PDF, ODT, ODS, ODP, RTF, EPUB, SVG, and text previews | Available. Legacy XLS is best-effort text recovery |
| Universal encrypted thumbnails for images, video, audio, PDF, documents, archives, and other files with average-color placeholder | Available. Video extraction emulator-proven; PDF and HEIC paths fake-tested |
| Encrypted local index with SQLCipher | Available |
| Offline recovery CLI from phrase and data folder | Available |
| Android share target | Available |
| Backup rules. Wi-Fi only, charging only, camera folder import | Available |
| Erasure parity with automatic repair of a lost part | Available |
| Paged folder listing for very wide folders | Available |
| Telegram sign-in in onboarding with your own api_id and api_hash | Live-tested on an emulator. Browser shortcut and clipboard fill added |
| Restore discovery on a new device by trial decryption | Title search first, chat-list scan fallback. Channel scan live-tested; existing-vault discovery unproven live |
| Encrypted bundling for small files | Available |
| Search as you type with FTS5, top 200 bounded results, and indexed summary counts | Available |
| Trash, restore, and Undo | Available |
| Rewind a folder to an earlier moment | Available |
| Export the decrypted tree | Available |
| Health screen with verified ring and honest issue list | Available |
| Video and audio preview with encrypted range streaming, cached blocks, bounded backpressure, and common containers | Available |
| Native libsodium crypto | Available |
| Transfer queue with up to 3 concurrent jobs, parallel parts, pause, resume, prioritize, and part map | Available |
| Prompt pause and cancel during large imports | Available |
| Fresh uploads skip channel history lookup; bundles upload parts in parallel | Available |
| Android foreground service with live notification | Available. Background completion verified on an x86_64 emulator with a 120 MB import |
| PDF preview with pinch zoom | Available. Rendered on an x86_64 emulator |
| Offline DOCX proof on device | Opened through picker on emulator |
| Telegram channel sync | Live-tested single-part upload and read-back. Multi-GB, resume, FloodWait unproven |
| Multi-device sync over Telegram | Core tested with fakes. Second-device restore unproven live |

## Install

Open **[sachind6.github.io/orbit](https://sachind6.github.io/orbit/)** on your phone and tap the download button. The direct APK link is:

```
https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk
```

Android 8 or newer, 64-bit phone. The APK is self-signed, so Android may ask you to allow installs from your browser or from Orbit for in-app updates. Full steps and troubleshooting are in [docs/INSTALL.md](docs/INSTALL.md).

## Screens

| Recent | Images page | Transfers |
| --- | --- | --- |
| <img src="docs/img/recent.png" width="220" alt="Recent files grouped by day"> | <img src="docs/img/images.png" width="220" alt="Dedicated Images page with photo grid and date headers"> | <img src="docs/img/transfers.png" width="220" alt="Completed transfer with progress"> |
| **Settings** | **Library** | **Document preview** |
| <img src="docs/img/settings.png" width="220" alt="Settings with Appearance, Trash, Export, Health, About"> | <img src="docs/img/library.png" width="220" alt="Library with categories and files"> | <img src="docs/img/document.png" width="220" alt="DOCX document preview inside Orbit"> |
| **Library dark** | **Settings dark** | **Image viewer** |
| <img src="docs/img/library-dark.png" width="220" alt="Orbit library in dark mode"> | <img src="docs/img/settings-dark.png" width="220" alt="Orbit settings in dark mode"> | <img src="docs/img/viewer.png" width="220" alt="Orbit image viewer with bottom action bar"> |
| **PDF viewer** | **Video playback** | **Audio player** |
| <img src="docs/img/pdf.png" width="220" alt="Continuous PDF viewer inside Orbit"> | <img src="docs/img/video.png" width="220" alt="Orbit video player with progress bar and native controls"> | <img src="docs/img/audio.png" width="220" alt="Orbit audio player with album art and large transport controls"> |

## How it works

```mermaid
flowchart LR
  UI[Flutter UI] --> DB[(SQLCipher index<br>with FTS5)]
  UI --> Use[Use cases]
  Use --> Crypto[libsodium<br>XChaCha20-Poly1305]
  Use --> Gateway[Telegram gateway<br>interface]
  Gateway --> Local[Local ciphertext store]
  Gateway --> TDLib[TDLib via FFI]
  TDLib --> TG[(Telegram channels)]
  Use --> Range[Loopback range server]
  Range --> Player[Video and audio]
```

The local database is a cache. The encrypted metadata log and content parts are the durable copy. A channel scan that decrypts part headers rebuilds the file to parts map without the local database.

## Security

- Fresh 256-bit master key per vault, recoverable as a 24 word BIP39 phrase. The phrase stays hidden during onboarding and opens in Settings behind an explicit reveal.
- HKDF-SHA256 derives metadata, snapshot, file wrapping, dedup, and vault id keys.
- Each file version gets a fresh key. Each block uses a nonce derived from that key and its index.
- Associated data binds the format version, block index, total blocks, final block flag, and length. Truncation and block swapping fail authentication.
- Part captions carry an encrypted header with no names.
- The loopback range server binds to `127.0.0.1`, uses a random port and a per-session token, and never writes plaintext to disk.
- In-app updates download over HTTPS from allowlisted GitHub hosts, require a published SHA-256 digest, and verify it before Android's installer opens. Android enforces the signing key, so an APK signed with a different key is rejected.

Known limits.

- The local index is sealed with SQLCipher. Plaintext databases from older builds migrate in place on first open.
- Metadata snapshots record the exact op ids they applied, so compaction only deletes those ops and older snapshots.
- Telegram API Terms review and residual clauses 1.3 and 3.3 risk are recorded in [docs/adr/ADR-005-telegram-terms-risk.md](docs/adr/ADR-005-telegram-terms-risk.md). Orbit is not affiliated with or endorsed by Telegram.
- Telegram sees ciphertext sizes, part counts, and timing.
- This code has not had an independent security audit.
- App lock is optional and off by default. When enabled it gates the UI behind the phone's device credential or biometric prompt with a timeout and optional screenshot protection. When disabled, anyone who can unlock the phone can open Orbit. The cached Flutter engine keeps the session in memory while the process lives.
- Outbound Share and Open with decrypt the chosen files into app-private `orbit-tmp` after a plaintext warning; the folder is cleared before the next outbound action and at startup. PDFs and archives also use private temp data or bounded in-memory processing and never leave the device by themselves.
- Video background playback uses a Media3 MediaSessionService with a generic "Orbit is playing" notification. Casting is not supported because the local stream is loopback-only.
- Archives are capped at 512 MiB input, 10,000 entries, 2 GiB expanded total, and 512 MiB per entry. Extraction and ZIP creation call the vault direct import path, which currently caps each entry at 32 MiB.
- PDF adds PDFium native libraries; the release APK is 55.8 MB.
- Startup update checks contact GitHub (`api.github.com`) and send your IP address and the `Orbit` User-Agent. There is no setting to disable the check yet.
- Transfers run under a foreground service with a notification. Android may still stop long jobs under battery pressure.
- Plaintext staging copies exist in app private storage while an import is queued, running, paused, or failed and are deleted on completion or cancel. PDF temp files are deleted on close and swept at startup; startup also sweeps other stale plaintext temp and cache residue.
- Android backup and device transfer are off for all app data domains. Uninstalling deletes a local vault and its ciphertext. A Telegram-backed vault can be found again on a new device with the recovery phrase and sign-in. Keep originals elsewhere.

Read [THREAT_MODEL.md](THREAT_MODEL.md), [docs/DATA_FORMAT.md](docs/DATA_FORMAT.md), and [docs/TELEGRAM_CONSTRAINTS.md](docs/TELEGRAM_CONSTRAINTS.md).

## Build from source

Requirements. Flutter 3.24.5 or newer, Android SDK with NDK 27, Java 17, and libsodium on the host for tests.

```bash
cd app
flutter pub get
flutter test --concurrency=1
flutter analyze
flutter build apk --debug
```

Release builds require the keystore configured in `app/android/key.properties`, which is gitignored. Without it, release builds fail in Gradle; debug builds still work without it. The process is documented in [docs/RELEASE.md](docs/RELEASE.md).

## Testing

CI runs the analyzer, the full test suite, a native crypto performance floor, and a debug APK build on every push. The suite covers tamper cases, upload resume after a kill, prompt pause and cancel during blocked or large transfers, concurrent jobs and parallel parts, fresh-install restore, metadata compaction, snapshot replay, two-device conflicts, FTS search, Rewind, trash and purge, export, health reports, onboarding without a visible seed, dark mode persistence, file actions, multi-file import, and vault isolation between phrases. The README screenshot table and docs images stay current.

Measured on this desktop. XChaCha20-Poly1305 through libsodium runs at 255 to 441 MB/s encrypt across 256 KiB to 4 MiB blocks in the latest run, about 15 to 26 times the pure Dart backend. Library summary at 200,000 nodes fell from 1,090 ms to 23.9 ms, Recent from 93 ms to 7.0 ms, and bounded broad search from 209 ms to 3.7 ms. The native floor test fails CI if the app silently falls back. See [docs/BENCHMARKS.md](docs/BENCHMARKS.md).

## Documentation

| Document | What it covers |
| --- | --- |
| [STATUS.md](STATUS.md) | Current state, evidence, and blockers |
| [ROADMAP.md](ROADMAP.md) | Phase status and next units |
| [docs/INSTALL.md](docs/INSTALL.md) | Download and first run for non-technical users |
| [docs/DATA_FORMAT.md](docs/DATA_FORMAT.md) | Keys, blocks, bundles, envelopes, tables |
| [docs/TELEGRAM_CONSTRAINTS.md](docs/TELEGRAM_CONSTRAINTS.md) | Verified API facts and terms risks |
| [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) | Tokens, components, motion, accessibility |
| [docs/BENCHMARKS.md](docs/BENCHMARKS.md) | Targets, harness, measured numbers |
| [docs/PHASE1_DEMO.md](docs/PHASE1_DEMO.md) | What was proven on a device |
| [docs/adr](docs/adr) | Architecture decision records |

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first. Security reports go through [SECURITY.md](SECURITY.md), never a public issue.

## License

MIT. See [LICENSE](LICENSE).

Built with Flutter, Drift, libsodium, and TDLib.
