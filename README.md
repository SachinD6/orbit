<p align="center">
  <img src="docs/img/logo.png" width="88" height="88" alt="Orbit">
</p>

<h1 align="center">Orbit</h1>

<p align="center">
  <strong>A private file vault for Android.</strong><br>
  Your photos, videos, and documents — encrypted on your phone before they are stored.<br>
  No account. No ads. No server we run.
</p>

<p align="center">
  <a href="https://github.com/SachinD6/orbit/releases/latest"><img src="https://img.shields.io/github/v/release/SachinD6/orbit?style=flat-square&color=6C8CFF" alt="Latest release"></a>
  <a href="https://github.com/SachinD6/orbit/actions/workflows/ci.yml"><img src="https://github.com/SachinD6/orbit/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Android-8%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8 or newer">
</p>

<p align="center">
  <a href="https://sachind6.github.io/orbit/"><strong>Download Orbit</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/INSTALL.md">Install guide</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/SachinD6/orbit/releases">Releases</a>
  &nbsp;·&nbsp;
  <a href="#for-developers">Developers</a>
</p>

<p align="center">
  <img src="docs/img/welcome.png" width="230" alt="Orbit welcome screen">
  &nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/img/library-dark.png">
    <img src="docs/img/library.png" width="230" alt="Orbit home screen">
  </picture>
  &nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/img/inner-timeline-dark.png">
    <img src="docs/img/images.png" width="230" alt="Orbit Images grid">
  </picture>
</p>

> [!NOTE]
> **What's new in Orbit 0.29.3** — A simpler Telegram-only start: sign in with your phone number and code, then create a new vault or restore an existing one. Existing local vaults can now move to your own Telegram channel from Settings > Telegram backup. See the [0.29.3 release notes](docs/RELEASE_NOTES_0.29.3.md) for details.

## Why Orbit

Most cloud apps ask you to trust their servers with your files. Orbit works the other way around:

- **Locked before it leaves your hands.** Every file, name, folder, and thumbnail is encrypted right on your phone with modern cryptography (XChaCha20-Poly1305).
- **No Orbit account or server.** Open the app and start in one tap. There is no sign-up, no subscription, and no analytics or crash-tracking SDK.
- **Fast and local-first.** Files are encrypted on your phone before upload, and your encrypted index and thumbnails stay on the device. Transfers continue in the background.
- **Backup on your own terms.** Files are encrypted on your phone and stored in a private Telegram channel you own, then restored with a 24-word recovery phrase.

## What you can do

- **Browse like a real gallery** — Home puts a search bar, recent photo cards, six category cards (Images, Videos, Audio, Documents, Apps, Other), and Collections right up front. Images and Recent grids keep each photo at its natural shape without blank gaps.
- **Open almost anything inside Orbit** — Swipe and zoom photos; stream video and audio with brightness/volume gestures, speed controls, subtitles, PiP, and background playback; read PDFs continuously with search and night mode; preview Word, Excel, PowerPoint, OpenDocument, RTF, EPUB, SVG, code, and text files; browse, extract, and create ZIP archives.
- **Stay organized** — Folders, multi-select move/copy/rename/delete, Favorites, hidden items, Trash with Undo, tags, storage overview, per-file history, and folder rewind.
- **Search privately** — Instant search across names, tags, and text pulled from photos or PDFs via optional on-device OCR (off by default; nothing leaves your phone).
- **Protect access** — Optional app lock (PIN, pattern, password, or biometric) with auto-lock timeout and screenshot blocking.
- **Use your language and theme** — English, Español, and हिन्दी, with System, Light, and Dark modes.
- **Update safely** — In-app updates download from GitHub and verify the file checksum and signing key before Android opens the installer.

## Screens

| Welcome | Home | Images |
| --- | --- | --- |
| <img src="docs/img/welcome.png" width="220" alt="Welcome screen"> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/img/library-dark.png"><img src="docs/img/library.png" width="220" alt="Home screen"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/img/inner-timeline-dark.png"><img src="docs/img/images.png" width="220" alt="Images masonry grid"></picture> |
| **Recent** | **Image viewer** | **Video player** |
| <img src="docs/img/recent.png" width="220" alt="Recent files grouped by day"> | <img src="docs/img/viewer.png" width="220" alt="Image viewer"> | <img src="docs/img/video.png" width="220" alt="Video player"> |
| **Audio player** | **PDF viewer** | **Document preview** |
| <img src="docs/img/audio.png" width="220" alt="Audio player"> | <img src="docs/img/pdf.png" width="220" alt="PDF viewer"> | <img src="docs/img/document.png" width="220" alt="Document preview"> |
| **Settings** | **Transfers** | **Health check** |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/img/settings-dark.png"><img src="docs/img/settings.png" width="220" alt="Settings screen"></picture> | <img src="docs/img/transfers.png" width="220" alt="Transfers screen"> | <img src="docs/img/health.png" width="220" alt="Vault health check"> |

## Install

