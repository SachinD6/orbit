# Orbit design system v3.4

Quiet, compact, fast. Google Photos style neutral surfaces in both themes (near-black `#131314` dark, white and `#F0F4F9` light), one calm blue accent for action and selected state, large soft radii, and flat opaque cards. Content stays flat so photos and documents carry the color. Low-end phones first: no scrolling backdrop blur, images decode at bounded sizes, and motion is short and finite.

## Tokens

Spacing follows a 4 point grid. `space1=4, space2=8, space3=12, space4=16, space6=24, space8=32, space12=48`. Shared page and row values: `OrbitSpacing.page=16`, `row=12`, `section=20`.

Radii. `rSmall=12, rMedium=16, rLarge=24, rDialog=28, rXL=28, rSheet=28, rTile=16, rToast=14, rNav=32, rFull=999`. Cards and dialogs use the large 24 to 28 range from Material 3 and Google Photos.

Type. Platform variable font. Sizes `label 11/12, body 12.5/14/15, title 14/16/20, headline 24, display 34`. Headings use weight 700 with tight tracking; row titles use weight 600. Line heights 1.08 to 1.45. Dynamic type must work to 200 percent.

Colour light. Background `#FFFFFF`. Surface `#F0F4F9`. Surface raised `#FFFFFF`. Hairline `#DDE3EA`. Text primary `#1F1F1F`. Text secondary `#444746`. Accent `#0B57D0` with white content. Soft accent `#D3E3FD`. Alt accent `#5B9BF5`. Accent edge `#7FB0F8`. Danger `#B3261E`. Success `#0E7352`. Warning `#A14A07`.

Colour dark. Background `#131314`. Surface `#1E1F20`. Surface raised `#282A2D`. Hairline `#444746`. Text primary `#E3E3E3`. Text secondary `#C4C7C5`. Accent `#A8C7FA` with deep blue content `#0A305F`. Soft accent `#333A45`. Alt accent `#8AB4F8`. Accent edge `#A8C7FA`. Danger `#FF6B6B`. Success `#4CD08A`. Warning `#F5B84B`. Settings > Appearance switches System, Light, and Dark and persists the choice in the local database.

Gradients. `accentGradient` runs accent to alt accent and is kept for progress fills and small accents. `heroGradient` and `cardGradient` stay quiet neutral surfaces. No aurora washes or glow shadows.

Glass tokens. `glassTint` is white in light mode and `#282A2D` in dark mode. `glassBorder` and `glassHighlight` give floating surfaces their rim and sheen. `GlassSurface` still supports blur clamped to sigma 18 for viewer controls and onboarding, but navigation, update banner, scrub preview, and other persistent chrome set `blur: 0` with an opaque raised fill so scrolling never composites a backdrop blur.

Contrast. Every text and semantic color pair on background, surface, and raised surface clears WCAG AA (4.5:1) in both themes, checked by `test/ux_polish_test.dart`. Accent is never the only carrier of meaning. High contrast mode turns glass opaque with a strong contrasting border and no blur.

## Surfaces

Backdrop. `OrbitBackdrop` is one flat background color. No glows, no gradients, no looping animation. Tabs, Recent, Settings, and Transfers use transparent scaffolds so the flat background shows through. Wide layouts center Settings, Health, and Transfers to 720 px.

Cards. `OrbitCard` is a flat raised surface with a 24 radius, a hairline border, and no shadow. List rows sit inside grouped cards with `OrbitRowDivider` separators inset to the row text. Shadows belong only to floating chrome (bottom navigation, rail, transfers pill).

Top bar. At the root the app bar holds a 54 dp pill search field with a menu button on the left and a search action on the right, plus a separate 48 dp circular Transfers button. Tapping the search field opens vault-wide search. Folder and selection modes keep the text title and the overflow menu. Search also opens from the detached circle beside the bottom navigation.

