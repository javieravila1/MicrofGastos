import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tema blanco y negro minimalista estilo Apple (Material 3),
/// con soporte automático para modo claro y oscuro del sistema.
class AppTheme {
  static const _lightBg = Color(0xFFFFFFFF);
  static const _lightSurface = Color(0xFFF5F5F7);
  static const _lightSurfaceHigh = Color(0xFFEAEAEF);
  static const _lightInk = Color(0xFF000000);
  static const _lightSecondary = Color(0xFF6E6E73);
  static const _lightBorder = Color(0xFFE5E5EA);

  static const _darkBg = Color(0xFF000000);
  static const _darkSurface = Color(0xFF1C1C1E);
  static const _darkSurfaceHigh = Color(0xFF2C2C2E);
  static const _darkInk = Color(0xFFFFFFFF);
  static const _darkSecondary = Color(0xFF8E8E93);
  static const _darkBorder = Color(0xFF2C2C2E);

  static ThemeData light() => _buildTheme(
    brightness: Brightness.light,
    background: _lightBg,
    surface: _lightSurface,
    surfaceHigh: _lightSurfaceHigh,
    ink: _lightInk,
    onInk: _lightBg,
    secondary: _lightSecondary,
    border: _lightBorder,
  );

  static ThemeData dark() => _buildTheme(
    brightness: Brightness.dark,
    background: _darkBg,
    surface: _darkSurface,
    surfaceHigh: _darkSurfaceHigh,
    ink: _darkInk,
    onInk: _darkBg,
    secondary: _darkSecondary,
    border: _darkBorder,
  );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color background,
    required Color surface,
    required Color surfaceHigh,
    required Color ink,
    required Color onInk,
    required Color secondary,
    required Color border,
  }) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: ink,
      onPrimary: onInk,
      secondary: ink,
      onSecondary: onInk,
      error: ink,
      onError: onInk,
      surface: background,
      onSurface: ink,
      onSurfaceVariant: secondary,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceHigh,
      surfaceContainerHighest: surfaceHigh,
      outline: secondary,
      outlineVariant: border,
    );

    final isLight = brightness == Brightness.light;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: isLight
            ? SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: background,
                systemNavigationBarIconBrightness: Brightness.dark,
              )
            : SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: background,
                systemNavigationBarIconBrightness: Brightness.light,
              ),
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 0.7, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: onInk,
          minimumSize: const Size(0, 52),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: BorderSide(color: border, width: 1.2),
          minimumSize: const Size(0, 48),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: secondary),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: ink, width: 1.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: onInk, fontSize: 14),
        actionTextColor: onInk,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
    );
  }
}

/// Estilo de cifras tabulares para que todos los montos COP queden alineados.
const tabularFigures = [FontFeature.tabularFigures()];
