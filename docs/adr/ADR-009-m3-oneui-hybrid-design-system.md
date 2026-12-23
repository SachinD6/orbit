# ADR-009 Material 3 x One UI hybrid design system

Status. Accepted for Orbit v4.0.

Context. Orbit is an Android-first encrypted vault where calm readability,
one-handed reach, and reliable contrast across wallpapers matter more than
decorative effects. The app is pinned to Flutter 3.24.5 and Dart 3.5.4 for CI
and native TDLib build reproducibility. Earlier screens mixed ad-hoc radii,
flat borders, Material icons, and inconsistent dialog placement.

Decision. Combine Material 3's color, typography, iconography, and motion
engine with Samsung One UI's reachability ergonomics and focus-block layout.

## Material 3 engine

- Tonal `ColorScheme` seeded from Android 12+ wallpaper colors over the
  `orbit/dynamic_color` `MethodChannel`, falling back to Orbit blue
  (`#0B57D0` light / `#8BB8FF` dark) when disabled or unavailable.
- Deterministic WCAG AA contrast enforcement (`>= 4.5:1`) via HSL lightness
  stepping (`_ensureContrast`) across background, surface, raised surface,
  soft accent, and toast pairs so arbitrary wallpapers never break legibility.
- Bundled static `OrbitSans` (Plus Jakarta Sans `400`/`500`/`600`/`700`, OFL)
  with `Noto Sans Devanagari` and `sans-serif` fallback, plus
  `orbitTabularStyle` for sizes, counts, and timestamps.
- Dual-state `OrbitIcon` family (outlined when unselected, filled when
  selected) tinted via `ColorFilter.mode(tint, BlendMode.srcIn)`. Filled
  glyphs use `fill-rule="evenodd"` compound paths so cutouts remain crisp
  under single-color tinting.
- M3 Emphasized curves (`emphasized`, `emphasizedDecelerate`,
  `emphasizedAccelerate`) and spring descriptions (`springSnappy`,
  `springGentle`) in `OrbitMotion`. Every duration drops to zero when
  `MediaQuery.disableAnimations` is true.
- Core M3 widgets themed once in `orbitTheme`: `NavigationBar`,
  `NavigationRail`, `FilledButton`, `OutlinedButton`, `FilterChip`, `Switch`,
  `Slider`, `AlertDialog`, and modal bottom sheets.

## One UI ergonomics

- Viewing vs Interaction split via binary-snap `OrbitExpandableHeader` and
  `OrbitExpandableHeaderSnap`. Expansion is disabled on screens shorter than
  `580dp`, in landscape orientation, and under reduced motion.
- Quiet `#F3F5F9` light canvas and true-dark `#080808` OLED canvas paired
  with elevated `26dp` focus blocks (`OrbitCard` / `OrbitColors.surfaceRaised`).
- Consistent radius ramp: `26dp` focus blocks (`OrbitRadii.large`), `18dp`
  inner controls (`OrbitRadii.medium`), `12dp` list tiles (`OrbitRadii.tile`),
  `10dp` photo grid tiles (`OrbitRadii.gridTile`), `28dp` sheets and dialogs,
  and `999dp` pills.
- Bottom-anchored `OrbitConfirmDialog` on compact phones (`width < 600dp`),
  sliding up gently with `emphasizedDecelerate`; centered dialog capped at
  `400dp` width on larger screens.
- `13sp` readability floor across body, label, and navigation text (only
  uppercase `SectionHeading` sits at `12sp`).
- Drag-up-for-details photo viewer and scroll-hidden floating selection bar
  (`OrbitScrollVisibility` + `OrbitScrollActivityTracker`).

## Single surface philosophy

- Tonal focus blocks own all persistent chrome, cards, lists, and settings.
- `GlassSurface` is reserved strictly for live-media viewer overlays and
  onboarding accents.
- Zero scrolling backdrop blur anywhere in the app.

## Rejected alternatives

- Pure stock Material 3: top-heavy app bars and weaker dark OLED separation
  reduce one-handed comfort and visual calm in long file lists.
- Pure One UI clone: loses M3 tonal seed roles, standard Android component
  semantics, and cross-platform consistency with wide-screen rail layouts.
- Upgrading Flutter off pinned `3.24.5`: breaks the pinned SDK/CI matrix and
  introduces unnecessary platform churn unrelated to the design system.

Consequences.

- New screens reuse `OrbitCard`, `OrbitMotion`, `OrbitIcon`, and
  `OrbitConfirmDialog` from `app/lib/ui/` without introducing duplicate color
  or feedback helpers.
- Dynamic wallpaper seed tests verify WCAG AA contrast against extreme seed
  colors in both light and dark themes.
- Widget keys and semantics labels remain unchanged across the visual upgrade.
