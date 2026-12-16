# Orbit design system v2

Premium, tactile, fast. CRED-inspired contrast with soft aurora light and deep near-black dark surfaces. One accent gradient for action and progress, content tint for categories only. Low-end phones first: no blur filters, static glows only, bounded image decode, and short finite motion.

## Tokens

Spacing follows a 4 point grid. `space1=4, space2=8, space3=12, space4=16, space6=24, space8=32, space12=48`.

Radii. `rSmall=10, rMedium=16, rLarge=24, rXL=30, rFull=999`. Hero surfaces and dialogs use 32.

Type. Platform variable font. Sizes `label 12, body 14, title 17, headline 26, display 34`. Display and headline use weight 900 with tight tracking. Line heights 1.08 to 1.45. Dynamic type must work to 200 percent.

Colour light. Background `#F2F4FC`. Surface `#E7ECFA`. Surface raised `#FFFFFF`. Hairline `#D9E0F5`. Text primary `#111427`. Text secondary `#5A6280`. Accent `#4F46E5` with white content. Soft accent `#E7E8FF`. Alt accent `#8B5CF6`. Accent edge `#D946EF`. Hero gradient `#DCE6FF` to `#EDE3FF` to `#DDF3FF` with border `#C7D3FF`. Danger `#C81E3A`. Success `#0C875F`. Warning `#9A5B00`.

Colour dark. Background `#070812`. Surface `#111422`. Surface raised `#171C30`. Hairline `#293254`. Text primary `#F4F6FF`. Text secondary `#A6B0CC`. Accent `#9AAAFF` with near-black content. Soft accent `#202A58`. Alt accent `#C4A1FF`. Accent edge `#5EE7F7`. Hero gradient `#111B4D` to `#2B1763` to `#0A2D4D` with border `#39488F`. Danger `#FF7A85`. Success `#5CE6B5`. Warning `#FCD34D`. Settings > Appearance switches System, Light, and Dark and persists the choice in the local database.

Gradients. `accentGradient` runs accent to alt accent to accent edge at `0, 0.58, 1`. `heroGradient` runs start to mid to end with an aurora feel. `cardGradient` is raised surface to a tiny tinted raised surface, about 3.5 percent light and 10 percent dark. All gradients are static paints.

Contrast. Body text meets WCAG AA in both themes. Accent is never the only carrier of meaning. Counts carry labels; state colors carry text.

## Surfaces

Backdrop. `OrbitBackdrop` paints one linear aurora wash and three static radial glows in accent, alt accent, and accent edge tints. No blur filter and no looping animation. Tabs, Recent, Settings, and Transfers use transparent scaffolds so the backdrop shows through.

Cards. `OrbitCard` is a gradient fill with a hairline border and 24 radius. List rows use the same gradient without shadow. Only hero, onboarding logo, loading mark, and primary actions carry glow shadows.

Hero. The Library summary card is one press-scale target with 32 radius, aurora gradient, subtle ringing circles, a filled lock badge, an uppercase eyebrow, the files and folders line, a quiet zero-knowledge line, and a gradient arrow disc. It opens Health.

Category tiles. Five tiles in three columns on phones and five on wide layouts. Each has a tinted surface, tinted border, icon badge, north-east arrow or selected check, large count, and label. Tapping filters the list; tapping the active tile returns to All.

## Components

Buttons. Primary filled, secondary outlined, tertiary text. Height 52. Stadium shape. Primary uses a gradient wrapper in onboarding and solid accent with an accent-tinted shadow elsewhere. Pressed state on cards scales to 0.975 over 110 ms with selection haptic feedback.

List rows. 76 minimum height, 16 outer margin, 12 inner horizontal padding, 48 leading tile, title weight 700, subtitle secondary, kebab menu, optional chevron or north-east arrow. Keys sit on the outer row container so element state survives list changes.

Inputs and chips. Inputs are filled, rounded 20, with an accent focus border. Filter chips are stadium pills with weight 700 labels. Unselected chips sit on raised surface with hairline border; selected chips use accent and on-accent content.

Bottom navigation. Floating translucent gradient capsule with accent-tinted shadow, 30 radius, transparent Material navigation bar, rounded indicator. Wide layouts use a matching glass rail with a gradient lock mark.

Transfers pill and cards. The pill floats above navigation with a gradient border, accent glow, gradient icon badge, and thin progress track. Transfer cards use gradient progress bars from state color toward accent edge, part map, byte counts, live speed and ETA, and icon actions. Opening Transfers slides and fades over the live tab stack.

Empty states. One `OrbitCard` with an aurora halo, gradient icon disc, headline, short body, and up to two actions.

Onboarding. Stacked glass sheets behind a gradient-framed logo, oversized Orbit wordmark, quiet claim pill, gradient Create vault button, outlined Restore vault, and Telegram sign-in as a quiet action. Backdrop carries stronger aurora glows. Welcome copy stays direct.

Loading. `OrbitRoot` paints a branded loading screen on the first frame: gradient lock mark with glow, Orbit wordmark, accent spinner, and "Unlocking your vault".

Motion and haptics. Finite motion only. Press scale 110 ms ease-out-cubic. Onboarding step switch 180 ms fade and 2 percent rise. Transfers overlay 260 ms slide and fade. Haptics: selection click on tabs, category filters, rows, and press targets; medium impact when an import is queued. `MediaQuery.disableAnimations` drops durations to zero and removes scale effects.

## Rules

- No blur filters and no infinite animations. Every animation must settle for tests and low-end devices.
- No loading spinner while browsing. The UI reads only the local database.
- Images use a cached encrypted thumbnail at 256 px decode width and an average-color placeholder while decoding. Other files use tinted type tiles.
- Focus rings stay visible for keyboard use.
- Every icon has a semantic label or a nearby text label.
- Errors say what happened and one next action.
- Keys used by tests stay stable when a widget wrapper changes.

## Screen order

1. Onboarding. Welcome, one-tap vault creation, restore, optional Telegram sign-in. Recovery phrase lives in Settings behind an explicit reveal.
2. Library. Aurora summary card, category tiles with real counts, search bar, breadcrumbs, filters, grid and list.
3. Recent. Files grouped by Today, Yesterday, and Earlier with gradient cards.
4. Viewer. Images, video with range streaming, audio, text, documents, and PDF.
5. Transfers. Active cards with progress, part map, speed, ETA, and actions; completed cards below.
6. Health. One verified ring and honest issues.
7. Settings. Appearance, security, backup rules, data, and about.
8. Design gallery. Every token and component, covered by the light golden test and dark 200 percent test.
