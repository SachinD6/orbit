# Orbit file manager and viewer plan

Status: implemented in Orbit 0.21.0; release packaging fixed in 0.21.1 and 0.21.2; viewer UI redesigned in 0.22.0. This document is retained as the research and scope record.
Date: 2026-12-18. Baseline: Orbit 0.20.0.

## Diagnosis

Orbit is a solid encrypted vault with good import, search matching, categories, image swiping, OCR, and local recovery. It does not yet feel like a file manager because most organizing actions and real viewer features are missing.

The main gaps are not cosmetic:

1. You cannot move, copy, duplicate, batch rename, batch delete, share out, or open with another app inside the vault. `OpKind.move` exists in the metadata layer but `VaultService` has no move method.
2. There is no selection mode. Long-press does nothing. File actions exist only in the Library three-dot menu and are absent on category, Recent, Search, and Trash rows.
3. Sorting and filtering do not exist. Folder order is fixed alphabetical and category order is fixed newest-first.
4. PDFs are rendered one page at a time as a PNG with previous and next buttons. There is no continuous scrolling, page jump, text selection, search, outline, links, or rotation.
5. Video playback is play/pause, seek, mute, and duration only. There is no speed, aspect or fit mode, auto-hide controls, double-tap seek, swipe gestures, subtitles, audio track selection, picture-in-picture, background audio, resume position, or next/previous video.
6. The app has no in-app lock, so anyone with an unlocked phone can open it. The internal audit already flags this as the main trust gap.

## What a proper mobile file manager has

Researched against Samsung My Files, Google Files, Apple Files, Solid Explorer, MiXplorer, CX File Explorer, Material 3 navigation, Android sharesheet, and modern media viewers.

### Navigation

- A home surface with search, recent files, categories, storage locations, and storage insight.
- A real folder tree: breadcrumbs with tap-to-jump, parent back arrow, system back moving up one level, per-folder scroll position, and return to the exact folder after viewing a file.
- Persisted last folder, view mode, and sort choice across launches.
- Search that can be scoped to the current folder or the whole vault, with type/date/size filters, recent searches, result paths, and actions on results.
- Sort options: name, date, size, type, ascending/descending, folders first, remembered per folder in power-user tools.
- Grid/list modes with useful density and clear metadata.
- Wide-screen layouts with a navigation rail, and a list/detail or dual-pane view on tablets and foldables.

### File operations

- Long-press or select button enters selection mode with a contextual bottom action bar, select all, and item count.
- Move, copy, cut, paste, duplicate, rename, and batch rename.
- Delete to Trash with Undo, batch restore, batch purge, Empty Trash, item size/date/origin, and a restore conflict rule.
- Share out through the Android sharesheet and Open with through the Android intent resolver using scoped FileProvider grants.
- Details with type, size, created/modified dates, location, media metadata, checksum, and encryption state.
- Compress/extract ZIP, storage dashboard, largest files, and duplicate detection. Orbit already stores a dedup hash that makes duplicate detection cheap.
- Drag and drop on tablets and with a mouse.

### Viewers

- Images: swiped gallery, zoom, preload, counter, metadata, share, rename, details, delete with Undo, HEIC support, and bounded memory.
- Video: auto-hiding controls, double-tap seek, horizontal scrub, vertical brightness/volume, long-press speed, playback speed, fit/crop/rotation, subtitles, audio tracks, resume position, queue next/previous, picture-in-picture, background media notification and lock-screen controls, lock button, buffering state, and a readable error detail.
- Audio: queue, next/previous, background playback, notification and lock-screen controls, speed, resume, and metadata/artwork.
- PDF and documents: continuous vertical scroll by default, focal-point pinch zoom and double-tap zoom, nearby-page prefetch with bounded memory, page jump and thumbnails, remembered last page, in-document search, text selection/copy, outline/bookmarks, links, rotation, night mode, password prompt, and share/print.
- Trash as a first-class surface, not a Settings-only utility.
- Favorites/pinned folders and quick access on the home surface.
- Security guardrails: plaintext warning before sharing/exporting/opening outside the vault, streamed decryption instead of whole-file memory loads, temp cleanup on return and startup, plus PIN/biometric lock, auto-lock, and screen-capture protection.

