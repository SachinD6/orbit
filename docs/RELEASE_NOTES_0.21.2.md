# Orbit 0.21.2

Orbit becomes a proper file manager and a proper media viewer. Navigate, select, move, copy, share, sort, tag, view PDFs continuously, and play video like a real app, with an optional device-credential lock protecting the vault.

This patch completes the release-only `FileProvider` fixes for 0.21.1. It keeps the `kxml2` exclusion and adds separate `FileProvider` subclasses for the updater and outbound share authorities. Android keys local content providers by class name, so the two manifest entries sharing `androidx.core.content.FileProvider` in 0.20.0 through 0.21.1 could not both publish; in 0.21.1 outbound Share/Open with failed with "Content provider androidx.core.content.FileProvider already published as com.sachind6.orbit.updates". `UpdateFileProvider` and `OutboundFileProvider` now publish independently.

Upgrade note: because the 0.20.0 and 0.21.0 in-app installers hang in their own broken release builds, anyone on 0.20.0 or 0.21.0 must install 0.21.2 manually once from the APK link. Users on 0.21.1 get 0.21.2 through the in-app updater. Outbound Share/Open with works again in 0.21.2.

## File manager

- Real navigation. Library shows the current folder name in the header, keeps breadcrumbs, remembers per-folder scroll position, restores the last folder, view mode, sort, and filters after relaunch, and adds a wide-screen sidebar with favorites, categories, recent folders, Hidden items, Storage, and Tags.
- Selection and batch actions. Long-press any row, grid tile, category item, Recent row, Search result, or Trash item to enter selection mode. Select all, move, copy, duplicate, batch rename (prefix/suffix/numbering), delete with Undo, share, save a copy, details, favorite, hide, compress to ZIP, and purge.
- Move and copy picker. Destination folder picker with breadcrumbs, New folder inside the picker, hidden-folder hiding, selected-subtree cycle prevention, and Move here/Copy here. Backend supports moving, deep-copying folders and files, duplicating stored versions and parity shards, and bundle member copies.
- Sort, filter, view. Sort by Name, Date, Size, Type, ascending/descending, folders first; filter by type; grid/list toggle; choices persist in encrypted settings.
- Action parity. Three-dot action sheet works on Library rows, grid tiles, folder tiles, category items, Recent, Search, Trash, and the Viewer. It includes Rename, Details, Save a copy, Open with, Share, Favorite, Hide, History, archive browse for ZIP, and Delete. Folders in grid view and category rows finally have actions.
- Outbound Share and Open with. Android sharesheet and intent resolver through a read-only FileProvider scoped to orbit-tmp, with a plaintext warning before decryption, temporary per-URI grants, temp cleanup before the next outbound action and at startup, and streaming decryption to temp files instead of loading whole files into memory. Save a copy and Export all stream too.
- Trash as a first-class surface. Rows show size, deleted date, and origin path. Empty Trash, select all, restore/purge individually or in batch; restore resolves name collisions.
- Search upgrade. Search persists recent queries, supports Vault/This-folder scope, type/date/size filters, 150 ms debounce, result count hint, folder path, size/date, row actions, selection, and batch actions.
- Favorites and hidden items. Favorite folders/files appear on Library home and in the wide sidebar. Hidden items leave Library and Category lists and can be restored from a Hidden items screen.
- Drag to move. Folder rows are drop targets and file/folder rows have drag handles that move items into folders.
- Storage dashboard and tags manager. Storage totals by kind, largest items, and tags management with rename, delete, and counts.
- Per-file history. Rename, move, and modification events recorded per item and shown from the action sheet.
- ZIP archives. Browse ZIP entries, extract selected/all (with size and count caps), create ZIP from selection, and route extracted entries through the vault import path.
- Schema v6. Adds encrypted favorites, hidden nodes, recent searches, and playback positions; migration keeps existing vaults.
- Localization. New file-manager and viewer strings in English, Spanish, and Hindi (276 keys).

## PDF viewer

- Migrated from pdfx to pdfrx 1.0.101 with PDFium: continuous vertical scrolling, pinch and double-tap zoom, next/previous page, page jump, in-document search with highlights and result stepping, text selection, outline, link confirmation, password prompt, night mode, remembered page, and private temp file lifecycle cleaned on close, error, retry, and startup sweep.

