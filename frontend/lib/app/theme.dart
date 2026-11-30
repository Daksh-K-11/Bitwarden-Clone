import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/motion.dart';
import 'ui/tokens.dart';

/// Citadel theme built on the design tokens in `ui/tokens.dart`.
abstract final class AppTheme {
  static const space1 = Space.xs;
  static const space2 = Space.sm;
  static const space3 = Space.md;
  static const space4 = Space.lg;
  static const space5 = Space.xl;
  static const space6 = Space.xxl;

  static const radius = Radii.lg;

  static ThemeData light() => _build(Brightness.light, AppColors.light);
  static ThemeData dark() => _build(Brightness.dark, AppColors.dark);

  /// Type scale: Geist, restrained weights (max 700), tight but not cramped
  /// tracking on display sizes, generous line height for reading.
  static TextTheme _text(AppColors c) {
    TextStyle s(double size, FontWeight w, {double ls = 0, double h = 1.3, Color? color}) => TextStyle(
      fontFamily: Fonts.sans,
      fontSize: size,
      fontWeight: w,
      letterSpacing: ls,
      height: h,
      color: color ?? c.text,
    );
    return TextTheme(
      displayLarge: s(44, FontWeight.w600, ls: -1.4, h: 1.1),
      displayMedium: s(36, FontWeight.w600, ls: -1.1, h: 1.1),
      displaySmall: s(30, FontWeight.w600, ls: -0.9, h: 1.15),
      headlineLarge: s(28, FontWeight.w600, ls: -0.7, h: 1.15),
      headlineMedium: s(24, FontWeight.w600, ls: -0.5, h: 1.2),
      headlineSmall: s(20, FontWeight.w600, ls: -0.3, h: 1.25),
      titleLarge: s(18, FontWeight.w600, ls: -0.2),
      titleMedium: s(16, FontWeight.w600, ls: -0.1),
      titleSmall: s(14, FontWeight.w600),
      bodyLarge: s(15, FontWeight.w400, h: 1.45),
      bodyMedium: s(14, FontWeight.w400, h: 1.45),
      bodySmall: s(12.5, FontWeight.w400, h: 1.4, color: c.textMuted),
      labelLarge: s(14, FontWeight.w600),
      labelMedium: s(12.5, FontWeight.w500),
      labelSmall: s(11, FontWeight.w600, ls: 0.3),
    );
  }