## Priority plan

Effort: S small, M medium, L large.

### P0: makes Orbit feel like a file manager

| Item | Effort | Notes |
| --- | --- | --- |
| Selection mode and contextual bottom action bar on Library, grid, category, Recent, Search, and Trash | M | Long-press, select all, item count, checkmarks, haptics, batch actions |
| Move inside the vault | M | Destination picker with breadcrumbs and New Folder; batch move; wire through `OpKind.move` and metadata sync |
| Copy, duplicate, cut/paste inside the vault | L | Reuse stored versions where possible; conflict naming; batch support |
| Sort, filter, and view persistence | M | Name/date/size/type, asc/desc, folders first; per-folder memory; new indexed queries where needed |
| Action parity everywhere | S/M | Row menu in category, Recent, Search, grid folders; viewer rename/details/share/delete; FAB expands to Import and New folder |
| Search upgrade | M | Folder vs vault scope, type/date/size filters, path on result rows, recent searches persisted, filters run before the 200-row cap or remove silent caps |
| Trash as a first-class surface | S/M | Entry from Library, size/date/origin, batch restore/purge, Empty Trash, restore conflicts |
| Outbound Share and Open with with plaintext guardrails | M | General FileProvider, stream decrypted temp file, per-URI grants, warn before plaintext leaves encryption, delete on return and startup; rewrite Save a copy and Export all to stream |
| Navigation polish | S/M | Folder name in header, breadcrumb collapse, preserve parent scroll, remember last folder/view/sort, predictive back opt-in |
| PDF continuous scroll | M | Replace page-by-page with continuous scrolling; then pdfrx upgrade below |
| Video controls v1 | M | Gestures, speed, aspect/fit, fullscreen, auto-hide, resume, lock, PiP, diagnostics, localized labels |

### P1: makes it satisfying to live in

| Item | Effort | Notes |
| --- | --- | --- |
| PDF engine upgrade to pdfrx | M | Text selection, search, outline, links, password, night mode, thumbnails |
| Video engine upgrade to a local Media3 plugin | L | Embedded audio/subtitle tracks, background media session, notification, lock-screen controls, audio focus |
| Audio queue and background playback | M | Next/previous in category, notification, speed, resume |
| Favorites and quick access | S/M | Pinned folders on home, stored in encrypted metadata |
| Storage dashboard | M | Vault bytes by category/folder, largest files, reclaimable Trash, dedup savings, free space |
| App lock | M | PIN or biometric on launch/resume, auto-lock timeout, lock on background, optional `FLAG_SECURE` for recents/capture |
| Image viewer polish | S/M | HEIC support, bounded byte cache, metadata, rotate, rename/share/delete, higher-resolution grid thumbnails |
| Adaptive two-pane layout | M/L | List-detail on expanded widths, expanded rail/locations sidebar |
| Tags management | S/M | Browse/edit tags outside OCR sheet, filter search by tag |
| Archive browse, extract, create ZIP | M | Reuse existing archive dependency |
| Document reader controls | M | Font size, in-document find, share |

### P2: power features

- Drag and drop on tablets and with a mouse.
- Folder tabs and full dual-pane.
- Batch rename patterns.
- Per-file history from Rewind.
- Hidden-from-library items with a clear security model.
- PDF annotations/highlights.
- Share target destination picker and recent destinations.

## PDF viewer research

Current state: `pdfx 2.8.0` is pinned because newer pdfx builds call a Flutter texture API unavailable in Flutter 3.24.5. Current app renders one page to PNG at 2x and shows prev/next. No text layer, search, outline, links, or password prompt.

Recommended path:

