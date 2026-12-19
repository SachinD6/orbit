# Orbit 0.21.0

> Note: this release and 0.20.0 have a release-only `FileProvider.getUriForFile` hang that blocks in-app updates and outbound Share/Open with. Install 0.21.2 manually once; see [0.21.2](RELEASE_NOTES_0.21.2.md).


Orbit becomes a proper file manager and a proper media viewer. Navigate, select, move, copy, share, sort, tag, view PDFs continuously, and play video like a real app, with an optional device-credential lock protecting the vault.

## File manager

- **Real navigation.** Library shows the current folder name in the header, keeps breadcrumbs, remembers per-folder scroll position, restores the last folder, view mode, sort, and filters after relaunch, and adds a wide-screen sidebar with favorites, categories, recent folders, Hidden items, Storage, and Tags.
- **Selection and batch actions.** Long-press any row, grid tile, category item, Recent row, Search result, or Trash item to enter selection mode. Select all, move, copy, duplicate, batch rename (prefix/suffix/numbering), delete with Undo, share, save a copy, details, favorite, hide, compress to ZIP, and purge.
- **Move and copy picker.** Destination folder picker with breadcrumbs, New folder inside the picker, hidden-folder hiding, selected-subtree cycle prevention, and Move here/Copy here. Backend supports moving, deep-copying folders and files, duplicating stored versions and parity shards, and bundle member copies.
- **Sort, filter, view.** Sort by Name, Date, Size, Type, ascending/descending, folders first; filter by type; grid/list toggle; choices persist in encrypted settings.
- **Action parity.** Three-dot action sheet works on Library rows, grid tiles, folder tiles, category items, Recent, Search, Trash, and the Viewer. It includes Rename, Details, Save a copy, Open with, Share, Favorite, Hide, History, archive browse for ZIP, and Delete. Folders in grid view and category rows finally have actions.
- **Outbound Share and Open with.** Android sharesheet and intent resolver through a read-only FileProvider scoped to `orbit-tmp`, with a plaintext warning before decryption, temporary per-URI grants, temp cleanup before the next outbound action and at startup, and streaming decryption to temp files instead of loading whole files into memory. Save a copy and Export all stream too.
- **Trash as a first-class surface.** Rows show size, deleted date, and origin path. Empty Trash, select all, restore/purge individually or in batch; restore resolves name collisions.
- **Search upgrade.** Search persists recent queries, supports Vault/This-folder scope, type/date/size filters, 150 ms debounce, result count hint, folder path, size/date, row actions, selection, and batch actions.
- **Favorites and hidden items.** Favorite folders/files appear on Library home and in the wide sidebar. Hidden items leave Library and Category lists and can be restored from a Hidden items screen.
- **Drag to move.** Folder rows are drop targets and file/folder rows have drag handles that move items into folders.
- **Per-file history.** Viewer and file actions show a timeline of recorded changes for a file or folder.
- **ZIP archives.** Browse archive contents, extract everything into the vault with nested folder creation, and compress selections to a new ZIP. Caps: 512 MiB input, 10,000 entries, 2 GiB expanded, 512 MiB per entry; traversal entries and symlinks skipped.
- **Storage dashboard.** Total live bytes, Trash bytes, file/folder counts, per-category bars, folder breakdown, top 20 largest files, and duplicate groups from the dedup hash.
- **Tags manager.** Browse all tags with counts, search, rename, delete, and open tagged files.

## Viewers

- **PDF continuous viewer with pdfrx 1.0.101.** Replaced the one-page-at-a-time renderer with PDFium continuous scrolling, pinch and double-tap zoom, fit width/page, bounded 48 MB page cache, remembered last page per file, page indicator with jump dialog, previous/next page, in-document search with highlights and result stepping, text selection, outline/bookmarks sheet, internal links, external http/https/mailto links with confirmation, password prompt with retry (never stored or logged), night mode, and friendly error/retry states. Temp PDFs delete on close, retry, error, and startup sweep. APK adds PDFium for both ABIs (about 6.4 MB).
- **Media3 video and audio.** Replaced video_player playback with a native Media3 1.8.1 ExoPlayer texture layer: embedded audio track and subtitle track selection, cue overlay, picture-in-picture, background MediaSessionService with a generic notification, audio focus, noisy-headphone pause, speed 0.5x to 2x, fit modes, double-tap ±10s, horizontal scrub, long-press 2x, volume gesture, touch lock, fullscreen, auto-hiding controls, buffering, replay, resume positions in encrypted SQLCipher, sanitized error details, 200% text, and audio card polish.
- **Images and documents.** Viewer has an overflow action sheet on every file type (rename, details, streamed save, share/open with guard, history, delete), bounded image byte cache, HEIC/HEIF extension handling, rotate, image dimension metadata, and document reader controls with font size and in-document find with highlighted matches and match navigation.

