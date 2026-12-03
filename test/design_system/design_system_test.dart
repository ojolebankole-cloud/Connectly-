import 'package:connectly/design_system/components/connectly_components.dart';
import 'package:connectly/design_system/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('light and dark themes expose the Connectly token extension', () {
    expect(AppTheme.light.brightness, Brightness.light);
    expect(AppTheme.dark.brightness, Brightness.dark);
    expect(AppTheme.light.extension<ConnectlyThemeColors>(), isNotNull);
    expect(AppTheme.dark.extension<ConnectlyThemeColors>(), isNotNull);
  });

  testWidgets('shared components render with semantics in both themes', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    try {
      for (final ThemeData theme in <ThemeData>[AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              const ConnectlyMark(),
              const ConnectlyBadge(label: 'Preview'),
              ConnectlyButton(label: 'Continue', onPressed: () {}),
              const ConnectlyAvatar(initials: 'AM', semanticLabel: 'Amara avatar'),
              const GlassSurface(child: Text('Glass content'), enabled: false),
            ]),
          ),
        ));
        expect(find.text('Continue'), findsOneWidget);
        expect(find.text('Glass content'), findsOneWidget);
        expect(find.bySemanticsLabel('Amara avatar'), findsOneWidget);
      }
    } finally {
      semantics.dispose();
    }
  });
}
