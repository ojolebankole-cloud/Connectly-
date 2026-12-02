# CONNECTLY — BRAND IDENTITY & DESIGN SYSTEM

**Milestone:** 2 — Brand Identity & Design System  
**Status:** Implemented as a reusable first-pass system; visual identity and final logo remain provisional.  
**Product line:** One Platform. Endless Possibilities.

## 1. Scope and approval status

This document describes the current implementation in `lib/design_system`. It is the source of truth for design tokens and shared UI primitives.

The speech-bubble mark is a temporary development placeholder requested for this milestone. It is not an approved Connectly logo, trademark, or final application icon. The project deliberately keeps the mark as a small isolated widget and editable SVG source so that a future approved identity can replace it without redesigning the component library. No claim of originality or final brand approval is made.

The current colour direction is also a practical first-pass palette: deep botanical teal, warm mineral neutrals and a restrained amber accent. It is implemented consistently, but remains open to formal brand approval after the logo concept is chosen. Do not interpret the placeholder mark or palette as a locked brand decision.

## 2. Brand principles

Connectly's product identity should communicate human connection, shared experiences, creativity and the value of everyday moments. The interface should feel warm, calm, modern and premium without resembling a specific competing social application.

Principles:

1. Distinctive through restraint, not decorative complexity.
2. Human and expressive, while remaining functional.
3. Clear hierarchy before visual effects.
4. Consistent shared components across the ecosystem.
5. Platform-adaptive layouts rather than identical layouts everywhere.
6. Motion and translucency are progressive enhancements, never prerequisites for usability.

## 3. Temporary mark guidance

Files:

- `lib/design_system/components/connectly_mark.dart` — Flutter vector-drawn placeholder.
- `assets/brand/connectly_placeholder.svg` — editable source artwork for reference.

The mark is a rounded speech bubble with three dots. Use it only in development previews and temporary product chrome. Do not use it in legal, press, store listing, marketing, merchandise or trademark material. Do not call it the final logo. When the brand concept is approved, replace the painter and asset while preserving the `ConnectlyMark` public widget API where practical.

The final identity process must evaluate: originality, recognizability, simplicity, legibility at small sizes, monochrome performance, light/dark backgrounds, platform icon masks and visual distinction from existing products. Approval must be explicit.

## 4. Colour system

All colour values live in `lib/design_system/tokens/app_tokens.dart` and are consumed by `AppTheme`.

| Token | Value | Purpose |
|---|---|---|
| Brand | `#176B67` | Primary action and identity direction |
| Brand deep | `#104E4B` | Deep brand shade for future states |
| Brand soft | `#DCEFEB` | Soft brand container |
| Accent | `#E3A65D` | Warm, limited emphasis |
| Light canvas | `#F5F7F6` | Main light background |
| Light surface | `#FFFFFF` | Cards and elevated surfaces |
| Light alternate surface | `#EBF0EE` | Inputs and subtle panels |
| Light text | `#172321` | Primary text |
| Light muted | `#64736F` | Secondary text |
| Light border | `#DCE4E1` | Dividers and outlines |
| Dark canvas | `#101715` | Main dark background |
| Dark surface | `#19221F` | Cards and elevated surfaces |
| Dark alternate surface | `#222E2A` | Inputs and subtle panels |
| Dark text | `#EAF2EF` | Primary dark-mode text |
| Dark muted | `#A5B5AF` | Secondary dark-mode text |
| Dark border | `#34433E` | Dark dividers and outlines |

Semantic status colours: success `#27865B`, warning `#B87924`, error `#BA4D4D`, information `#397CA8`.

Use semantic `ColorScheme` roles where possible. Do not hardcode these hex values in feature modules. Check contrast for every final production combination, especially small text, disabled controls and translucent surfaces. The palette has not yet undergone a formal external WCAG audit.

## 5. Typography

The current implementation uses Flutter's platform-default Material typography (Roboto on Android and suitable platform fallback elsewhere), avoiding an additional font download or dependency during the zero-budget foundation stage.

| Role | Guidance |
|---|---|
| Display | 800 weight, tight tracking, reserved for major product statements |
| Headline | 700 weight, restrained negative tracking |
| Title | 600–700 weight for section and card hierarchy |
| Body | Regular weight, approximately 1.45–1.5 line height |
| Label | 700 weight for buttons and compact metadata |
| Caption | Material small/body-small styles; do not use for essential long-form content |