## Security and trust

- **App lock.** Optional device credential/biometric prompt (native `orbit/app_lock` channel) gates the UI on launch and after an auto-lock timeout (immediately, 1 minute, or 5 minutes). Settings shows availability when no phone lock is set. Locked state unmounts the app navigator behind a branded lock screen with retry. Optional **Block screenshots** sets `FLAG_SECURE` for screenshots and the recents preview.
- **Schema v6.** Encrypted SQLCipher additions: favorites, hidden nodes, recent searches, playback positions; tags DAO gains all-tags, rename/delete, and per-node lookup. Vault purge cleans favorites/hidden/playback/OCR/tags; Trash keeps them.
- **Hardening carried forward.** Updater digest/host/size/timeout checks, compaction protecting unseen remote ops, verified import resume and single-part readback, TDLib timeouts/caps, atomic SQLCipher migration, reset clearing TDLib data/key, temp/cache sweeps, Android intent/picker/network hardening, notification redaction, and libsodium `sodium_memzero` wiping all remain.
- **Docs aligned.** Threat model, security policy, and install guide describe app lock, outbound plaintext temp guardrails, PDF/Media3 temp and background behavior, and the local encrypted tags/favorites state.

## Localization and UI

- All new file manager, search, Trash, Storage, Tags, archive, viewer, PDF, media, and app-lock strings are localized in English, Español, and हिन्दी alongside the existing 408 keys.
- New screens follow the flat neutral and liquid-glass design system, dark mode, 48dp targets, haptics, reduced motion, and 200% text behavior.

## Verified

- 741 tests pass, 2 skipped by design; CLI 6 tests pass; `flutter analyze` is clean. New coverage includes file operations and schema v6 migration, library selection/batch/actions/persistence/drag, archive service and screen, storage/tags/trash/search/recent screens, PDF continuous viewer helpers/lifecycle/search/outline/password, Media3 player channel and MediaView integration, image/document viewer actions, app lock gate, ShareService, and localization parity for new keys.
- Android 14 x86_64 emulator debug build. Created a local vault and imported `multipage.pdf`, `ocr-test.png`, `sample.mkv`, and `sample.mp4` through the native picker. Library showed the new sort/filter/view controls, drag handles, and New folder FAB. PDF opened continuously with page 2 visible below page 1; bottom toolbar showed `Page 1 of 3` with prev/next, search, and night controls; searching `page t` highlighted the match, jumped to `Page 2 of 3`, and showed `1 of 2` matches. `sample.mp4` played through Media3 1.8.1 (`ExoPlayerImpl: Init ... [AndroidXMedia3/1.8.1]`, audio focus requested) at `0:01 / 0:12` with speed, captions/tracks, fit Contain, lock, PiP, fullscreen, seek, skip, and mute controls visible.
- Release APK built for arm64-v8a and x86_64, signed with the Orbit release key (`CN=Orbit`), versionCode 23. `libtdjson.so` stays arm64 only; PDFium and Media3 are included. Release APK is 55.3 MB.

## Still open

- Full 1M-node phone benchmark gate and live Telegram Resilient parity channel proof still need a physical device run.
- Live Telegram gaps remain: multi-GB upload, resume after process kill, FloodWait, second-device discovery and restore, background completion on a live account.
- Written Telegram answer on API terms clauses 1.3 and 3.3 (ADR-005).
- Optional open folders readable inside Telegram remains deliberately not shipped because plaintext upload conflicts with the zero-knowledge model and needs terms review.
- Independent third-party security audit (internal audit in docs/SECURITY_AUDIT.md is not a substitute).
- Native PDFium rendering, Media3 codec playback, PiP/background notification, and device credential prompts are host-tested and compile-tested; final emulator/device smoke results are recorded below once run.

## Install

1. Download `Orbit.apk`.
2. Open the file.
3. If Android asks, allow installs from this source.
4. Install and open.

Existing installs update from the in-app banner or Settings > App updates.

Full steps: [docs/INSTALL.md](https://github.com/SachinD6/orbit/blob/main/docs/INSTALL.md)

## Requirements

Android 8 or newer on a 64-bit phone.

## Verify the download

SHA-256 of `Orbit.apk`. `6d0c7020aecfea5fe59a212e9cfa65fade920a238c540909c1025ded0c867dd0`