1. Immediate stopgap on `pdfx 2.8.0`: use its continuous-scroll pinch viewer or build a bounded `ListView` of rendered pages with prefetch, JPEG/WebP decoding, page indicator tap for jump, and remembered last page. This removes the page-by-page complaint quickly with no new native library.
2. Engine upgrade to `pdfrx 1.0.101`, the newest version compatible with Dart 3.5.4 / Flutter 3.24.5. It uses PDFium and gives continuous scroll by default, pinch zoom, text selection, search helper, links, outline API, scroll thumbnails, page memory cache, and password provider.
   - Cost: about 4.8 MB across both ABIs, about 53 MB APK.
   - Risk: enables native CMake build, downloads PDFium at build time, and needs NDK available in this environment and CI. Compatible version is from January 2025, so PDFium is older.
   - Orbit must build its own UI for search, outline, thumbnails, night mode, and double-tap zoom. No annotation editor in this version.
3. Alternative: `syncfusion_flutter_pdfviewer 29.1.38` has most features out of the box but requires a commercial or Community License, registration, a frozen April 2025 release, and conflicts with `pdfx` dependencies. Not recommended for an MIT repository unless pdfrx fails its build spike.
4. Not recommended: AGPL MuPDF, AndroidX beta PDF viewer needing minSdk 28 and Kotlin 2.1, PDF.js in WebView (large surface, bridge complexity).

## Video player research

Current state: `video_player 2.9.5` with Media3 1.4.1 inside `video_player_android`. Full-screen custom glass controls with play/pause, seek, mute, and duration. Controls never auto-hide. Pauses on app inactive/paused even when PiP could apply. No track selection API exposed by `video_player`.

Recommended path:

1. Phase 1 on current `video_player` 2.9.5:
   - Speed 0.5x to 2x, fit/crop/16:9/4:3, gesture layer (double-tap side seek, horizontal scrub, vertical brightness/volume, long-press 2x, lock), auto-hide controls, resume position table, buffering and replay states, error detail with token redaction, PiP with `floating 6.0.0`, wakelock, localized labels and 48dp targets.
   - External subtitles via `SubRipCaptionFile` / `WebVTTCaptionFile` can be added if sidecar files are supported.
   - Note: Android 14+ PiP needs manifest flag, `supportsPictureInPicture`, pause exception while in PiP, and a small layout switch.
2. Phase 2 replace `video_player` with a small local `orbit_player` plugin on **Media3 1.8.1**:
   - Media3 1.4.1 is already in the APK; 1.8.1 supports compileSdk 35 and minSdk 21 with Kotlin 1.8-compatible dependencies.
   - Texture-backed ExoPlayer with Orbit controls keeps the loopback server and encryption intact.
   - Adds embedded audio track and subtitle track selection, speed, side-loaded subtitles, cue callbacks, `MediaSessionService` notification, background playback, audio focus, and pause on headphone unplug.
   - Keeps APK growth small and avoids legacy engine risk. Main cost is owning a small Kotlin plugin and testing it on both ABIs.
3. Alternative: pinned `media_kit` (libmpv) gives rich subtitle/audio tracks and legacy containers but adds about 12 MB (APK about 60 MB), requires pinning older plugin versions, and carries LGPL-family obligations and compileSdk drift risk. Use only if broad codec/subtitle coverage is a hard requirement.
4. Skip `chewie` (replaces controls, does not solve tracks), `better_player_plus` (old heavy native stack, no embedded MP4/MKV audio track switching), and casting (cannot reach loopback and would leak decrypted media).
5. Background video and PiP need an Android foreground service with `mediaPlayback` type and generic notification metadata so filenames do not leak. The Dart isolate must stay alive because it owns the loopback server and decryption.

## Proposed release slices

### Milestone A: file manager core

Selection mode and bottom action bar, move/copy/duplicate/cut/paste/batch actions, sort/filter/view persistence, navigation polish, action parity on all surfaces, search scopes/filters/actions, Trash first-class, outbound Share/Open with with plaintext guardrails, PDF continuous scroll, Video controls v1.

### Milestone B: viewers and trust

pdfrx PDF engine with search/text selection/outline/links/password/night, local Media3 video plugin with track selection/background/PiP, audio queue/background, image polish (HEIC, bounded cache, metadata/share), app lock (PIN/biometric, auto-lock, optional screen capture protection).

