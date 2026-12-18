# Orbit design system v3

Quiet, tactile, fast. Flat neutral surfaces on a gray background, one blue accent for action and selected state, and liquid glass only on small floating controls. Content stays flat so photos and documents carry the color. Low-end phones first: blur is confined to floating chrome, images decode at bounded sizes, and motion is short and finite.

## Tokens

Spacing follows a 4 point grid. `space1=4, space2=8, space3=12, space4=16, space6=24, space8=32, space12=48`.

Radii. `rSmall=10, rMedium=14, rLarge=20, rXL=26, rFull=999`.

Type. Platform variable font. Sizes `label 12, body 14, title 17, headline 26, display 34`. Display and headline use weight 800 with tight tracking. Line heights 1.08 to 1.45. Dynamic type must work to 200 percent.

Colour light. Background `#F3F4F6`. Surface `#EAECF0`. Surface raised `#FFFFFF`. Hairline `#DDE1E8`. Text primary `#14171C`. Text secondary `#667085`. Accent `#2563EB` with white content. Soft accent `#E6EEFF`. Alt accent `#3B82F6`. Accent edge `#60A5FA`. Danger `#DC2626`. Success `#12805C`. Warning `#B45309`.

Colour dark. Background `#111317`. Surface `#1A1D22`. Surface raised `#20242A`. Hairline `#2C313A`. Text primary `#F3F5F8`. Text secondary `#9AA3B2`. Accent `#4C8DFF` with white content. Soft accent `#1B2C4B`. Alt accent `#6AA5FF`. Accent edge `#8BB8FF`. Danger `#FF6B6B`. Success `#4CD08A`. Warning `#F5B84B`. Settings > Appearance switches System, Light, and Dark and persists the choice in the local database.

Gradients. `accentGradient` runs accent to alt accent and is kept for progress fills and small accents. `heroGradient` and `cardGradient` are flat: hero panels and cards paint a single raised surface color. No aurora washes or glow shadows.

Glass tokens. `glassTint` is white in light mode and `#171A20` in dark mode. `glassBorder` and `glassHighlight` give floating surfaces their rim and top-left sheen.

Contrast. Body text meets WCAG AA in both themes. Accent is never the only carrier of meaning. Counts carry labels; state colors carry text. High contrast mode turns glass opaque with a strong contrasting border and no blur.

## Surfaces

Backdrop. `OrbitBackdrop` is one flat background color. No glows, no gradients, no looping animation. Tabs, Recent, Settings, and Transfers use transparent scaffolds so the flat background shows through.

Cards. `OrbitCard` is a flat raised surface with a hairline border and 20 radius, no shadow. List rows use the same flat fill. Shadows belong only to floating glass chrome (bottom navigation, transfers pill).

Hero. The Library summary card is one press-scale target on a flat raised surface with a hairline border, a solid accent lock badge, the files and folders line, and a quiet zero-knowledge line. It opens Health.

Category tiles. Five tiles in three columns on phones and five on wide layouts. Each has a flat surface tile, an icon badge, a large count, and a label. File type tiles are neutral gray with a secondary icon; folders keep the accent icon. Tapping a tile filters the list; tapping the active tile returns to All.

Liquid glass. `GlassSurface` is a translucent surface with a backdrop blur clamped to sigma 18, a top-left sheen, and a thin rim. `GlassPill` and `GlassIconButton` wrap it for floating controls with a 48dp minimum hit target and press scale that respects disabled animations. Glass is for chrome that floats over content: bottom navigation capsule, transfers pill, viewer controls, onboarding sheets. Content cards stay flat and opaque.

## Components

Buttons. Primary filled, secondary outlined, tertiary text. Height 52. Stadium shape. Solid accent fill with no elevation or glow shadow. Pressed state on cards scales to 0.975 over 110 ms with selection haptic feedback.

List rows. 76 minimum height, 16 outer margin, 12 inner horizontal padding, 48 leading tile, title weight 700, subtitle secondary, kebab menu, optional chevron or north-east arrow. Keys sit on the outer row container so element state survives list changes.

Inputs and chips. Inputs are filled, rounded 14, with an accent focus border. Filter chips are stadium pills with weight 600 labels. Unselected chips sit on raised surface with hairline border; selected chips use accent and on-accent content.

Bottom navigation. The navigation bar floats in a `GlassSurface` capsule with 26 radius, 16 side padding, and a soft shadow. Wide layouts use a matching glass rail. The transfers progress pill floats above it in the same glass.

Update banner and sheet. An available update shows an app-wide glass banner above the current tab with an update badge, version line, Update action, and dismiss icon. Tapping opens a bottom sheet with the version change, plain-text release notes, a thin progress bar during download, and one clear action: Update, Install, or Retry. It fits at 200 percent text and stacks the banner on narrow screens.

Transfers pill and cards. The pill floats above navigation with live progress. Transfer cards are flat with a thin accent progress track, part map, byte counts, live speed and ETA, and icon actions. Opening Transfers slides and fades over the live tab stack.

Empty states. One flat card with a neutral icon tile, headline, short body, and up to two actions.

Onboarding. Stacked glass sheets behind a solid accent logo mark, oversized Orbit wordmark, quiet claim pill, solid Create vault button, outlined Restore vault, and Telegram sign-in as a quiet action. Welcome copy stays direct.

Loading. `OrbitRoot` paints a branded loading screen on the first frame: solid accent lock mark, Orbit wordmark, accent spinner, and "Unlocking your vault".

Motion and haptics. Finite motion only. Press scale 110 ms ease-out-cubic. Glass pill press scale 120 ms. Onboarding step switch 180 ms fade and 2 percent rise. Transfers overlay 260 ms slide and fade. Haptics: selection click on tabs, category filters, rows, and press targets; medium impact when an import is queued. `MediaQuery.disableAnimations` drops durations to zero and removes scale effects.

## Rules

- Blur only on small floating glass surfaces, clamped to sigma 18. No full-screen blur, no infinite animations. Every animation must settle for tests and low-end devices.
- No loading spinner while browsing. The UI reads only the local database.
- Images use a cached encrypted thumbnail at 256 px decode width and an average-color placeholder while decoding. Other files use neutral type tiles.
- Focus rings stay visible for keyboard use.
- Every icon has a semantic label or a nearby text label.
- Errors say what happened and one next action.
- Keys used by tests stay stable when a widget wrapper changes.

## Screen order

1. Onboarding. Welcome, one-tap vault creation, restore, optional Telegram sign-in. Recovery phrase lives in Settings behind an explicit reveal.
2. Library. Flat summary card, category tiles with real counts, search bar, breadcrumbs, filters, grid and list.
3. Recent. Files grouped by Today, Yesterday, and Earlier with flat cards.
4. Viewer. Images, video with range streaming, audio, text, documents, and PDF.
5. Transfers. Active cards with progress, part map, speed, ETA, and actions; completed cards below.
6. Health. One verified ring and honest issues.
7. Settings. Appearance, security, backup rules, data, and about, including App updates with current version and status.
8. Design gallery. Every token and component, including the liquid glass surfaces, covered by the light golden test and dark 200 percent test.
