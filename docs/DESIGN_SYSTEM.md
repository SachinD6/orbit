# Orbit design system v3.1

Quiet, tactile, fast. Flat neutral surfaces on a gray background, one blue accent for action and selected state, and liquid glass only on small floating controls. Content stays flat so photos and documents carry the color. Low-end phones first: blur is confined to floating chrome, images decode at bounded sizes, and motion is short and finite.

## Tokens

Spacing follows a 4 point grid. `space1=4, space2=8, space3=12, space4=16, space6=24, space8=32, space12=48`.

Radii. `rSmall=10, rMedium=14, rLarge=22, rDialog=24, rXL=26, rSheet=28, rFull=999`.

Type. Platform variable font. Sizes `label 11/12, body 12.5/14/15, title 14/16/20, headline 24, display 34`. Headings use weight 700 with tight tracking; row titles use weight 600. Line heights 1.08 to 1.45. Dynamic type must work to 200 percent.

Colour light. Background `#F3F4F6`. Surface `#EAECF0`. Surface raised `#FFFFFF`. Hairline `#D8DDE5`. Text primary `#14171C`. Text secondary `#5F6B7B`. Accent `#1F5AE0` with white content. Soft accent `#E6EEFF`. Alt accent `#3B82F6`. Accent edge `#60A5FA`. Danger `#C81E1E`. Success `#0E7352`. Warning `#A14A07`.

Colour dark. Background `#111317`. Surface `#1A1D22`. Surface raised `#20242A`. Hairline `#2C313A`. Text primary `#F3F5F8`. Text secondary `#9AA3B2`. Accent `#4C8DFF` with deep navy content `#0A1220`. Soft accent `#16243D`. Alt accent `#6AA5FF`. Accent edge `#8BB8FF`. Danger `#FF6B6B`. Success `#4CD08A`. Warning `#F5B84B`. Settings > Appearance switches System, Light, and Dark and persists the choice in the local database.

Gradients. `accentGradient` runs accent to alt accent and is kept for progress fills and small accents. `heroGradient` and `cardGradient` are flat: hero panels and cards paint a single raised surface color. No aurora washes or glow shadows.

Glass tokens. `glassTint` is white in light mode and `#171A20` in dark mode. `glassBorder` and `glassHighlight` give floating surfaces their rim and top-left sheen.

Contrast. Every text and semantic color pair on background, surface, and raised surface clears WCAG AA (4.5:1) in both themes, checked by `test/ux_polish_test.dart`. Accent is never the only carrier of meaning. High contrast mode turns glass opaque with a strong contrasting border and no blur.

## Surfaces

Backdrop. `OrbitBackdrop` is one flat background color. No glows, no gradients, no looping animation. Tabs, Recent, Settings, and Transfers use transparent scaffolds so the flat background shows through. Wide layouts center Settings, Health, and Transfers to 720 px.

Cards. `OrbitCard` is a flat raised surface with a hairline border and 22 radius, no shadow. List rows sit inside grouped cards with `OrbitRowDivider` separators inset to the row text. Shadows belong only to floating glass chrome (bottom navigation, rail, transfers control).

Hero. The Library summary card is one press-scale target on a flat raised surface with a hairline border, a solid accent lock badge, the files and folders line, and a quiet zero-knowledge line. It opens Health.

Category tiles. Five tiles in three columns on phones and five on wide layouts. Each has a flat surface tile, an icon badge, a large count, and a label. File type tiles are neutral gray with a secondary icon; folders keep the accent icon. Tapping a tile filters the list; tapping the active tile returns to All.

Liquid glass. `GlassSurface` is a translucent surface with a backdrop blur clamped to sigma 18, a top-left sheen, a thin outer rim, and a subtle inner highlight. `GlassPill` and `GlassIconButton` wrap it for floating controls with a 48dp minimum hit target, selection haptic, and press scale that respects disabled animations. Glass is for chrome that floats over content: bottom navigation capsule, rail, transfers pill, viewer controls, onboarding sheets. Content cards stay flat and opaque.

## Components

Buttons. Primary filled, secondary outlined, tertiary text. Height 52. Stadium shape. Solid accent fill with no elevation or glow shadow. Pressed state on cards scales to 0.975 over 120 ms with selection haptic feedback.

Titles and headings. `PageTitle` uses the 34 display style and takes optional `subtitle`, `trailing`, and a circular `onBack` affordance. `SectionHeading` is a quiet uppercase 11 px label in secondary text, aligned to the card edge. Settings expects `APPEARANCE` as its appearance heading.