1. Open **[sachind6.github.io/orbit](https://sachind6.github.io/orbit/)** on your Android phone and tap **Download Orbit for Android** — or grab the APK directly:
   `https://github.com/SachinD6/orbit/releases/latest/download/Orbit.apk`
2. Open the downloaded `Orbit.apk` file.
3. If Android asks, allow installs from your browser or file manager (and choose *More details → Install anyway* if Play Protect flags an unknown app).
4. Tap **Install**, then **Open** — tap **Sign in with Telegram**, enter your phone number and the code Telegram sends, then tap **Create new vault**.

**Requirements:** Android 8.0 or newer, 64-bit phone, ~100 MB free space (APK is 55.7 MB).

Need help or troubleshooting? See the [install guide](docs/INSTALL.md).

## Before you rely on it

Orbit is an **early preview**. Please keep these honest limits in mind:

- **Keep copies elsewhere.** Do not use Orbit as the only copy of files you cannot afford to lose.
- **New vaults use your own Telegram channel.** Orbit encrypts files on your phone and stores the encrypted parts in a private channel you own, with a 24-word recovery phrase for a new phone. Existing local-only vaults stay on this phone unless you move them from **Settings > Telegram backup**. Android backup stays off.
- **Telegram storage is still maturing.** Sign in, channel setup, and single-part upload/read-back work in live tests, but very large transfers, resuming after a force-kill, Telegram rate limits, second-device restore, and restored remote video playback still need full real-device testing. Orbit is not affiliated with Telegram (see [ADR-005](docs/adr/ADR-005-telegram-terms-risk.md)).
- **Update check notice.** On startup, Orbit checks `api.github.com` for newer releases (which sends your IP address and an `Orbit` user agent). There is no toggle to turn this off yet.
- **Sharing leaves the vault.** Using *Share* or *Open with* writes a temporary unlocked copy after a warning and clears it before the next share and on startup.
- **No independent security audit yet.** The design and threat model are public so anyone can review them.
- **Upgrading from 0.20.0 or 0.21.0?** Install the latest APK manually once — those two older builds had an installer bug. Versions 0.21.2 and newer update right inside the app.

## How it works

```mermaid
flowchart LR
  UI[Orbit app] --> DB[(Encrypted local index)]
  UI --> Core[Encryption & sync]
  Core --> TG[(Your private Telegram channel)]
  Core --> Local[Existing local vault storage]
  Core --> Stream[Private on-device stream]
  Stream --> Player[Video & audio player]
```

Everything is encrypted on your phone using keys derived from a 24-word recovery phrase (stored safely behind **Settings → Recovery phrase**). The local index is just a fast encrypted cache; your encrypted files and metadata log are the real durable copy in your Telegram channel. Media plays through a private loopback stream on the phone itself so large videos never have to be fully decrypted to disk.

Want the exact cryptography, wire format, and threat model? Read [docs/DATA_FORMAT.md](docs/DATA_FORMAT.md), [THREAT_MODEL.md](THREAT_MODEL.md), and [SECURITY.md](SECURITY.md).

## For developers

Most changes in Orbit are built with coding agents, so the repo includes clear guides, invariants, and automated checks.

```bash
cd app
flutter pub get
flutter analyze
flutter test --concurrency=1
flutter build apk --debug
```

Requires Flutter 3.24.5, Android SDK (NDK 27), Java 17, and host libsodium/SQLCipher for full tests. Release builds require the maintainer keystore in `app/android/key.properties` (see [docs/RELEASE.md](docs/RELEASE.md)).

### Documentation

| Guide | What's inside |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Always-on rules, commands, and task map for coding agents |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Setup, verification gates, invariants, and how changes ship |
| [docs/AGENT_GUIDE.md](docs/AGENT_GUIDE.md) | Architecture, data flows, task recipes, debugging, test map |
| [STATUS.md](STATUS.md) | Release history, verified evidence, and known blockers |
| [ROADMAP.md](ROADMAP.md) | Phase status and upcoming work |
| [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) | Colors, typography, spacing, components, motion |
| [docs/DATA_FORMAT.md](docs/DATA_FORMAT.md) | Encryption format, blocks, bundles, envelopes, database schema |
| [docs/TELEGRAM_CONSTRAINTS.md](docs/TELEGRAM_CONSTRAINTS.md) | Telegram API facts and terms review |
| [docs/BENCHMARKS.md](docs/BENCHMARKS.md) | Performance targets and measured numbers |
| [docs/RELEASE.md](docs/RELEASE.md) | Signing, pre-live checklist, and automated publishing |
| [docs/adr](docs/adr) | Architecture decision records |

## Contributing & license

Issues and pull requests are welcome — read [CONTRIBUTING.md](CONTRIBUTING.md) first. Please report security vulnerabilities privately as described in [SECURITY.md](SECURITY.md), never in a public issue.

Licensed under the [MIT License](LICENSE). Built with Flutter, Drift, SQLCipher, libsodium, Media3, PDFium, and TDLib.
