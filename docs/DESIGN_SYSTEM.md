# Orbit design system v1

Calm, tactile, premium. Dark first with true black, plus a light theme. One accent that content type can tint.

## Tokens

Spacing follows a 4 point grid. `space1=4, space2=8, space3=12, space4=16, space6=24, space8=32, space12=48`.

Radii. `rSmall=8, rMedium=14, rLarge=20, rFull=999`.

Type. Inter variable if bundled, else the platform variable font. Sizes `label 12, body 14, title 16, headline 22, display 28`. Line heights 1.3 to 1.5. Dynamic type must work to 200 percent.

Colour dark. Background true black `#000000`. Surface `#0B0B0D`. Surface raised `#141418`. Hairline `#1F1F25`. Text primary `#F2F2F5`. Text secondary `#9A9AA5`. Accent `#6C8CFF` with content tints. Danger `#FF6B6B`. Success `#4ADE80`. Warning `#FBBF24`.

Colour light. Background `#FFFFFF`. Surface `#F6F6F8`. Hairline `#E4E4EA`. Text primary `#111114`. Text secondary `#5C5C66`. Accent stays legible on white, `#3D5AFE` for text use.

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

1. Onboarding. Sign in placeholder, vault creation, recovery phrase ceremony.
2. Library. Breadcrumbs, grid and list, filters, multi select.
3. Viewer. Images, video with range streaming, text and PDF.
4. Transfers. Part map and queue.
5. Health. One ring and a repair action.
6. Settings. Security, export, backup rules.
7. Design gallery. Every token and component, used by golden tests.

Phase 1 ships a restrained subset. Onboarding and Library only. The gallery comes with Phase 2.