Use `Theme.of(context).textTheme` rather than local font-size literals. Allow system text scaling; avoid fixed-height text containers that clip enlarged text.

## 6. Spacing, shape and elevation tokens

`AppTokens` provides a 4/8-based spacing scale: 2, 4, 8, 12, 16, 20, 24, 32, 40 and 48 logical pixels. Standard radii are 8, 12, 16, 20, 24 and 28; pill controls use a fully rounded radius. Prefer 16–24 for major cards and glass panels.

Elevation is intentionally restrained. Standard cards use a border and no Material elevation. Elevated cards add a soft shadow. Do not stack multiple heavy shadows or use elevation to replace hierarchy.

## 7. Liquid Glass language

`GlassSurface` is a reusable translucent surface built with `ClipRRect`, `BackdropFilter` and a tint layer. It exposes blur, opacity, radius, border, padding and enabled controls.

Guidelines:

- Reserve glass for floating navigation, overlays, selected feature panels and moments where background context adds depth.
- Do not use glass behind long blocks of text or every card.
- Keep text on a sufficiently opaque surface.
- Keep blur moderate; standard is 16 logical pixels, subtle is 8 and strong is 24.
- Set `enabled: false` to render a solid-tinted fallback without blur.
- Avoid nesting multiple backdrop filters over large scrolling areas.
- Test on lower-end Android hardware and desktop window resizing before using glass extensively.

The preview uses a restrained glass banner only. The rest of the content remains opaque to preserve contrast and performance.

## 8. Component library

Public components are exported through `lib/design_system/components/connectly_components.dart`.

| Component | Responsibility |
|---|---|
| `ConnectlyMark` | Temporary placeholder mark only |
| `GlassSurface` | Translucent, configurable glass panel with fallback |
| `ConnectlyGradientBackdrop` | Reusable layered gradient and optional overlay |
| `ConnectlyButton` | Primary, secondary, outline and text actions; loading/disabled states |
| `ConnectlyIconButton` | Semantic icon action with selected state |
| `ConnectlyTextField` | Consistent Material form field wrapper |
| `ConnectlyCard` | Standard, subtle and elevated content containers |
| `ConnectlyAvatar` | Initials/image avatar and optional online indicator |
| `ConnectlyBadge` | Brand, neutral and semantic status badge |
| `ConnectlySegmentedControl` | Typed segmented selection |
| `ConnectlyProgress` | Determinate/indeterminate progress with semantics |
| `ConnectlyDivider` | Plain or labelled divider |
| `ConnectlyTooltip` | Consistent tooltip wrapper |
| `ConnectlyEmptyState` | Reusable empty state with optional action |
| `ConnectlyErrorState` | Reusable error state with optional retry |
| `ConnectlyLoading` | Accessible loading indicator |
| `showConnectlyDialog` | Standard confirm/cancel dialog helper |

Prefer these components or Material components themed by `AppTheme` over one-off implementations. Add a shared component only when it has a stable API and at least two credible use cases.

## 9. Navigation and responsive layout

`ConnectlyScaffold` selects navigation from available width:

- Compact: app bar and bottom `NavigationBar`.
- Medium: app bar and bottom navigation (current first-pass policy).
- Expanded (1024 logical pixels and above): `NavigationRail`, desktop title/action bar and content area.

Breakpoints are centralized in `AppTokens`: compact below 600, expanded at 1024 and above. Keep content width at or below 1180 logical pixels where appropriate. Desktop content should use available width thoughtfully rather than stretch text and cards edge-to-edge.

The destinations currently represent Home, Moments, Messages, Communities and Profile as navigation placeholders. Their actual product routes and screens belong to later milestones. Selection in the design preview is not yet connected to product feature routing.

## 10. Animation and interaction

Use `AppTokens.motionFast` (140 ms), `motionStandard` (220 ms) and `motionEmphasis` (320 ms). Standard easing is `easeOutCubic`; enter and exit curves are provided by `ConnectlyMotion`.

`ConnectlyMotion.duration(context, requested)` returns zero when the operating system requests reduced motion (`MediaQuery.disableAnimations`). `fade`, `switcher` and `pageRoute` provide shared fade, content-switch and fade/slide transition patterns. Avoid autoplaying decorative motion. Motion should communicate state changes, spatial relationships or interaction feedback. Keep transitions interruptible and avoid delaying essential actions.

Buttons inherit Material focus, hover, pressed, disabled and keyboard interaction behaviour. Interactive targets should remain approximately 44–48 logical pixels or larger.

