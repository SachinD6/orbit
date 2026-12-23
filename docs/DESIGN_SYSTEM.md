# Orbit design system v4.1

Material 3 × Samsung One UI hybrid. Material 3 supplies the tonal color engine, Android 12+ dynamic wallpaper seed support (with Orbit blue fallback), bundled typography, dual-state outlined/filled icons, and emphasized/spring motion curves. One UI supplies calm viewing-versus-interaction ergonomics, sculptural `26dp` focus blocks over a quiet canvas (`#F3F5F9` light, `#080808` true-dark OLED), the `26 / 18 / 12 / 10dp` radius ramp, bottom-anchored compact confirm dialogs, the `13sp` readability floor, drag-up-for-details image inspection, and scroll-hidden selection actions. See [`docs/adr/ADR-009-m3-oneui-hybrid-design-system.md`](adr/ADR-009-m3-oneui-hybrid-design-system.md).

## Tokens

Spacing follows a 4-point grid: `space1=4, space2=8, space3=12, space4=16, space5=20, space6=24, space8=32, space12=48`. Shared values: `OrbitSpacing.page=16`, `row=12`, `section=20`.

Radii (`OrbitRadii`): `small=12`, `tile=12`, `gridTile=10`, `medium=18`, `large=26`, `dialog=28`, `xl=28`, `sheet=28`, `toast=16`, `nav=32`, `full=999`.

Typography (`OrbitSans`): Bundled static **Plus Jakarta Sans** (`400`, `500`, `600`, `700`, OFL) in `app/assets/fonts/` with `Noto Sans Devanagari` / `sans-serif` fallback for Hindi. `displayMedium=36`, `displaySmall=30`, `headlineMedium=24`, `headlineSmall=21`, `titleLarge=19`, `titleMedium=16`, `titleSmall=14.5`, `bodyLarge=16`, `bodyMedium=14.5`, `bodySmall=13`, `labelLarge=14.5`, `labelMedium=13`, `labelSmall=12` (uppercase section labels only). Sizes, counts, clocks, percentages, speeds, and ETAs use `orbitTabularStyle` (`FontFeature.tabularFigures()`). Dynamic text scaling is supported to 200 percent.

Color light (default Orbit blue fallback):
- Canvas `background`: `#F3F5F9`
- Inset `surface`: `#E8EDF5`
- Focus block `surfaceRaised`: `#FFFFFF`
- `hairline`: `#E0E5EE`
- `textPrimary`: `#17191E`, `textSecondary`: `#474D57`
- `accent`: `#0B57D0`, `onAccent`: `#FFFFFF`, `accentSoft`: `#DCE8FD`, `accentAlt`: `#3E82F7`, `accentEdge`: `#7FB0F8`
- `danger`: `#B3261E`, `success`: `#0D6B4B`, `warning`: `#9A4406`
- `toastBackground`: `#1C2026`, `toastForeground`: `#FFFFFF`, `toastAction`: `#8BB8FF`

Color dark (One UI true-dark OLED):
- Canvas `background`: `#080808`
- Inset `surface`: `#15171B`
- Focus block `surfaceRaised`: `#1D2026`
- `hairline`: `#2B2F38`
- `textPrimary`: `#F0F2F5`, `textSecondary`: `#B2B8C2`
- `accent`: `#8BB8FF`, `onAccent`: `#06254D`, `accentSoft`: `#1C2B42`, `accentAlt`: `#6EA5FA`, `accentEdge`: `#8BB8FF`
- `danger`: `#FF7B76`, `success`: `#52D692`, `warning`: `#F7BD52`
- `toastBackground`: `#262A32`, `toastForeground`: `#F0F2F5`, `toastAction`: `#8BB8FF`