List rows. Grouped rows use 70 to 76 minimum height, 52 dp leading tile or thumbnail, 14 dp inner horizontal padding, title weight 600, subtitle secondary. Recent groups rows by Today, Yesterday, and Earlier with a count beside each heading. Settings rows use tinted 40 dp `IconBadge` tiles and inset separators at 68 px. Keys sit on the row so element state survives list changes.

Inputs and chips. Inputs are filled, rounded 14, with an accent focus border. Search uses a 48 dp rounded 16 field with a focused accent border and icon. Filter chips are stadium pills with weight 600 labels. Unselected chips sit on raised surface with hairline border; selected chips use accent and on-accent content.

Bottom sheets and dialogs. Sheet surfaces are raised with 28 top corners, zero elevation, and a visible 36x4 drag handle. Dialogs use 24 corners, zero elevation, and a hairline border. Snackbars float with a 16 radius, zero elevation, and 16 dp side and bottom insets.

Bottom navigation. The navigation bar floats in a `GlassSurface` capsule with 26 radius, 16 side padding, a two-layer soft shadow, and a soft accent pill behind the selected destination. Wide layouts use a matching glass rail. The transfers progress pill floats above it in the same glass. Tab switches use a 180 ms fade and 6 dp rise while each tab stays mounted.

Update banner and sheet. An available update shows an app-wide glass banner above the current tab with an update badge, version line, Update action, and dismiss icon. Tapping opens a bottom sheet with the version change, plain-text release notes, a thin progress bar during download, and one clear action: Update, Install, or Retry. It fits at 200 percent text and stacks the banner on narrow screens.

Transfers pill and cards. The pill floats above navigation with live progress. Transfer cards are flat with a thin accent progress track, part map, byte counts, live speed and ETA, and icon actions. Opening Transfers slides and fades over the live tab stack.

Empty states. `OrbitEmptyState` uses a soft accent disc, centered headline, short secondary body, and up to two actions. It does not wrap itself in a card, so it sits directly on the page and keeps breathing room at 200 percent text.

Onboarding. Stacked glass sheets behind a solid accent logo mark, oversized Orbit wordmark, quiet claim pill, solid Create vault button, outlined Restore vault, and Telegram sign-in as a quiet action. Welcome copy stays direct. The onboarding theme shares the sheet, dialog, snackbar, and radius tokens.

Loading. `OrbitRoot` paints a branded loading screen on the first frame: solid accent lock mark, Orbit wordmark, accent spinner, and "Unlocking your vault".

Motion and haptics. Finite motion only. Page pushes use `OrbitPageTransitionsBuilder`: 260 ms fade and 3.5 percent horizontal slide in, 200 ms reverse, and the page underneath shifts 1.2 percent. `OrbitPageRoute` also drops its duration to zero when animations are disabled. Glass pill press scale 0.94 over 140 ms. Onboarding step switch 220 ms fade and 2.5 percent rise. Transfers overlay 240 ms slide and fade. Tab switch 180 ms fade and rise. Health ring draws in over 480 ms. Haptics: selection click on tabs, category filters, rows, press targets, search clear, and primary actions; medium impact when an import is queued. `MediaQuery.disableAnimations` drops durations to zero and removes scale effects.

## Rules

- Blur only on small floating glass surfaces, clamped to sigma 18. No full-screen blur, no infinite animations. Every animation must settle for tests and low-end devices.
- No loading spinner while browsing. The UI reads only the local database.
- Images use a cached encrypted thumbnail at 256 px decode width and an average-color placeholder while decoding. Other files use neutral type tiles.
- Recent and Search pass image rows to the viewer as `GalleryEntry` data with the tapped index so swiping stays in sync.
- Focus rings stay visible for keyboard use.
- Every icon has a semantic label or a nearby text label.
- Errors say what happened and one next action.
- Keys used by tests stay stable when a widget wrapper changes.

## Screen order

1. Onboarding. Welcome, one-tap vault creation, restore, optional Telegram sign-in. Recovery phrase lives in Settings behind an explicit reveal.
2. Library. Flat summary card, category tiles with real counts, search bar, breadcrumbs, filters, grid and list.
3. Recent. Files grouped by Today, Yesterday, and Earlier inside inset cards with thumbnails and a count per group.
4. Viewer. Images, video with range streaming, audio, text, documents, and PDF.
5. Transfers. Active cards with progress, part map, speed, ETA, and actions; completed cards below.
6. Health. One animated verified ring, inset count rows, and honest issues.
7. Settings. Appearance, security, backup rules, data, and about, including App updates with current version and status.
8. Design gallery. Every token and component, including grouped rows, large title, liquid glass surfaces, and empty state, covered by the light golden test and dark 200 percent test.
