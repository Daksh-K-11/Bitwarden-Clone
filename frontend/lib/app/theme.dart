import 'package:material_ui/material_ui.dart';

import 'ui/motion.dart';
import 'ui/tokens.dart';

/// Citadel theme built on the design tokens in `ui/tokens.dart`.
abstract final class AppTheme {
  static const space1 = 4.0;
  static const space2 = 8.0;
  static const space3 = 12.0;
  static const space4 = 16.0;
  static const space5 = 24.0;
  static const space6 = 32.0;

  static const radius = Radii.lg;

  static ThemeData light() => _build(Brightness.light, AppColors.light);
  static ThemeData dark() => _build(Brightness.dark, AppColors.dark);

  static ThemeData _build(Brightness b, AppColors c) {
    final scheme = ColorScheme.fromSeed(seedColor: c.accent, brightness: b).copyWith(
      primary: c.accent,
      secondary: c.accent2,
      surface: c.canvas,
      onSurface: c.text,
      onSurfaceVariant: c.textMuted,
      surfaceContainerLowest: c.canvas,
      surfaceContainerLow: c.surface1,
      surfaceContainer: c.surface1,
      surfaceContainerHigh: c.surface2,
      surfaceContainerHighest: c.surface3,
      outlineVariant: c.hairline,
      error: c.danger,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: b, fontFamily: 'Manrope');
    final tt = base.textTheme.apply(bodyColor: c.text, displayColor: c.text, fontFamily: 'Manrope');
    final text = tt.copyWith(
      displaySmall: tt.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.2),
      headlineLarge: tt.headlineLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1),
      headlineMedium: tt.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8),
      headlineSmall: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleMedium: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      bodyMedium: tt.bodyMedium?.copyWith(height: 1.4),
      bodySmall: tt.bodySmall?.copyWith(color: c.textMuted, height: 1.35),
    );
    OutlineInputBorder border(Color col, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.md),
      borderSide: BorderSide(color: col, width: w),
    );

    return base.copyWith(
      extensions: [c],
      textTheme: text,
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.canvas,
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: CitadelPageTransitions(), TargetPlatform.iOS: CitadelPageTransitions()},
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: c.text,
        titleTextStyle: text.titleLarge?.copyWith(color: c.text),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: c.surface1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: BorderSide(color: c.hairline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface2,
        border: border(c.hairline),
        enabledBorder: border(c.hairline),
        focusedBorder: border(c.accent, 1.6),
        errorBorder: border(c.danger),
        focusedErrorBorder: border(c.danger, 1.6),
        labelStyle: TextStyle(color: c.textMuted),
        floatingLabelStyle: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: c.textFaint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          backgroundColor: c.accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: text.labelLarge?.copyWith(fontSize: 15.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          foregroundColor: c.text,
          side: BorderSide(color: c.hairline, width: 1.2),
          backgroundColor: c.surface1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: text.labelLarge?.copyWith(fontSize: 15.5),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.accent, textStyle: text.labelLarge),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.text)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        iconColor: c.textMuted,
        titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: c.text),
        subtitleTextStyle: text.bodySmall,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: c.surface1,
        selectedColor: c.accent.withValues(alpha: 0.18),
        side: BorderSide(color: c.hairline),
        labelStyle: text.labelMedium?.copyWith(fontWeight: FontWeight.w600, color: c.text),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        checkmarkColor: c.accent,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : c.textMuted,
        ),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.surface3),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: c.accent,
        inactiveTrackColor: c.surface3,
        thumbColor: Colors.white,
        overlayColor: c.accent.withValues(alpha: 0.15),
        trackHeight: 6,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: c.surface1,
          selectedBackgroundColor: c.accent,
          selectedForegroundColor: Colors.white,
          foregroundColor: c.textMuted,
          side: BorderSide(color: c.hairline),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.surface3,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.text, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface2,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
        titleTextStyle: text.titleLarge,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.textFaint,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface2,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: c.hairline),
        ),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: c.hairline, space: 1, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.surface3),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(c.surface1),
        elevation: const WidgetStatePropertyAll(0),
        side: WidgetStatePropertyAll(BorderSide(color: c.hairline)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
        hintStyle: WidgetStatePropertyAll(TextStyle(color: c.textFaint, fontWeight: FontWeight.w500)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
      ),
    );
  }
}