Home sections. The root is a browse surface styled like a clean gallery home: search pill, Recent, Categories, Collections, then root file rows. Recent comes first with a See all action that opens the Recent tab. Its cards are 148 by 210 dp photo tiles at a 24 radius in a horizontal row with leading page padding; each card fills with the encrypted thumbnail, shows a small play badge for videos, and carries the file name as its semantic label. An empty Recent shows one wide placeholder card with the recent empty text. Categories follows with no View all action. Six cards (Images, Videos, Audio, Documents, Apps, Other) sit two per row, and four per row at 552 dp wide or more. Each card is a flat `surface` fill with a 24 radius and a 78 dp minimum height. A 24 dp outline icon tinted by `filterTint` sits at the left, then the semibold label and its total size, with a subtle count trailing when non-zero. Apps counts and sizes `.apk` files only and opens the Other page until Apps gets its own filter; Other still includes those files. Collections closes the home with Favorites and Safe folder cards in the same style. Favourites opens the favourites page. Safe folder shows a coming soon toast. Tapping a category opens that category page. Pinned cards use the outline glyphs from `pinnedCategoryIcon`; other surfaces keep the filled `filterIcon` glyphs.

Inner file pages. Category and Recent share one timeline layout. A scrollable row of text label tabs (All, Images, Videos, Audio, Documents, Other) sits directly under the app bar, with an accent underline matched to the active label width. Sections carry a 20px bold weekday date heading (for example "Sun, 13 Dec") and a check-circle button at the right that selects or deselects the whole section. The default view is an edge-to-edge fixed-column masonry grid (`OrbitMasonrySliver`) with natural per-tile aspect heights clamped to 0.5 to 2.0, 2dp gaps, and no corner radius, using the shared `OrbitPhotoTile`. Each tile keeps its column width and takes its own height, and the next tile lands in the shortest column so no blank bands open under shorter tiles. Tiles show a white size label at the top-right, a play icon at the bottom-left for videos, and a check circle in place of the size label while selecting. A floating month pill on the right edge appears while scrolling and scrubs the timeline when dragged vertically. List mode stays available from the app bar toggle. Date headers pin while scrolling in both grid and list modes. List mode groups rows into inset rounded cards per day with 44dp thumbnails, name, `size · time` metadata, overflow menus, and a floating dark selection pill above the bottom edge.

Liquid glass. `GlassSurface` is a translucent surface with a backdrop blur clamped to sigma 18, a top-left sheen, a thin outer rim, and a subtle inner highlight. `GlassPill` and `GlassIconButton` wrap it for floating controls with a 48dp minimum hit target, selection haptic, and press scale that respects disabled animations. Persistent navigation and banners use the same rim and shadow with `blur: 0` and an opaque raised fill.

## Components

Buttons. Primary filled, secondary outlined, tertiary text. Primary and outlined height 48 with a stadium shape and no elevation or glow shadow. Pressed state on cards scales to 0.975 over 120 ms with selection haptic feedback. Destructive confirmations use a danger-filled button.

Titles and headings. `PageTitle` uses the 34 display style and takes optional `subtitle`, `trailing`, and a circular `onBack` affordance. `SectionHeading` is a quiet uppercase 11 px label in secondary text, aligned to the card edge. Settings expects `APPEARANCE` as its appearance heading.

List rows. Grouped rows use compact 56 to 68 minimum heights, a 44 dp leading `FileTile` or thumbnail, 12 to 16 dp inner horizontal padding, title weight 600, subtitle secondary. Recent groups rows by calendar day in list mode. Settings rows use tinted 40 dp `IconBadge` tiles and inset separators. Keys sit on the row so element state survives list changes.

Thumbnails. `FileTile` renders a `ThumbnailImage` for every non-folder file when a loader is available, falling back to a neutral type tile only when no thumbnail exists. The encrypted thumbnail generator produces 256 px thumbnails for images, video and audio via the Android `MediaMetadataRetriever` bridge, PDF first page via pdfrx, extracted document and ZIP content, and generated covers for other types. The 256 px JPEG preserves aspect, and the grid tile derives its ratio from the JPEG header. Generation is bounded, single-flight per node, negatively cached on failure, and invalidated on rename or version change. Raster sources over 16 MiB and files with no readable content fall back to generated covers.

