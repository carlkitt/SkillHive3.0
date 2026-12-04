import 'package:flutter/material.dart';

import 'hive_colors.dart';

/// Font families shipped inside this package.
abstract final class HiveFonts {
  static const package = 'skillhive_core';

  /// Titles, prices and big numbers.
  static const display = 'BricolageGrotesque';

  /// Everything people read.
  static const body = 'Figtree';
}

/// Builds the shared light and dark themes for the SkillHive app and the admin app.
abstract final class HiveTheme {
  static const radius = 14.0;
  static const cardRadius = 16.0;

  /// Touch targets of at least 44 px (proposal principle "Accessible by default").
  static const minTouch = 48.0;

  static ThemeData light() => _build(
    const ColorScheme(
      brightness: Brightness.light,
      primary: HiveColors.honey,
      onPrimary: HiveColors.propolis,
      primaryContainer: HiveColors.honeySoft,
      onPrimaryContainer: HiveColors.propolis,
      secondary: HiveColors.lavender,
      onSecondary: HiveColors.white,
      secondaryContainer: HiveColors.lavenderSoft,
      onSecondaryContainer: HiveColors.lavender,
      tertiary: HiveColors.pollen,
      onTertiary: HiveColors.propolis,
      error: HiveColors.ember,
      onError: HiveColors.white,
      surface: HiveColors.white,
      onSurface: HiveColors.propolis,
      onSurfaceVariant: HiveColors.muted,
      surfaceContainerLowest: HiveColors.white,
      surfaceContainerLow: HiveColors.cloud,
      surfaceContainer: HiveColors.cloud,
      outline: HiveColors.line,
      outlineVariant: HiveColors.line,
      inverseSurface: HiveColors.propolis,
      onInverseSurface: HiveColors.white,
    ),
    scaffold: HiveColors.cloud,
  );

  static ThemeData dark() => _build(
    const ColorScheme(
      brightness: Brightness.dark,
      primary: HiveColors.honey,
      onPrimary: HiveColors.propolis,
      primaryContainer: Color(0xFF4A3412),
      onPrimaryContainer: HiveColors.pollen,
      secondary: Color(0xFF9D8FF0),
      onSecondary: HiveColors.propolis,
      secondaryContainer: Color(0xFF2E2752),
      onSecondaryContainer: Color(0xFFD9D3FA),
      tertiary: HiveColors.pollen,
      onTertiary: HiveColors.propolis,
      error: Color(0xFFFF7A7E),
      onError: HiveColors.propolis,
      surface: HiveColors.nightCard,
      onSurface: HiveColors.cloud,
      onSurfaceVariant: HiveColors.nightMuted,
      surfaceContainerLowest: HiveColors.nightSurface,
      surfaceContainerLow: HiveColors.nightSurface,
      surfaceContainer: HiveColors.nightCard,
      outline: HiveColors.nightLine,
      outlineVariant: HiveColors.nightLine,
      inverseSurface: HiveColors.cloud,
      onInverseSurface: HiveColors.propolis,
    ),
    scaffold: HiveColors.nightSurface,
  );

  static ThemeData _build(ColorScheme scheme, {required Color scaffold}) {
    final textTheme = _textTheme(scheme.onSurface, scheme.onSurfaceVariant);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    const buttonSize = Size(64, minTouch);
    final buttonText = textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w700);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      fontFamily: HiveFonts.body,
      package: HiveFonts.package,
      textTheme: textTheme,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: scheme.outline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: buttonSize,
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          minimumSize: buttonSize,
          shape: shape,
          side: BorderSide(color: scheme.outline),
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scheme.secondary, textStyle: buttonText),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outline),
        labelStyle: textTheme.labelMedium,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primary,
        labelTextStyle: WidgetStatePropertyAll(textTheme.labelSmall),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        selectedLabelTextStyle: textTheme.labelLarge,
        unselectedLabelTextStyle: textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
      ),
      dividerTheme: DividerThemeData(color: scheme.outline, space: 1, thickness: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: scheme.onInverseSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
    );
  }

  static TextTheme _textTheme(Color ink, Color muted) {
    TextStyle display(double size, FontWeight weight, {double height = 1.1}) => TextStyle(
      fontFamily: HiveFonts.display,
      package: HiveFonts.package,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: -0.5,
      color: ink,
    );
    TextStyle body(double size, FontWeight weight, {Color? color, double height = 1.4}) => TextStyle(
      fontFamily: HiveFonts.body,
      package: HiveFonts.package,
      fontSize: size,
      fontWeight: weight,
      height: height,
      color: color ?? ink,
    );

    return TextTheme(
      displayLarge: display(48, FontWeight.w800),
      displayMedium: display(40, FontWeight.w800),
      displaySmall: display(32, FontWeight.w800),
      headlineLarge: display(30, FontWeight.w800),
      headlineMedium: display(26, FontWeight.w700),
      headlineSmall: display(22, FontWeight.w700),
      titleLarge: display(20, FontWeight.w700, height: 1.2),
      titleMedium: body(16, FontWeight.w700),
      titleSmall: body(14, FontWeight.w700),
      bodyLarge: body(16, FontWeight.w400),
      bodyMedium: body(14, FontWeight.w400),
      bodySmall: body(12, FontWeight.w400, color: muted),
      labelLarge: body(14, FontWeight.w600, height: 1.2),
      labelMedium: body(12, FontWeight.w600, height: 1.2),
      labelSmall: body(11, FontWeight.w600, height: 1.2),
    );
  }
}