Dynamic color: On Android 12+ (API 31+), `MainActivity.kt` exposes `orbit/dynamic_color` returning `android.R.color.system_accent1_500`. `DynamicColorStore` (`dynamic_color_v1`) defaults to `true` and can be toggled in Settings > Appearance. `_derivePalette` tints surfaces lightly while keeping dark canvases deep OLED and steps HSL lightness until every foreground/surface pair, `(onAccent, accent)`, and `(accent, accentSoft)` clears WCAG AA (`>= 4.5:1`), verified in `test/ux_polish_test.dart`.

Category tints (`categoryTint`): tuned for `>= 4.5:1` on `background`, `surface`, and `surfaceRaised` in both light (`#1D4ED8`, `#6D28D9`, `#0C6680`, `#9A4406`, `#475569`) and dark (`#7FB0F8`, `#C4B5FD`, `#67E8F9`, `#F7BD52`, `#A6B4C8`).

## Surfaces & Navigation

- **Single surface philosophy:** Persistent chrome (home cards, settings groups, health cards, transfer cards, floating navigation capsule, search circle, update banner, transfer pill) uses flat elevated tonal focus blocks (`OrbitColors.surfaceRaised` with subtle `hairline` rims). `GlassSurface` (blur clamped to sigma 18) is reserved for live-media viewer overlays and onboarding accents. Zero scrolling backdrop blur.
- **Cold launch:** Android light launch theme uses `#F3F5F9`; night launch theme uses `#080808` (`drawable/`, `drawable-v21/`, `drawable-night/`, `drawable-night-v21/`).
- **Floating shell:** Three-tab capsule (`Library`, `Recent`, `Settings`, `62dp` tall) plus detached circular Search button (`>= 8dp` gap even at `320dp` and 200% text, `0.92` press-scale feedback). Scrollable phone bodies terminate cleanly above the dock with a non-blocking `22dp` bottom-edge fade dissolve (`IgnorePointer`) so content melts smoothly above the levitating chrome without TalkBack or hit-test occlusion. Tab switches use a directional `10dp` horizontal slide + crossfade (`220ms`, `emphasizedDecelerate`). Wide layouts (`>= 720dp`) switch to a `NavigationRail`. Dual-state `OrbitIcon` renders `filled: true` for the active destination and outlined for inactive destinations.
- **Expandable headers:** Top-level scrollable screens (`Recent`, `Settings`) use `OrbitExpandableHeader` + `OrbitExpandableHeaderSnap` for binary-snap viewing areas (automatically compact on heights `< 580dp`, landscape, selection mode, or reduced motion).

## Components & Interactions

