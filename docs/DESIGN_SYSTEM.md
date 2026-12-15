# Orbit design system v1

Calm, tactile, familiar. Light file-manager surface inspired by Files by Google. One blue accent that content type can tint. Low-end phones first: no blur, no heavy shadows, bounded image decode, small bursts of work between frames.

## Tokens

Spacing follows a 4 point grid. `space1=4, space2=8, space3=12, space4=16, space6=24, space8=32, space12=48`.

Radii. `rSmall=10, rMedium=16, rLarge=24, rFull=999`.

Type. Inter variable if bundled, else the platform variable font. Sizes `label 12, body 14, title 16, headline 22, display 28`. Line heights 1.3 to 1.5. Dynamic type must work to 200 percent.

Colour light. Background `#F3F5FC`. Surface `#E9EDF8`. Surface raised `#FFFFFF`. Hairline `#DDE2F0`. Text primary `#131528`. Text secondary `#5A6079`. Accent `#4F46E5` with white content. Soft accent `#E7E7FF`. Alt accent `#8B5CF6`. Hero gradient `#E4E7FF` to `#F2E7FF` with border `#D1D6FF`. Danger `#C81E3A`. Success `#0C875F`. Warning `#9A5B00`.

Colour dark. Background `#0A0C15`. Surface `#151929`. Surface raised `#1C2133`. Hairline `#2B3249`. Text primary `#F2F4FB`. Text secondary `#A7AFC8`. Accent `#9CA8FF` with dark content. Soft accent `#232B55`. Alt accent `#C8B6FF`. Hero gradient `#1B2350` to `#2A2154` with border `#39417A`. Danger `#FF8F86`. Success `#6BE3AE`. Warning `#FCD34D`. Settings > Appearance switches System, Light, and Dark and persists the choice in the local database.

Contrast. Body text meets WCAG AA on both themes. Accent is never the only carrier of meaning.

## Components

Buttons. Primary filled, secondary tonal, tertiary text. Height 48 minimum. Radius medium. Pressed state scales to 0.98 with a spring, no ripple on desktop.

List row. 56 tall minimum, 12 horizontal padding, leading icon 24, title body, subtitle secondary, trailing chevron. Selected state uses a low alpha accent fill.

Chips. Height 32 visual with 48 minimum touch target. Breadcrumb chips and filter chips share the shape.

Sheets. Bottom sheet with radius large on top, drag handle, max height 80 percent. Desktop uses a right side panel instead.

Empty states. One line of plain language, one action. No illustrations that delay loading.

Transfers pill. Sits above the navigation bar, shows a thin progress track and text like `3 of 12 files`. Expands into a sheet.

Motion. Spring based. Selection haptic light, completion haptic distinct. Reduced motion disables shared element transitions and scale effects, keeping instant opacity changes.

## Rules

- No loading spinners for browsing. The UI reads only the local database.
- Images show a blurhash placeholder until decoded.
- Focus rings are visible for keyboard use.
- Every icon has a semantic label or a nearby text label.
- Errors say what happened, what is being done, and one next action.

## Screen order

1. Onboarding. Welcome, one-tap vault creation, restore, optional Telegram sign-in. Recovery phrase lives in Settings behind an explicit reveal.
2. Library. Search bar, encrypted summary card, category tiles with real counts, breadcrumbs, grid and list, filters.
3. Viewer. Images, video with range streaming, text and PDF.
4. Transfers. Part map and queue.
5. Health. One ring and a repair action.
6. Settings. Security, export, backup rules.
7. Design gallery. Every token and component, used by golden tests.

Phase 1 ships a restrained subset. Onboarding and Library only. The gallery comes with Phase 2.