Inputs and chips. Inputs are filled, rounded 12, with an accent focus border. Search uses a 48 dp rounded 16 field with a focused accent border and icon. Filter chips are stadium pills with weight 600 labels. Unselected chips sit on raised surface with hairline border; selected chips use accent and on-accent content.

Bottom sheets and dialogs. Sheet surfaces are raised with 28 top corners, zero elevation, and a visible 36x4 drag handle. Dialogs use 28 corners, zero elevation, and a hairline border. `OrbitConfirmDialog` is the shared destructive confirmation with a danger-filled confirm button; delete-to-trash, export decrypted, camera folder removal, cancel upload, and trash purge use it.

Video and audio. The player keeps a thin seek row with elapsed and total time and one compact bottom pill: play/pause, mute, speed, tracks, and More. Fit, orientation, background playback, PiP, lock controls, and fullscreen open from More in a dark bottom sheet. Landscape collapses to a single compact row. Gesture HUDs and 10-second skip icons use the same `OrbitIcon` family.

Viewer. Photos and videos use fixed dark chrome from `OrbitViewerColors`: a floating circular back button, a glass capsule of quick actions, and a compact page count chip. Galleries with more than one image show a thumbnail filmstrip with previous and next arrows above a floating five-action pill (favorite, rotate, details, share, delete). Overflow opens as an anchored dark card with dotted separators. Dragging a photo down dismisses the viewer; a short drag springs back, and zoomed photos ignore the gesture. Details and viewer settings open as bottom sheets; viewer settings persist `showFilmstrip`, `autoPlayVideo`, and `loopVideo` under `viewer_preferences_v1`. All viewer and shell chrome icons use the rounded 1.75 stroke `OrbitIcon` family in `app/lib/ui/orbit_icons.dart`. The launcher mark and onboarding logo use the same orbit ring and lock on a deep ink tile.

Toasts. `OrbitToast` is the one fixed floating snackbar helper. It removes the current toast before showing the next so messages never stack, uses 12 dp side and bottom insets plus a 76 dp clearance offset on screens with a bottom bar or media controls, and keeps a 14 radius with zero elevation. Raw `SnackBar` calls are not added in owned screens.

Loading and busy states. `OrbitBusyButton` shows an inline 16 px spinner and disables itself while an async action runs. `OrbitLoadingBlock` covers first loads and `OrbitSkeleton` paints static neutral row placeholders. Import, move, copy, rename, save, export, selection actions, settings saves, lock, recovery, health repair, favorites, hidden, trash, tags, rewind, transfers, viewer actions, PDF, OCR, and update actions all expose a busy state.

Bottom navigation. The navigation bar floats in a flat raised capsule at full pill radius (32 on the 64dp bar) with 16dp side padding, a soft shadow, and a soft accent pill behind the selected destination, matching the Google Photos capsule. Only the selected destination shows a label, and the label sits inside the pill beside its icon. Unselected destinations show the icon only. A separate 64dp circular search button sits 12dp right of the capsule with no overlap, opening vault-wide search. Wide layouts use a matching rail with the same selected-only label rule. The transfers progress pill floats above it. Tab switches use a 180 ms fade and 4 dp rise while each tab stays mounted, with no full-stack opacity wrapper.

Update banner and sheet. An available update shows an app-wide flat raised banner above the current tab with an update badge, version line, Update action, and dismiss icon. Tapping opens a bottom sheet with the version change, plain-text release notes, a thin progress bar during download, and one clear action: Update, Install, or Retry. It fits at 200 percent text and stacks the banner on narrow screens.

Transfers pill and cards. The pill floats above navigation with live progress. Transfer cards are flat with a thin accent progress track, part map, byte counts, live speed and ETA, and icon actions. Opening Transfers slides and fades over the live tab stack.

