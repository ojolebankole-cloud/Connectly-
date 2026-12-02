import 'package:connectly/design_system/theme/app_theme.dart';
import 'package:connectly/features/auth/presentation/auth_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('welcome page exposes registration, sign-in and discovery actions', (WidgetTester tester) async {
    tester.view.setLogicalSize(const Size(390, 844));
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const WelcomePage()));
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('I already have an account'), findsOneWidget);
    expect(find.text('Discover Connectly'), findsOneWidget);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('onboarding presents introductory pages in sequence', (WidgetTester tester) async {
    tester.view.setLogicalSize(const Size(390, 844));
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const OnboardingPage()));
    expect(find.text('Stay connected'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Share your moments'), findsOneWidget);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