- **Icons:** `OrbitIcon` uses `1.85` rounded strokes with 20 dual-state `filled: true` silhouettes using `fill-rule="evenodd"` so single-color `BlendMode.srcIn` tinting preserves interior details.
- **Home (`LibraryScreen`):** Two-tier editorial header (tonal squircle Orbit lockup + health shield + Transfers + `library-more` menu, followed by a clean `46dp` search pill without a hamburger icon), **Vault Storage Dial card** (`home-vault-pulse`) pairing a precision `260°` open-bottom `OrbitStorageDial` (13 subtle radial ticks, rounded glowing category arcs, centered tabular byte total, shield anchor) with colored category dot counts, a `Storage ›` pill, and zero-collision integrated `Import` (`import-fab`) + icon-only `New folder` (`new-folder-fab`) actions (compact horizontal FAB row inside subfolders), editorial `Recent` magazine strip (`146×168`, `22dp` radius, frosted extension micro-pill over images only, bottom gradient scrim with 1-line title, tonal `See all >` pill), compact **jewel-tonal Categories cards** (`22dp` radius, `minHeight: 70`, subtle diagonal tonal wash and `42dp` glowing solid squircle icon when `count > 0`, full unclipped bold title, tabular byte size + micro tonal count pill), sleek `20dp` **Collections** row, unified `Sort | Filter | View` stadium pill capsule, and a lazy grouped One UI file list (`_GroupedRowBorderPainter` outer borders + inset row dividers).
- **Storage (`StorageScreen`):** Shares the `108dp` `OrbitStorageDial` inside its overview focus block alongside live category and folder breakdowns.
- **Timeline grids (`RecentScreen`, `CategoryScreen`):** M3 Expressive **tonal filter pills** (`OrbitFilterTabs`, stadium shape, solid active fill with soft accent shadow), unified top-right `View | Transfers` stadium pill capsule, `OrbitMasonrySliver` natural-aspect packing with `4dp` gutters, `OrbitRadii.gridTile` (`10dp`) tile corners, readable `12sp` `OrbitSans` dark translucent size pill scrims (`orbitTabularStyle`), `Hero` tags (`recent-${id}`, `category-${id}`), and haptic month scrubbing (`OrbitTimelineScroll`).
- **Selection mode:** Inverse tonal `FileSelectionBar` (`OrbitColors.toastBackground`, `OrbitRadii.nav`) paired with `OrbitScrollActivityTracker` + `OrbitScrollVisibility` so the toolbar slides smoothly out of the way while drag-scrolling and springs back on finger-up.
- **Photo viewer (`ViewerScreen`):** Fixed dark chrome (`OrbitViewerColors`), single-rim balanced `GlassSurface` (top-edge vertical sheen; inner hairline overlay only when callers omit `border`), optional `Hero` flight matching active `nodeId`, filmstrip with `6dp` arrow breathing room, downward drag-to-dismiss with `SpringSimulation(OrbitMotion.springSnappy, ...)`, **upward drag-for-details** (damped rubber-band opening `viewer-details-sheet` past `-36dp` or velocity `< -700`, ignored when zoomed), and tabular page indicator (`5 of 19`).
- **Dialogs & feedback:** `OrbitConfirmDialog` anchors at the bottom on compact phones (`< 600dp` width) with an upward slide/fade (`OrbitMotion.emphasizedDecelerate`) and centers on wider layouts (`>= 600dp`, `maxWidth: 400`). Destructive buttons read `Theme.of(context).colorScheme.onError` (`#2C0404` on `#FF7B76` in dark). `OrbitToast` uses `16dp` rounded floating pills without stacking.
- **Settings & Onboarding:** Expandable header, **Vault Status Hero card** (`settings-vault-hero`) opening `StorageScreen`, single-surface M3 Expressive `_SegmentedPills` for Appearance and Language, `Dynamic color` switch (`settings-dynamic-color-toggle`) with a live active-accent swatch dot, and concentric M3 Expressive tonal halo rings framing the `WelcomeStep` emblem (`welcome-logo`).

## Motion (`app/lib/ui/motion.dart`)

- Curves: `emphasized` (`Cubic(0.2, 0.0, 0.0, 1.0)`), `emphasizedDecelerate` (`Cubic(0.05, 0.7, 0.1, 1.0)`), `emphasizedAccelerate` (`Cubic(0.3, 0.0, 0.8, 0.15)`).
- Springs: `springSnappy` (`mass: 1, stiffness: 520, damping: 32`), `springGentle` (`mass: 1, stiffness: 320, damping: 28`).
- Durations: `fast=140ms`, `medium=240ms`, `slow=360ms`; page pushes `260ms` / reverse `200ms`. Every duration collapses to `Duration.zero` under `MediaQuery.disableAnimations`.

## Rules

- Preserve existing widget `Key`s and semantics labels.
- No literal hex colors in feature screens; use `OrbitColors`, `OrbitViewerColors`, `Theme.of(context).colorScheme`, and `categoryTint`.
- No scrolling backdrop blur and no infinite animations.
- Every non-folder row shows a thumbnail when available (`FileTile` / `ThumbnailImage`).
- Destructive actions confirm via `OrbitConfirmDialog`; waiting actions show busy states and ignore double taps.
- Update EN, ES, and HI ARBs together and commit `app/lib/l10n/gen/`.