Empty states. `OrbitEmptyState` uses a soft accent disc, centered headline, short secondary body, and up to two actions. It does not wrap itself in a card, so it sits directly on the page and keeps breathing room at 200 percent text.

Onboarding. Stacked glass sheets behind a solid accent logo mark, oversized Orbit wordmark, quiet claim pill, solid Create vault button, outlined Restore vault, and Telegram sign-in as a quiet text action marked optional, for Telegram backup only. Welcome copy stays direct. The onboarding theme shares the sheet, dialog, snackbar, and radius tokens.

Loading. `OrbitRoot` paints a branded loading screen on the first frame: solid accent lock mark, Orbit wordmark, accent spinner, and "Unlocking your vault".

Motion and haptics. Finite motion only. Page pushes use `OrbitPageTransitionsBuilder`: 260 ms fade and 3.5 percent horizontal slide in, 200 ms reverse, and the page underneath shifts 1.2 percent. `OrbitPageRoute` also drops its duration to zero when animations are disabled. Glass pill press scale 0.94 over 140 ms. Onboarding step switch 220 ms fade and 2.5 percent rise. Transfers overlay 240 ms slide and fade. Tab switch 180 ms fade and rise. Health ring draws in over 480 ms. Media controls fade in and out over short durations with a scoped `ValueNotifier` so playback ticks do not rebuild the whole player. Haptics: selection click on tabs, category filters, rows, press targets, search clear, and primary actions; medium impact when an import is queued. `MediaQuery.disableAnimations` drops durations to zero and removes scale effects.

## Rules

- No backdrop blur on scrolling chrome. Blur is limited to small floating viewer and onboarding surfaces, clamped to sigma 18. No full-screen blur, no infinite animations. Every animation must settle for tests and low-end devices.
- No loading spinner while browsing. The UI reads only the local database; skeletons and busy spinners appear only while an explicit action or first load is pending.
- Every non-folder file row uses `FileTile` with an encrypted thumbnail when available, including video, audio, PDF, documents, archives, and unknown files. Swipe image galleries remain image-only.
- Recent and Search pass image rows to the viewer as `GalleryEntry` data with the tapped index so swiping stays in sync.
- Destructive actions confirm first. Actions with wait time show a busy state and prevent double taps.
- Document previews sniff magic bytes, handle DOCX, XLSX, PPTX, ODT, ODS, ODP, RTF, EPUB, SVG, PDF, and text, and use a real OLE2/CFB reader plus PowerPoint record parser for legacy DOC, PPT, and best-effort XLS recovery.
- Focus rings stay visible for keyboard use.
- Every icon has a semantic label or a nearby text label.
- Errors say what happened and one next action.
- Keys used by tests stay stable when a widget wrapper changes.

## Screen order

1. Onboarding. Welcome, one-tap vault creation, restore, optional Telegram sign-in. After sign-in the restore step offers creating a new vault as a secondary button. Recovery phrase lives in Settings behind an explicit reveal.
2. Library. At the root the app bar holds the search pill with the library options menu and the Transfers circle, and search opens from either the pill or the bottom navigation circle. Content starts with the Recent photo cards, then the six Categories cards with real counts and sizes, then Collections, then the file list. The sections render even with zero files.
3. Recent and category pages. Label tabs under the app bar, weekday date headings with a section select button, a full-bleed fixed-column grid with natural aspect heights by default with a list toggle, and a floating month pill that scrubs the timeline while scrolling. List mode keeps grouped rows in raised cards on Recent and plain rows on category pages.
4. Viewer. Images, video with range streaming, audio, text, documents, and PDF.
5. Transfers. Active cards with progress, part map, speed, ETA, and actions; completed cards below.
6. Health. One animated verified ring, inset count rows, and honest issues.
7. Settings. Appearance, security, backup rules, data, and about, including App updates with current version and status.
8. Design gallery. Every token and component, including grouped rows, large title, glass surfaces, and empty state, covered by the light golden test and dark 200 percent test.