### Milestone C: organization and power features

Favorites/quick access, storage dashboard, dual-pane/tablet layout, tags management, archive browse/extract/create, document reader controls, batch rename, per-file history, drag and drop, and hidden-from-library items.

## Decisions requested

1. Approve Milestone A first, or Milestone A + B together?
2. PDF engine: pdfrx 1.0.101 recommended, or stopgap pdfx continuous scroll only for now, or Syncfusion with license?
3. Video engine: keep `video_player` for Phase 1 then local Media3 1.8.1 plugin recommended, or switch to pinned media_kit for broader codecs/subtitles?
4. Include app lock/biometric in Milestone B (recommended) or Milestone C?
5. Confirm which P2 items matter: archives, dual-pane, tags manager, per-file history, hidden-from-library.

## Sources

- Material 3 navigation bar, rail, breakpoints, drawer guidelines. `https://m3.material.io/components/navigation-bar/guidelines`, `https://m3.material.io/components/navigation-rail`, `https://m3.material.io/foundations/layout/breakpoints`, `https://m3.material.io/components/navigation-drawer/guidelines`
- Android navigation, predictive back, menus/contextual action mode, sharesheet, drag and drop, PiP. `https://developer.android.com/design/ui/mobile/guides/layout-and-content/layout-and-nav-patterns`, `https://developer.android.com/guide/navigation/custom-back/predictive-back-gesture`, `https://developer.android.com/develop/ui/views/components/menus`, `https://developer.android.com/training/sharing/send`, `https://developer.android.com/develop/ui/views/touch-and-input/drag-drop`, `https://developer.android.com/develop/ui/views/picture-in-picture`
- Samsung My Files support. `https://www.samsung.com/uk/support/mobile-devices/how-to-use-my-files/`, `https://www.samsung.com/us/support/answer/ANS10002531/`
- Files by Google help. `https://support.google.com/files/answer/9848742?hl=en`, `https://support.google.com/files/answer/9765314?hl=en`, `https://support.google.com/files/answer/9765316`
- Apple Files guides. `https://support.apple.com/guide/ipad/files-basics-ipad4aaf0d7f/ipados`, `https://support.apple.com/guide/ipad/organize-files-and-folders-ipadeb120505/ipados`, `https://support.apple.com/guide/ipad/modify-files-and-folders-ipad49b77901/ipados`
- MiXplorer features. `https://mixplorer.com/`
- PDF packages and docs. `https://pub.dev/packages/pdfx`, `https://pub.dev/packages/pdfrx`, `https://github.com/espresso3389/pdfrx`, `https://pub.dev/packages/syncfusion_flutter_pdfviewer`, `https://pub.dev/packages/flutter_pdfview`
- Adobe mobile viewing modes, Apple Books PDF reading, Samsung Notes PDF support. `https://helpx.adobe.com/acrobat/mobile/view-manage-files/viewing-modes.html`, `https://support.apple.com/guide/iphone/read-pdfs-iphab2193d5/ios`, `https://www.samsung.com/us/support/answer/ANS10002404/`
- Video packages and docs. `https://pub.dev/packages/video_player`, `https://pub.dev/packages/media_kit`, `https://pub.dev/packages/media_kit_video`, `https://pub.dev/packages/media_kit_libs_android_video`, `https://pub.dev/packages/fvp`, `https://pub.dev/packages/floating`
- Media3 docs. `https://developer.android.com/jetpack/androidx/releases/media3`, `https://developer.android.com/media/media3/exoplayer/supported-formats`, `https://developer.android.com/media/media3/exoplayer/track-selection`, `https://developer.android.com/media/media3/session/background-playback`
- Player behavior references. `https://github.com/moneytoo/Player`, `https://www.videolan.org/vlc/download-android.html`, `https://play.google.com/store/apps/details?id=com.mxtech.videoplayer.ad`, `https://developer.apple.com/documentation/avkit/avplayerviewcontroller`
