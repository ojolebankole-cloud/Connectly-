import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

abstract final class AppTheme {
  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final bool isLight = brightness == Brightness.light;
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: AppTokens.brand,
      brightness: brightness,
      primary: isLight ? AppTokens.brand : AppTokens.brandDark,
      secondary: AppTokens.accent,
      error: AppTokens.error,
      surface: isLight ? AppTokens.lightSurface : AppTokens.darkSurface,
    );
    final Color canvas = isLight ? AppTokens.lightCanvas : AppTokens.darkCanvas;
    final Color surface = isLight ? AppTokens.lightSurface : AppTokens.darkSurface;
    final Color text = isLight ? AppTokens.lightText : AppTokens.darkText;
    final Color muted = isLight ? AppTokens.lightMuted : AppTokens.darkMuted;
    final Color border = isLight ? AppTokens.lightBorder : AppTokens.darkBorder;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      dividerColor: border,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      textTheme: _textTheme(brightness).apply(bodyColor: text, displayColor: text),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: text),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radius24),
          side: BorderSide(color: border.withValues(alpha: .72)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight ? AppTokens.lightSurfaceAlt : AppTokens.darkSurfaceAlt,
        hintStyle: TextStyle(color: muted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.radius16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.radius16), borderSide: BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.radius16), borderSide: BorderSide(color: scheme.primary, width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.radius16), borderSide: const BorderSide(color: AppTokens.error)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: muted.withValues(alpha: .16),
          disabledForegroundColor: muted,
          elevation: 0,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius16)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: scheme.primary, minimumSize: const Size(44, 44))),
      iconTheme: IconThemeData(color: muted, size: 22),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius16))),
      dialogTheme: DialogThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius24))),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppTokens.radius24)))),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? Colors.white : muted),
        trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? scheme.primary : border),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        side: BorderSide(color: muted, width: 1.4),
        fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? scheme.primary : Colors.transparent),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? scheme.primary : muted)),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: border,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: .12),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface.withValues(alpha: .96),
        indicatorColor: scheme.primary.withValues(alpha: .13),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(fontSize: 11, fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500)),
      ),
      extensions: <ThemeExtension<dynamic>>[ConnectlyThemeColors(border: border, muted: muted, canvas: canvas, surfaceAlt: isLight ? AppTokens.lightSurfaceAlt : AppTokens.darkSurfaceAlt)],
    );
  }

  static TextTheme _textTheme(Brightness brightness) {
    final TextTheme base = ThemeData(brightness: brightness, useMaterial3: true).textTheme;
    return base.copyWith(
      displayLarge: base.displayLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.4, height: 1.08),
      displayMedium: base.displayMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.0, height: 1.1),
      headlineLarge: base.headlineLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.6),
      headlineMedium: base.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.4),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.5),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.45),
      labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

@immutable
class ConnectlyThemeColors extends ThemeExtension<ConnectlyThemeColors> {
  const ConnectlyThemeColors({required this.border, required this.muted, required this.canvas, required this.surfaceAlt});
  final Color border;
  final Color muted;
  final Color canvas;
  final Color surfaceAlt;

  @override
  ConnectlyThemeColors copyWith({Color? border, Color? muted, Color? canvas, Color? surfaceAlt}) => ConnectlyThemeColors(border: border ?? this.border, muted: muted ?? this.muted, canvas: canvas ?? this.canvas, surfaceAlt: surfaceAlt ?? this.surfaceAlt);

  @override
  ConnectlyThemeColors lerp(ThemeExtension<ConnectlyThemeColors>? other, double t) {
    if (other is! ConnectlyThemeColors) return this;
    return ConnectlyThemeColors(border: Color.lerp(border, other.border, t)!, muted: Color.lerp(muted, other.muted, t)!, canvas: Color.lerp(canvas, other.canvas, t)!, surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!);
  }
}