  static ThemeData _build(Brightness b, AppColors c) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: c.accentFill, brightness: b).copyWith(
      primary: c.accentFill,
      onPrimary: c.onAccent,
      secondary: c.accent2,
      surface: c.canvas,
      onSurface: c.text,
      onSurfaceVariant: c.textMuted,
      surfaceContainerLowest: c.canvas,
      surfaceContainerLow: c.surface1,
      surfaceContainer: c.surface1,
      surfaceContainerHigh: c.surface2,
      surfaceContainerHighest: c.surface3,
      outline: c.hairlineStrong,
      outlineVariant: c.hairline,
      error: c.danger,
      inverseSurface: c.text,
      onInverseSurface: c.canvas,
    );
    final text = _text(c);
    OutlineInputBorder border(Color col, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.md),
      borderSide: BorderSide(color: col, width: w),
    );
    final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      fontFamily: Fonts.sans,
      extensions: [c],
      textTheme: text,
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.canvas,
      splashFactory: InkRipple.splashFactory,
      highlightColor: c.text.withValues(alpha: 0.04),
      splashColor: c.text.withValues(alpha: 0.06),
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: CitadelPageTransitions(), TargetPlatform.iOS: CitadelPageTransitions()},
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 4,
        foregroundColor: c.text,
        iconTheme: IconThemeData(color: c.text, size: 22),
        titleTextStyle: text.titleLarge,
        systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: c.surface1,
          systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        ),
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
        fillColor: c.field,
        border: border(c.hairlineStrong),
        enabledBorder: border(c.hairlineStrong),
        focusedBorder: border(c.accent, 1.5),
        errorBorder: border(c.danger),
        focusedErrorBorder: border(c.danger, 1.5),
        labelStyle: text.bodyMedium?.copyWith(color: c.textMuted),
        floatingLabelStyle: text.bodyMedium?.copyWith(color: c.accent, fontWeight: FontWeight.w500),
        hintStyle: text.bodyMedium?.copyWith(color: c.textFaint),
        helperStyle: text.bodySmall,
        prefixIconColor: c.textMuted,
        suffixIconColor: c.textMuted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.28),
        selectionHandleColor: c.accent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          backgroundColor: c.accentFill,
          foregroundColor: c.onAccent,
          disabledBackgroundColor: c.surface3,
          disabledForegroundColor: c.textFaint,
          elevation: 0,
          shape: rounded,
          textStyle: text.labelLarge,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          backgroundColor: c.surface1,
          foregroundColor: c.text,
          elevation: 0,
          shape: rounded,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          foregroundColor: c.text,
          side: BorderSide(color: c.hairlineStrong),
          backgroundColor: c.surface1,
          shape: rounded,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.accent, textStyle: text.labelLarge, shape: rounded),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: c.text, highlightColor: c.text.withValues(alpha: 0.06)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.accentFill,
        foregroundColor: c.onAccent,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        extendedTextStyle: text.labelLarge,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        iconColor: c.textMuted,
        titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
        subtitleTextStyle: text.bodySmall,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface1,
        selectedColor: c.tint(c.accent),
        disabledColor: c.surface2,
        side: BorderSide(color: c.hairlineStrong),
        labelStyle: text.labelMedium?.copyWith(color: c.text),
        secondaryLabelStyle: text.labelMedium?.copyWith(color: c.accent),
        iconTheme: IconThemeData(color: c.textMuted, size: 16),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        checkmarkColor: c.accent,
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onAccent : (dark ? c.textMuted : c.surface1),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accentFill : c.surface3,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.transparent : c.hairlineStrong,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accentFill : null),
        checkColor: WidgetStatePropertyAll(c.onAccent),
        side: BorderSide(color: c.textFaint, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accentFill : c.textFaint,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: c.accentFill,
        inactiveTrackColor: c.surface3,
        thumbColor: dark ? c.text : c.surface1,
        overlayColor: c.accent.withValues(alpha: 0.12),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10, elevation: 2, pressedElevation: 3),
        showValueIndicator: ShowValueIndicator.never,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? (dark ? c.surface3 : c.surface1) : c.surface2,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.text : c.textMuted,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: c.hairline)),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          minimumSize: const WidgetStatePropertyAll(Size(0, 42)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))),
          overlayColor: WidgetStatePropertyAll(c.text.withValues(alpha: 0.04)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        // Inverse surface; the action uses the *other* theme's accent so it
        // keeps contrast against it.
        backgroundColor: c.text,
        actionTextColor: dark ? AppColors.light.accent : AppColors.dark.accent,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.canvas, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        elevation: 2,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          side: BorderSide(color: c.hairline),
        ),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.textMuted),
        barrierColor: Colors.black.withValues(alpha: dark ? 0.6 : 0.35),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: c.surface1,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: c.surface3,
        dragHandleSize: const Size(36, 4),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.xl)),
          side: BorderSide(color: c.hairline),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface1,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: c.shadow,
        textStyle: text.bodyMedium,
        labelTextStyle: WidgetStatePropertyAll(text.bodyMedium),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: c.hairline),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: c.tint(c.accent, 1.1),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(size: 22, color: s.contains(WidgetState.selected) ? c.accent : c.textMuted),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelMedium?.copyWith(
            color: s.contains(WidgetState.selected) ? c.text : c.textMuted,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.surface1,
        indicatorColor: c.tint(c.accent, 1.1),
        selectedIconTheme: IconThemeData(color: c.accent),
        unselectedIconTheme: IconThemeData(color: c.textMuted),
        selectedLabelTextStyle: text.labelMedium?.copyWith(color: c.text, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: text.labelMedium?.copyWith(color: c.textMuted),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(),
      ),
      dividerTheme: DividerThemeData(color: c.hairline, space: 1, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accent,
        linearTrackColor: c.surface3,
        circularTrackColor: Colors.transparent,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: c.text, borderRadius: BorderRadius.circular(Radii.sm)),
        textStyle: text.labelMedium?.copyWith(color: c.canvas),
      ),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(c.surface1),
        elevation: const WidgetStatePropertyAll(0),
        side: WidgetStatePropertyAll(BorderSide(color: c.hairlineStrong)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))),
        hintStyle: WidgetStatePropertyAll(text.bodyMedium?.copyWith(color: c.textFaint)),
        textStyle: WidgetStatePropertyAll(text.bodyLarge),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: c.surface1,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: c.surface1,
        headerForegroundColor: c.text,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: c.textMuted,
        collapsedIconColor: c.textFaint,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
    );
  }
}
