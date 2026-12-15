# Orbit 0.16.0

A modern indigo and violet UI refresh and real previews for common documents and code files.

## New

- **Modern visual refresh.** Indigo and violet palette, gradient hero summary card, rounded cards, pill buttons, icon badges, gradient type tiles, floating three-tab bottom bar, and refreshed NavigationRail. Onboarding, Library, Recent, Search, Trash, Rewind, Transfers, Settings, Health, audio, video, and PDF chrome share the new look in light and dark.
- **Document previews.** DOCX paragraphs and tables, XLSX sheets and cells, PPTX slides, ODT, ODS, ODP, RTF, and EPUB open as readable text inside Orbit.
- **More previews.** Legacy `.doc`, `.xls`, and `.ppt` get best-effort readable text. SVG renders with a vector viewer and source fallback. Common code and text formats expand across source, config, scripts, logs, subtitles, and calendars. Unknown binary files show a safe hex excerpt instead of a dead end.
- **Preview safety.** Caps on archive input size, entry count, per-entry size, extracted characters, spreadsheet sheets, rows, columns, and cells, slide count, and chapter count. Text previews cap at 1 MiB. Extraction over 512 KiB runs in a background isolate.
- **Faster restore discovery.** Telegram restore now searches known chats and the server for the exact `Orbit Vault` title before falling back to paging the main chat list.
- **Design gallery and golden.** Gallery shows the new palette, hero surfaces, components, and states. The light golden baseline is refreshed and the dark 200 percent test passes.
- **Docs and screenshots.** README, install guide, design system, landing page, and screenshots use the new UI and document preview proof.

## Verified

- 419 tests pass, 2 skipped by design. Analyzer clean. CI green including the golden baseline.
- On an Android 14 x86_64 emulator, a generated `brief.docx` imported through the picker opened with its DOCX badge, headings, and table text visible.
- Light and dark modern UI checked on device across Library, Settings, Transfers, and Welcome.

## Still open

- Live Telegram proof covers single-part sign-in, channel setup, upload, and read-back from 0.13.0. Multi-GB uploads, resume after process kill, FloodWait, and restore on a second device are pending a fresh login code.
- Physical arm64 phone checks are still pending. PDF, background transfer completion, and DOCX preview ran on an x86_64 emulator.
- Bundled Orbit API credentials are not shipped. Telegram sign-in uses your own API ID and hash with the browser shortcut and clipboard fill.
- Local vaults stay on this phone only and are deleted on uninstall. Telegram-backed vaults upload to your own channel. Keep originals elsewhere.
- Legacy Office extraction is text-only and best effort. Complex layouts and non-Latin legacy binaries are incomplete.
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

Size. About 37 MB. Android 8 or newer, 64-bit phone.

SHA-256 of `Orbit.apk`. `765f84d54954715d2d0ab43349739d2fdc1066048691fc81dfd947efc59bac37`
