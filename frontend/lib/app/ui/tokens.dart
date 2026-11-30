import 'package:material_ui/material_ui.dart';

/// Citadel design tokens.
///
/// Dark-first "vault" aesthetic: a deep near-black canvas, layered glassy
/// surfaces separated by hairlines, one confident violet-to-blue accent, and a
/// mint "secure" signal. Light theme mirrors the same structure.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.canvas,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.hairline,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.accent2,
    required this.secure,
    required this.warn,
    required this.danger,
    required this.glow,
  });

  final Color canvas;
  final Color surface1;
  final Color surface2;
  final Color surface3;
  final Color hairline;
  final Color text;
  final Color textMuted;
  final Color textFaint;
  final Color accent;
  final Color accent2;
  final Color secure;
  final Color warn;
  final Color danger;
  final Color glow;

  LinearGradient get accentGradient =>
      LinearGradient(colors: [accent, accent2], begin: Alignment.topLeft, end: Alignment.bottomRight);

  static const dark = AppColors(
    canvas: Color(0xFF07080C),
    surface1: Color(0xFF0E1016),
    surface2: Color(0xFF151821),
    surface3: Color(0xFF1D212D),
    hairline: Color(0x14FFFFFF),
    text: Color(0xFFF3F4F8),
    textMuted: Color(0xFF9BA1B0),
    textFaint: Color(0xFF5F6577),
    accent: Color(0xFF8B6CFF),
    accent2: Color(0xFF4F8BFF),
    secure: Color(0xFF3DDC97),
    warn: Color(0xFFFFB547),
    danger: Color(0xFFFF5C7A),
    glow: Color(0x668B6CFF),
  );

  static const light = AppColors(
    canvas: Color(0xFFF4F5F9),
    surface1: Color(0xFFFFFFFF),
    surface2: Color(0xFFF0F1F6),
    surface3: Color(0xFFE6E8F0),
    hairline: Color(0x14101828),
    text: Color(0xFF0D1018),
    textMuted: Color(0xFF5B6274),
    textFaint: Color(0xFF9AA0AF),
    accent: Color(0xFF6D4CFF),
    accent2: Color(0xFF2F6BFF),
    secure: Color(0xFF12B076),
    warn: Color(0xFFE08A00),
    danger: Color(0xFFE5395A),
    glow: Color(0x406D4CFF),
  );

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
      hairline: l(hairline, other.hairline),
      text: l(text, other.text),
      textMuted: l(textMuted, other.textMuted),
      textFaint: l(textFaint, other.textFaint),
      accent: l(accent, other.accent),
      accent2: l(accent2, other.accent2),
      secure: l(secure, other.secure),
      warn: l(warn, other.warn),
      danger: l(danger, other.danger),
      glow: l(glow, other.glow),
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get c => Theme.of(this).extension<AppColors>()!;
  TextTheme get t => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Monospaced variant of a text style, for secrets, keys and codes.
  TextStyle mono([TextStyle? base]) =>
      (base ?? t.bodyLarge ?? const TextStyle()).copyWith(fontFamily: 'JetBrainsMono', letterSpacing: 0.4);
}

/// Spacing scale. Use these instead of ad-hoc numbers so rhythm stays even.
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

  /// Bottom padding for scrollables that sit under the floating nav bar.
  static const navClearance = 120.0;
}

/// Fixed identity hues (same in light and dark) for categories and badges.
abstract final class Hues {
  static const pink = Color(0xFFFF6CAB);
  static const teal = Color(0xFF00C6A7);
  static const gold = Color(0xFFFFC145);
  static const orange = Color(0xFFFF7A45);
  static const rose = Color(0xFFFF8FB1);
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 480);
  static const stagger = Duration(milliseconds: 45);

  static const emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const out = Curves.easeOutCubic;
  static const spring = Curves.easeOutBack;
}

abstract final class Radii {
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 22.0;
  static const xl = 28.0;
}

/// Deterministic per-name gradient for item avatars (no favicon fetching).
LinearGradient avatarGradient(String seed) {
  const palettes = [
    [Color(0xFF8B6CFF), Color(0xFF4F8BFF)],
    [Color(0xFFFF6CAB), Color(0xFF7366FF)],
    [Color(0xFF00C6A7), Color(0xFF1E90FF)],
    [Color(0xFFFFA36C), Color(0xFFFF5C7A)],
    [Color(0xFF34D399), Color(0xFF059669)],
    [Color(0xFF60A5FA), Color(0xFF6366F1)],
    [Color(0xFFF59E0B), Color(0xFFEF4444)],
    [Color(0xFFA78BFA), Color(0xFFEC4899)],
  ];
  final h = seed.isEmpty ? 0 : seed.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
  final p = palettes[h % palettes.length];
  return LinearGradient(colors: p, begin: Alignment.topLeft, end: Alignment.bottomRight);
}