## 11. Light and dark themes

`AppTheme.light` and `AppTheme.dark` are the only theme entry points. `ConnectlyThemeColors` provides theme-aware border, muted, canvas and alternate-surface values. `connectlyThemeModeProvider` controls system/light/dark selection through Riverpod. The preview exposes a quick light/dark toggle; production settings persistence is not in scope yet.

Do not implement dark mode by applying opacity to the light theme. Use semantic tokens and theme roles. Glass surfaces must be checked in both themes and should become more opaque when required for legibility.

## 12. Iconography

Use Flutter's Material rounded icon family consistently for this first implementation. Prefer outlined icons for inactive states and filled/rounded variants for selected states. Keep visual size and alignment consistent; use 18–20 px for compact control icons and 22–24 px for navigation. Custom icons should be added only when the Material family cannot express a Connectly-specific concept. Do not mix thin line icons, filled glyphs and emoji as equivalent controls.

## 13. Accessibility

- Supply semantic labels for icon-only controls and images.
- Keep visible labels for important actions; do not rely on colour alone.
- Preserve keyboard focus and hover feedback on desktop.
- Use Material's focus and semantics behaviour as the baseline.
- Support text scaling and avoid fixed text heights.
- Maintain adequate touch targets.
- Honour reduced-motion settings through `ConnectlyMotion`.
- Check contrast after transparency is composited over real backgrounds.
- Add screen-reader traversal tests for each complex feature screen as it is introduced.

This is an implementation baseline, not a claim of completed formal accessibility certification.

## 14. Theme and code architecture

- `tokens/`: raw design constants and breakpoints.
- `theme/`: ThemeData, ThemeExtension, theme mode provider and motion helpers.
- `components/`: shared configurable UI primitives and barrel export.
- `layout/`: responsive application shell and navigation patterns.
- `app/theme/app_theme.dart`: compatibility export retained for the existing app import path.

Feature modules should import the component barrel and token/theme APIs. Feature-specific widgets remain in their feature folder. Do not let the design system import feature modules.

## 15. Dependency and licensing policy

No new package was added for Milestone 2. Flutter Material, Dart `dart:ui` and existing Riverpod are sufficient for the current implementation. This avoids adding maintenance, compatibility and licensing obligations. The placeholder SVG is included as a source asset; it is not rendered by a new SVG package in this milestone.

## 16. Validation record and limitations

Implemented in source:

- Centralized light/dark palettes, typography, spacing, shape, blur and motion tokens.
- Light and dark `ThemeData` and theme-mode provider.
- Glass surface with configurable blur and solid fallback.
- Gradient backdrop with configurable overlay and content padding.
- Reusable button, icon button, text field, card, avatar, badge, dialog, tooltip, divider, segmented control, progress, loading, empty and error primitives.
- Responsive mobile/desktop navigation shell.
- Design-system preview screen.
- Placeholder speech-bubble vector mark and SVG source.
- Widget test updated for the preview.

Not verified in this build environment:

- `flutter pub get`, `dart format`, `flutter analyze` and `flutter test` were not run because the available execution environment does not have Flutter/Dart SDK installed.
- Android, iOS, Windows and macOS native builds were not run.
- Actual platform screenshots, GPU blur performance, screen-reader behaviour and keyboard traversal were not manually tested.
- Formal contrast/WCAG audit and logo approval remain pending.

Run the following from the project root in GitHub Actions or a Flutter-equipped runner:

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
flutter build windows --debug
flutter build ios --no-codesign
flutter build macos --debug
```

Apple builds require macOS/Xcode; Windows desktop builds require Windows/Visual Studio build tools. CI results, not source inspection alone, determine build status.

## 17. How to add a component

1. Confirm the component is generic and reusable rather than feature-specific.
2. Build it from theme roles and `AppTokens`; avoid raw colour literals.
3. Add semantics, keyboard support and a sensible disabled/loading state where relevant.
4. Support light and dark themes.
5. Add widget tests for rendering and interaction.
6. Export it from `connectly_components.dart`.
7. Document its intended use and any limitations.

## 18. Milestone acceptance summary

The reusable Flutter design-system implementation and documentation are present. The temporary bubble mark is explicitly unapproved as requested. Brand/logo approval, SDK-based test execution, platform builds, visual QA and formal accessibility validation remain open gates. Milestone 2 should be treated as **implementation delivered, validation pending**, not as fully verified production-ready design certification.