## Video, audio, and image viewers

- Migrated from video_player to native Android Media3 1.8.1 ExoPlayer texture playback with `OrbitMedia3Bridge` and `OrbitPlaybackService`: embedded audio/subtitle track selection, subtitle cues, speed, fit modes, gestures, lock, auto-hide controls, fullscreen, buffering/replay, resume positions, sanitized errors, Picture-in-Picture, background audio playback notification, and audio focus.
- Image viewer action sheet, HEIC extension handling, bounded decode cache, rotate, and dimensions. Document reader font-size controls and in-document find.

## App lock

- Optional app lock using Android device credential/biometric prompt through the native `orbit/app_lock` channel, with immediate/1-minute/5-minute auto-lock timeouts and optional Block screenshots (`FLAG_SECURE`). Off by default.

## Verification

- Release APK: 55,337,505 bytes (55.3 MB), versionCode 25, versionName 0.21.2, signed with the Orbit release key (`CN=Orbit`, certificate SHA-256 `16c7f9a8ea21653625cf56ebc8fd95e7b4ce0cb9a63b574cfb44f83164bece23`), arm64-v8a and x86_64. `libtdjson.so` is arm64 only; PDFium and pdfrx are packaged for both ABIs.
- SHA-256 of `Orbit.apk`: 1e810556650b2295b27a1685cd1e011fd8096421653b8d97a05d4f88fae8e4ff.
- Dex check: `androidx.core.content.FileProvider.parsePathStrategy` invokes `org.xmlpull.v1.XmlPullParser` directly like 0.19.0; no synthetic interface and no `kxml2` classes remain in the release dex. Manifest provider names are `.UpdateFileProvider` and `.OutboundFileProvider`.
- Full suite 741 tests pass, 2 skipped by design; CLI 6 tests pass; `flutter analyze` is clean.
- Live in-app updates on Android 14 x86_64 emulator. Public 0.19.0 showed "Orbit 0.21.1 is available", downloaded and verified the APK, walked Android's Install unknown apps screen and auto-resumed to the package installer, and installed versionCode 24 versionName 0.21.1 with the vault intact. After 0.21.2 was published, public 0.21.1 showed "Orbit 0.21.2 is available" and installed 0.21.2 (versionCode 25) through the system installer with the retained permission. The vault reopened with multipage.pdf on Library and Settings > App updates showed v0.21.2 "You're on the latest version". 0.20.0 cannot self-update because its own broken build hangs in `FileProvider.getUriForFile`; 0.20.0 users must install 0.21.2 manually once.
- Outbound Share and Open with on the 0.21.2 release APK. Share opened Android's sharesheet with "Sharing 1 file" multipage.pdf. Open with launched Google PDF viewer for `content://com.sachind6.orbit.outbound/...`. No FileProvider warning, crash, or ANR appeared.

## Fixes

- Release builds exclude `net.sf.kxml:kxml2`, which `integration_test` pulled in and which duplicated Android's `org.xmlpull.v1` classes. With the duplicate present, R8 rewrote `FileProvider`'s `XmlResourceParser` calls to a synthetic interface that ART dispatched incorrectly, spinning the main thread on `android.content.res.XmlBlock$Parser.getAttributeNameResource` and hanging every `FileProvider.getUriForFile` call site: the in-app updater and outbound Share/Open with. The explicit `proguard-android-optimize.txt` override was removed; Flutter's default release rules apply.
- Added `UpdateFileProvider` and `OutboundFileProvider` in `OrbitFileProviders.kt` and pointed the manifest's `${applicationId}.updates` and `${applicationId}.outbound` entries at them. Android's `ActivityThread` keys local providers by class name, so two `FileProvider` authorities using the same class let the updater's authority publish but broke outbound Share/Open with. Manifest tests now assert both distinct subclasses and authorities.
- Added Android 14 NDK/CMake setup to CI for pdfrx and kept `libtdjson.so` arm64-only.
- Tests: 741 pass, 2 skipped by design; CLI 6 tests pass; `flutter analyze` clean.
