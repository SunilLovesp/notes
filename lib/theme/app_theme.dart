import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_colors.dart';

/// SF Pro is the iOS system font. Flutter exposes it through these family names, so it is
/// used on Apple platforms without bundling the font files (which Apple's licence forbids).
const _displayFamily = 'CupertinoSystemDisplay';
const _textFamily = 'CupertinoSystemText';
const _fallback = ['.AppleSystemUIFont', 'SF Pro Text', 'Helvetica Neue', 'Roboto'];

/// Type ramp that mirrors the iOS Dynamic Type default (Large) sizes.
/// Sizes scale automatically with the user's text size through [MediaQuery.textScaler].
abstract final class AppType {
  static TextStyle _d(double size, FontWeight w, double tracking, [double height = 1.2]) => TextStyle(
    fontFamily: _displayFamily,
    fontFamilyFallback: _fallback,
    fontSize: size,
    fontWeight: w,
    letterSpacing: tracking,
    height: height,
  );
  static TextStyle _t(double size, FontWeight w, double tracking, [double height = 1.3]) => TextStyle(
    fontFamily: _textFamily,
    fontFamilyFallback: _fallback,
    fontSize: size,
    fontWeight: w,
    letterSpacing: tracking,
    height: height,
  );

  static final largeTitle = _d(34, FontWeight.w700, 0.37, 1.12);
  static final title1 = _d(28, FontWeight.w700, 0.36, 1.15);
  static final title2 = _d(22, FontWeight.w600, 0.35);
  static final title3 = _d(20, FontWeight.w600, 0.38);
  static final headline = _t(17, FontWeight.w600, -0.41);
  static final body = _t(17, FontWeight.w400, -0.41, 1.4);
  static final callout = _t(16, FontWeight.w400, -0.32);
  static final subhead = _t(15, FontWeight.w400, -0.24);
  static final footnote = _t(13, FontWeight.w400, -0.08);
  static final caption = _t(12, FontWeight.w400, 0);
  static final overline = _t(12, FontWeight.w600, 0.6);
}

abstract final class AppRadius {
  static const card = 16.0;
  static const tile = 12.0;
  static const chip = 10.0;
}

abstract final class AppSpace {
  static const page = 20.0;
  static const section = 32.0;
}

class AppTheme {
  static ThemeData build(Brightness brightness, AccentColor accent, [ThemeTone tone = ThemeTone.warm]) {
    final c = AppColors.of(brightness, accent, tone);
    final isDark = brightness == Brightness.dark;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: isDark ? Palette.night : Colors.white,
      secondary: c.blue,
      onSecondary: Colors.white,
      tertiary: c.sand,
      onTertiary: Palette.charcoal,
      error: const Color(0xFFC0533F),
      onError: Colors.white,
      surface: c.card,
      onSurface: c.ink,
      onSurfaceVariant: c.inkSecondary,
      surfaceContainerLowest: c.background,
      surfaceContainerLow: c.background,
      surfaceContainer: c.card,
      surfaceContainerHigh: c.fill,
      surfaceContainerHighest: c.fill,
      outline: c.cardBorder,
      outlineVariant: c.separator,
    );

    TextStyle ink(TextStyle s, [Color? color]) => s.copyWith(color: color ?? c.ink);
    final textTheme = TextTheme(
      displayLarge: ink(AppType.largeTitle),
      displayMedium: ink(AppType.largeTitle),
      displaySmall: ink(AppType.title1),
      headlineLarge: ink(AppType.title1),
      headlineMedium: ink(AppType.title2),
      headlineSmall: ink(AppType.title3),
      titleLarge: ink(AppType.title3),
      titleMedium: ink(AppType.headline),
      titleSmall: ink(AppType.subhead.copyWith(fontWeight: FontWeight.w600)),
      bodyLarge: ink(AppType.body),
      bodyMedium: ink(AppType.subhead),
      bodySmall: ink(AppType.footnote, c.inkSecondary),
      labelLarge: ink(AppType.callout.copyWith(fontWeight: FontWeight.w600)),
      labelMedium: ink(AppType.footnote, c.inkSecondary),
      labelSmall: ink(AppType.caption, c.inkSecondary),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      platform: TargetPlatform.iOS,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      textTheme: textTheme,
      fontFamily: _textFamily,
      fontFamilyFallback: _fallback,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      dividerColor: c.separator,
      dividerTheme: DividerThemeData(color: c.separator, thickness: 0.5, space: 0.5),
      iconTheme: IconThemeData(color: c.inkSecondary, size: 22),
      extensions: [c],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        },
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: c.accent,
        scaffoldBackgroundColor: c.background,
        barBackgroundColor: c.background.withValues(alpha: 0.85),
        textTheme: CupertinoTextThemeData(
          primaryColor: c.accent,
          // Cupertino's nav-bar transitions interpolate these styles against its own defaults,
          // which are non-inheriting, so ours must be too.
          textStyle: ink(AppType.body).copyWith(inherit: false),
          navTitleTextStyle: ink(AppType.headline).copyWith(inherit: false),
          navLargeTitleTextStyle: ink(AppType.largeTitle).copyWith(inherit: false),
          navActionTextStyle: AppType.body.copyWith(color: c.accent, inherit: false),
          actionTextStyle: AppType.body.copyWith(color: c.accent, inherit: false),
          tabLabelTextStyle: AppType.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w500, inherit: false),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.25),
        selectionHandleColor: c.accent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: InputBorder.none,
        hintStyle: AppType.body.copyWith(color: c.inkTertiary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.inkTertiary.withValues(alpha: 0.5),
        dragHandleSize: const Size(36, 5),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? Palette.nightInk : Palette.charcoal,
        contentTextStyle: AppType.subhead.copyWith(color: isDark ? Palette.night : Palette.warmWhite),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.tile)),
      ),
    );
  }
}
