import 'package:material_ui/material_ui.dart';

/// Citadel design tokens.
///
/// Direction: calm, precise, trustworthy. Neutral graphite (dark) and warm
/// paper (light) canvases, flat surfaces separated by hairlines, a single
/// cobalt accent reserved for actions and focus, and colour used only when it
/// carries meaning (secure / warning / danger). No gradients, no glows.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.canvas,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.field,
    required this.hairline,
    required this.hairlineStrong,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.accentFill,
    required this.onAccent,
    required this.accent2,
    required this.secure,
    required this.warn,
    required this.danger,
    required this.shadow,
  });

  /// Page background.
  final Color canvas;

  /// Cards and grouped lists.
  final Color surface1;

  /// Nested / pressed / secondary surfaces.
  final Color surface2;

  /// Tracks, chips, strongest neutral fill.
  final Color surface3;

  /// Text-field fill.
  final Color field;
  final Color hairline;
  final Color hairlineStrong;
  final Color text;
  final Color textMuted;
  final Color textFaint;

  /// Accent for text, icons and focus rings.
  final Color accent;

  /// Accent for filled controls (primary buttons, switches).
  final Color accentFill;
  final Color onAccent;

  /// Quiet informational tint (slate blue).
  final Color accent2;
  final Color secure;
  final Color warn;
  final Color danger;

  /// Soft elevation colour (used sparingly: sheets, toasts, the payment card).
  final Color shadow;

  static const dark = AppColors(
    canvas: Color(0xFF0C0D10),
    surface1: Color(0xFF141519),
    surface2: Color(0xFF1B1C21),
    surface3: Color(0xFF26272D),
    field: Color(0xFF17181C),
    hairline: Color(0x14FFFFFF),
    hairlineStrong: Color(0x24FFFFFF),
    text: Color(0xFFECEDEF),
    textMuted: Color(0xFFA0A3AB),
    textFaint: Color(0xFF6E717A),
    accent: Color(0xFF8AA2FF),
    accentFill: Color(0xFF4D6BF5),
    onAccent: Color(0xFFFFFFFF),
    accent2: Color(0xFF93A4BE),
    secure: Color(0xFF41C98E),
    warn: Color(0xFFE5A54A),
    danger: Color(0xFFF06A62),
    shadow: Color(0x66000000),
  );

  static const light = AppColors(
    canvas: Color(0xFFF6F6F3),
    surface1: Color(0xFFFFFFFF),
    surface2: Color(0xFFF1F1ED),
    surface3: Color(0xFFE5E5E0),
    field: Color(0xFFFFFFFF),
    hairline: Color(0x1414161C),
    hairlineStrong: Color(0x2414161C),
    text: Color(0xFF15171C),
    textMuted: Color(0xFF5A5E67),
    textFaint: Color(0xFF8C8F98),
    accent: Color(0xFF3150D4),
    accentFill: Color(0xFF3150D4),
    onAccent: Color(0xFFFFFFFF),
    accent2: Color(0xFF4F6482),
    secure: Color(0xFF178A5B),
    warn: Color(0xFFA9670C),
    danger: Color(0xFFC9362F),
    shadow: Color(0x1A14161C),
  );

  bool get isDark => canvas.computeLuminance() < 0.2;

  /// Low-alpha wash of [color] that reads well on both canvases.
  Color tint(Color color, [double strength = 1]) => color.withValues(alpha: (isDark ? 0.15 : 0.10) * strength);

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      canvas: l(canvas, other.canvas),
      surface1: l(surface1, other.surface1),
      surface2: l(surface2, other.surface2),
      surface3: l(surface3, other.surface3),
      field: l(field, other.field),
      hairline: l(hairline, other.hairline),
      hairlineStrong: l(hairlineStrong, other.hairlineStrong),
      text: l(text, other.text),
      textMuted: l(textMuted, other.textMuted),
      textFaint: l(textFaint, other.textFaint),
      accent: l(accent, other.accent),
      accentFill: l(accentFill, other.accentFill),
      onAccent: l(onAccent, other.onAccent),
      accent2: l(accent2, other.accent2),
      secure: l(secure, other.secure),
      warn: l(warn, other.warn),
      danger: l(danger, other.danger),
      shadow: l(shadow, other.shadow),
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get c => Theme.of(this).extension<AppColors>()!;
  TextTheme get t => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Monospaced variant of a text style, for secrets, keys and codes.
  TextStyle mono([TextStyle? base]) =>
      (base ?? t.bodyLarge ?? const TextStyle()).copyWith(fontFamily: Fonts.mono, letterSpacing: 0.2);
}

abstract final class Fonts {
  static const sans = 'Geist';
  static const mono = 'GeistMono';
}

/// Spacing scale (4 pt grid). Use these instead of ad-hoc numbers.
abstract final class Space {
  static const xxs = 2.0;
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Horizontal page gutter.
  static const page = 16.0;

  /// Bottom padding for scrollables that host a floating action button.
  static const navClearance = 96.0;
}

/// Fixed identity hues for categories. Muted so they sit calmly next to the
/// neutral UI in both themes.
abstract final class Hues {
  static const pink = Color(0xFFC86A89);
  static const teal = Color(0xFF34A193);
  static const gold = Color(0xFFD29B33);
  static const orange = Color(0xFFD67D45);
  static const rose = Color(0xFFD9879F);
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 140);
  static const medium = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  static const stagger = Duration(milliseconds: 24);

  /// Material "emphasized decelerate": quick start, soft landing.
  static const emphasized = Cubic(0.05, 0.7, 0.1, 1.0);
  static const out = Curves.easeOutCubic;
}

abstract final class Radii {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
}

/// Deterministic, muted identity colour per name (avatars without favicons).
Color avatarHue(String seed) {
  const palette = [
    Color(0xFF5B7BE0), // cobalt
    Color(0xFF34A193), // teal
    Color(0xFFC0684F), // terracotta
    Color(0xFF8A6BD1), // iris
    Color(0xFF4F9A5C), // fern
    Color(0xFFC9923A), // ochre
    Color(0xFFC25E83), // berry
    Color(0xFF4C8DB5), // steel
  ];
  final h = seed.isEmpty ? 0 : seed.toLowerCase().codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
  return palette[h % palette.length];
}
