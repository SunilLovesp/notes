import 'package:flutter/material.dart';

/// Warm neutral palette that defines the look of the app.
abstract final class Palette {
  static const warmWhite = Color(0xFFF7F6F2);
  static const charcoal = Color(0xFF242424);
  static const sand = Color(0xFFD8C9A9);
  static const sage = Color(0xFF547B69);
  static const softGrey = Color(0xFFE7E1D6);
  static const mutedBlue = Color(0xFF627B9A);

  // Derived tones used for surfaces and text.
  static const paper = Color(0xFFFFFEFB);
  static const inkSecondary = Color(0xFF6E6A63);
  static const inkTertiary = Color(0xFF9D978C);

  static const night = Color(0xFF191918);
  static const nightSurface = Color(0xFF222220);
  static const nightCard = Color(0xFF282826);
  static const nightLine = Color(0xFF363431);
  static const nightInk = Color(0xFFEDEBE6);
  static const nightInkSecondary = Color(0xFFA9A49B);
  static const nightInkTertiary = Color(0xFF77736C);
}

/// Accent colours the user can pick from in onboarding and Settings.
enum AccentColor {
  sage('Sage', Palette.sage, Color(0xFF7FA793)),
  blue('Muted Blue', Palette.mutedBlue, Color(0xFF8CA3C0)),
  charcoal('Charcoal', Palette.charcoal, Color(0xFFD9D4CA)),
  sand('Sand', Color(0xFFA8916A), Palette.sand, plus: true),
  clay('Clay', Color(0xFFB0705A), Color(0xFFD29A85), plus: true),
  plum('Plum', Color(0xFF7D6488), Color(0xFFAB93B6), plus: true);

  const AccentColor(this.label, this.light, this.dark, {this.plus = false});

  /// Part of Notes Plus.
  final bool plus;

  final String label;
  final Color light;
  final Color dark;

  Color resolve(Brightness b) => b == Brightness.dark ? dark : light;

  static AccentColor fromName(String? name) =>
      AccentColor.values.firstWhere((a) => a.name == name, orElse: () => AccentColor.sage);
}

/// Background tone of the interface (the "theme" on top of light/dark).
enum ThemeTone {
  warm('Warm', Color(0xFFF7F6F2), Color(0xFFFFFEFB), Color(0xFFE7E1D6), Color(0xFF191918), Color(0xFF282826)),
  paper('Paper', Color(0xFFF6F6F5), Color(0xFFFFFFFF), Color(0xFFE5E5E3), Color(0xFF161617), Color(0xFF242426)),
  sepia('Sepia', Color(0xFFF4EDDF), Color(0xFFFBF6EC), Color(0xFFE6D9C0), Color(0xFF1C1915), Color(0xFF2B2620)),
  slate('Slate', Color(0xFFF1F3F5), Color(0xFFFBFCFD), Color(0xFFDDE2E7), Color(0xFF15181C), Color(0xFF22272D));

  const ThemeTone(this.label, this.lightBg, this.lightCard, this.lightLine, this.darkBg, this.darkCard);
  final String label;
  final Color lightBg, lightCard, lightLine, darkBg, darkCard;

  /// Tones other than Warm are part of Notes Plus.
  bool get plus => this != ThemeTone.warm;
}

/// Semantic colours that aren't covered by [ColorScheme], exposed as a theme extension.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.card,
    required this.cardBorder,
    required this.separator,
    required this.ink,
    required this.inkSecondary,
    required this.inkTertiary,
    required this.accent,
    required this.accentSoft,
    required this.fill,
    required this.sand,
    required this.blue,
    required this.sage,
  });

  final Color background;
  final Color card;
  final Color cardBorder;
  final Color separator;
  final Color ink;
  final Color inkSecondary;
  final Color inkTertiary;
  final Color accent;
  final Color accentSoft;
  final Color fill;
  final Color sand;
  final Color blue;
  final Color sage;

  factory AppColors.of(Brightness b, AccentColor accent, [ThemeTone tone = ThemeTone.warm]) {
    final a = accent.resolve(b);
    if (b == Brightness.dark) {
      return AppColors(
        background: tone.darkBg,
        card: tone.darkCard,
        cardBorder: Palette.nightLine,
        separator: Palette.nightLine,
        ink: Palette.nightInk,
        inkSecondary: Palette.nightInkSecondary,
        inkTertiary: Palette.nightInkTertiary,
        accent: a,
        accentSoft: a.withValues(alpha: 0.18),
        fill: const Color(0xFF2F2E2B),
        sand: const Color(0xFFBFAE8A),
        blue: const Color(0xFF8CA3C0),
        sage: const Color(0xFF7FA793),
      );
    }
    return AppColors(
      background: tone.lightBg,
      card: tone.lightCard,
      cardBorder: tone.lightLine,
      separator: tone.lightLine,
      ink: Palette.charcoal,
      inkSecondary: Palette.inkSecondary,
      inkTertiary: Palette.inkTertiary,
      accent: a,
      accentSoft: a.withValues(alpha: 0.12),
      fill: const Color(0xFFEFEBE3),
      sand: Palette.sand,
      blue: Palette.mutedBlue,
      sage: Palette.sage,
    );
  }

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      background: l(background, other.background),
      card: l(card, other.card),
      cardBorder: l(cardBorder, other.cardBorder),
      separator: l(separator, other.separator),
      ink: l(ink, other.ink),
      inkSecondary: l(inkSecondary, other.inkSecondary),
      inkTertiary: l(inkTertiary, other.inkTertiary),
      accent: l(accent, other.accent),
      accentSoft: l(accentSoft, other.accentSoft),
      fill: l(fill, other.fill),
      sand: l(sand, other.sand),
      blue: l(blue, other.blue),
      sage: l(sage, other.sage),
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}
