# Orbit UX research

Research pass for the polish work on the shell, Recent, Search, Settings, Health, Transfers, and onboarding. The goal was to borrow the calm, dense-by-default feel of iOS and One UI without copying platform chrome.

## What the patterns say

- **Inset grouped lists and large titles.** iOS Settings and lists use rounded inset cards, a short header above the card, separators that start at the text, and one clear trailing accessory. Large titles anchor a root screen and get quieter as content scrolls. (Apple HIG Collections; iOS 15 table view refresh, MacStories)
- **Photo libraries lead with content.** iOS 18 Photos collapsed tabs into one scrolling library with the grid first, date/collection sections below, and a compact preview with toolbar controls. Tap targets stay large and thumbnails carry the weight. (Apple Newsroom; MacStories; LukeW)
- **Focus blocks and reachable controls.** One UI divides the screen into a viewing area with generous margins and an interaction area near the thumb. Cards use large radii (20 to 26 dp), grouped lists for settings, and bottom sheets or dialogs that slide up to the hand. (Samsung One UI design guidelines; Samsung Developer base layout)
- **Sheets need a clear handle and exit.** iOS sheets show a grabber when resize or drag is not obvious, support swipe to dismiss, and keep one visual corner radius across stacked sheets. (Apple HIG Sheets; WWDC21 sheets)
- **Motion is short and purposeful.** Material 3 uses emphasized decelerate curves for entering surfaces and keeps utility transitions around 200 to 400 ms. Fade-through is the recommended pattern for switching unrelated destinations such as bottom navigation tabs. One UI keeps motion between 100 and 500 ms. (Material Design 3 easing and duration; MDC motion docs; Samsung One UI motion)
- **Typography and empty states.** System text styles scale with dynamic type, hierarchy comes from weight and size rather than color alone, and empty states explain the next action instead of showing blank space. (Apple HIG; iOS typography references)
- **Haptics confirm meaning.** Selection ticks belong on choices, tabs, and press targets; success or warning feedback is reserved for outcomes. Constant vibration trains people to turn it off. (Apple HIG sensory feedback guidance; One UI feedback guidance)

## What Orbit applied

- **Theme and motion.** Added `OrbitPageTransitionsBuilder` with a 260 ms fade and small horizontal slide, 200 ms reverse, and zero-duration `OrbitPageRoute` when `MediaQuery.disableAnimations` is on. Added a 180 ms tab fade with reduced-motion bypass. Refined text weights (700 headings, 600 row titles), dialog radius 24, bottom sheet radius 28 with a 36x4 grabber and zero elevation, and floating snackbars with a 16 radius. (See `app/lib/ui/theme.dart` and `app/lib/app_shell.dart`.)
- **Palette contrast.** Tuned light secondary text, accent, danger, success, and warning colors, and switched dark `onAccent` to a deep navy so text on the brighter dark accent clears WCAG AA. Added `ux_polish_test.dart` contrast checks for every text pair on background, surface, and raised surface. (See `app/lib/ui/tokens.dart`.)
- **Cards and rows.** Card radius moved to 22 with a hairline border, `OrbitRowDivider` insets separators to the row text, `IconBadge` uses a soft tinted tile, and `SectionHeading` is a quiet uppercase label without a trailing rule.
- **Titles and empty states.** `PageTitle` now accepts optional `trailing`, `onBack`, and `subtitle`. `OrbitEmptyState` uses a soft accent disc with centered typography and one or two actions, without wrapping itself in a card.
- **Glass surfaces.** `GlassSurface` got a crisper inner highlight and rim, with the same blur cap and high-contrast fallback. Pills and icon buttons add a selection haptic and a 0.94 press scale.
- **Shell.** The floating bottom bar and wide navigation rail use the glass surface, a two-layer soft shadow, and the selected pill tint from the theme. Tabs keep their mounted state while a short fade masks the swap.
- **Recent.** Rows sit in a grouped inset card per day with a count beside the heading, 52 dp thumbnails, and compact timetable text. Opening an image passes the image rows as `GalleryEntry` data plus `initialIndex` to `ViewerScreen`.
- **Search.** The field has a focus ring, the clear action has haptic feedback, results are inset cards with thumbnails for images, and opening an image passes the image results as the viewer gallery.
- **Settings, Health, Transfers.** Content is centered to 720 px on wide layouts, sections use inset dividers, the health ring animates in unless motion is disabled, and navigation uses `OrbitPageRoute`. All existing keys, labels, and App updates behavior are unchanged.
- **Onboarding.** The onboarding theme now shares sheet, dialog, and snackbar treatment; steps use a 220 ms fade and rise; wordmark and card radii match the updated type and radius scale.

## Premium pass research (2026-12)

Sources: Material Design 3 spacing and grids (m3.material.io), Android adaptive layout guidance (developer.android.com), phone-number input pattern research (UX Patterns for Developers, Incode, SAP design system), and mobile onboarding UX studies.

- **Spacing rhythm.** Material 3 spaces on an 8 dp scale (4 dp for small elements like icons) with 16 dp window margins on compact screens. Consistent spacing between related elements creates rhythm; spacing inside a group should be tighter than spacing between groups. A denser layout feels focused and serious; generous space is reserved to frame the one focal element or primary action, not dumped at the bottom of the screen.
- **Thumb zone.** On compact screens, primary actions belong near the bottom, close to the content they submit. Onboarding screens should distribute space so the brand block sits high-center and the action group anchors to the bottom instead of leaving a dead void below the buttons.
- **Phone entry.** A premium phone step always pair a searchable country-code selector (name or dial code search, sensible default such as +91 for India-first users) with a numeric keypad, accepts pasted international numbers starting with +, strips a national trunk zero when prefixing, and validates with instant, specific feedback. The submit button shows a busy state immediately; silent no-op taps read as broken.
- **OTP steps.** Show progress while waiting, keep the entered number visible, offer resend, and never clear input on error without saying why.
- **Micro-interactions.** Short emphasized transitions (180 to 260 ms), press scale on cards, selection haptics on choices, and busy spinners inside the tapped button only. Motion must settle and respect reduced-motion settings.
- **Density.** Cards group related rows with hairline borders and soft tinted icon badges; identical elements keep identical sizes so the eye scans rhythm, not noise. Empty space inside tiles reads as unfinished, so tile height should hug badge, label, and count.

## What was deferred

- A true iOS Photos style Recents grid with zoom levels and pinch to change density. Orbit needs mixed file types and filenames in the same list, so the grouped row list stays. Fixed-column natural aspect tiles have shipped. Justified variable-width rows remain deferred.
- A unified single-scroll Library and Photos style collections. The tab shell and library navigation are shared with other screens and remain as designed.
- Custom sheet detents and a tappable grabber. The theme sets the visual grabber; sheets still use the default single detent.
- Context menus and swipe actions on rows.
- Motion redesign for viewer zoom and media controls, handled by the viewer work in parallel.
