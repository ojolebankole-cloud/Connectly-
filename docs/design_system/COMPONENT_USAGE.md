# Component usage quick reference

Import shared primitives from one place:

```dart
import 'package:connectly/design_system/components/connectly_components.dart';
import 'package:connectly/design_system/tokens/app_tokens.dart';
```

## Button

```dart
ConnectlyButton(
  label: 'Continue',
  icon: Icons.arrow_forward_rounded,
  onPressed: handleContinue,
  style: ConnectlyButtonStyle.primary,
)
```

## Glass surface with fallback

```dart
GlassSurface(
  blur: AppTokens.blurSubtle,
  enabled: true, // false disables backdrop blur and retains a tinted surface
  child: const Text('A floating surface'),
)
```

## Card and badge

```dart
ConnectlyCard(
  child: const Row(
    children: <Widget>[
      Expanded(child: Text('Community update')),
      ConnectlyBadge(label: 'New'),
    ],
  ),
)
```

## Avatar

```dart
const ConnectlyAvatar(initials: 'AM', size: 48, isOnline: true)
```

## Theme roles

```dart
final ColorScheme colors = Theme.of(context).colorScheme;
final ConnectlyThemeColors extra =
    Theme.of(context).extension<ConnectlyThemeColors>()!;
```

Use semantic roles (`primary`, `surface`, `onSurface`, `error`, etc.) before reaching for a raw token. Use `AppTokens` for layout metrics, breakpoints and the few brand-specific colours that have no suitable ColorScheme role.
