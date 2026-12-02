import 'package:flutter/material.dart';

/// Connectly's central design tokens. Feature code should consume these tokens
/// or Theme.of(context), never repeat raw visual values.
abstract final class AppTokens {
  // Temporary visual direction: warm mineral neutrals with a restrained teal.
  // These are provisional product colours, not a final logo/brand approval.
  static const Color brand = Color(0xFF176B67);
  static const Color brandDeep = Color(0xFF104E4B);
  static const Color brandDark = Color(0xFF79CFC3);
  static const Color brandSoft = Color(0xFFDCEFEB);
  static const Color accent = Color(0xFFE3A65D);

  static const Color lightCanvas = Color(0xFFF5F7F6);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceAlt = Color(0xFFEBF0EE);
  static const Color lightText = Color(0xFF172321);
  static const Color lightMuted = Color(0xFF64736F);
  static const Color lightBorder = Color(0xFFDCE4E1);

  static const Color darkCanvas = Color(0xFF101715);
  static const Color darkSurface = Color(0xFF19221F);
  static const Color darkSurfaceAlt = Color(0xFF222E2A);
  static const Color darkText = Color(0xFFEAF2EF);
  static const Color darkMuted = Color(0xFFA5B5AF);
  static const Color darkBorder = Color(0xFF34433E);

  static const Color success = Color(0xFF27865B);
  static const Color warning = Color(0xFFB87924);
  static const Color error = Color(0xFFBA4D4D);
  static const Color info = Color(0xFF397CA8);

  static const double space2 = 2;
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double space40 = 40;
  static const double space48 = 48;
  static const double radius8 = 8;
  static const double radius12 = 12;
  static const double radius16 = 16;
  static const double radius20 = 20;
  static const double radius24 = 24;
  static const double radius28 = 28;
  static const double radiusPill = 999;

  static const double blurSubtle = 8;
  static const double blurStandard = 16;
  static const double blurStrong = 24;
  static const double opacityDisabled = .38;
  static const double opacityOverlay = .48;
  static const Duration motionFast = Duration(milliseconds: 140);
  static const Duration motionStandard = Duration(milliseconds: 220);
  static const Duration motionEmphasis = Duration(milliseconds: 320);

  static const double compactBreakpoint = 600;
  static const double expandedBreakpoint = 1024;
  static const double contentMaxWidth = 1180;
}
