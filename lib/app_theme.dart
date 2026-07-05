import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // =========================================================
  // INGREVER COLOUR PALETTE
  // =========================================================
  static const Color background    = Color(0xFFFFFEFF);
  static const Color surface       = Color.fromARGB(255, 246, 243, 252);
  static const Color softPink      = Color(0xFFEBE4F4);
  static const Color primary       = Color.fromARGB(255, 163, 126, 211);
  static const Color accent        = Color(0xFFB69AE6);
  static const Color secondary     = Color(0xFFD2F1F6);
  static const Color line          = Color(0xFFE7E2EE);
  static const Color primaryText   = Color(0xFF2B2335);
  static const Color secondaryText = Color(0xFF7A7185);

  // =========================================================
  // LABEL COLOURS — unchanged
  // =========================================================
  static const Color safe     = Color(0xFF1F8B4C);
  static const Color warning  = Color(0xFF7E57C2);
  static const Color caution  = Color(0xFFD68910);
  static const Color unsafe   = Color(0xFFC0392B);
  static const Color unknown  = Color(0xFF9E9E9E);

  static Color forProductLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'safe':               return safe;
      case 'safe with warning':
      case 'safe with warnings': return warning;
      case 'caution':            return caution;
      case 'unsafe':
      case 'harmful':            return unsafe;
      default:                   return caution;
    }
  }

  static Color forIngredientLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'safe':    return safe;
      case 'caution': return caution;
      case 'unsafe':
      case 'harmful': return unsafe;
      default:        return unknown;
    }
  }

  static IconData iconForProductLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'safe':               return Icons.check_circle_outline;
      case 'safe with warning':
      case 'safe with warnings': return Icons.info_outline;
      case 'caution':            return Icons.warning_amber_rounded;
      case 'unsafe':
      case 'harmful':            return Icons.error_outline;
      default:                   return Icons.warning_amber_rounded;
    }
  }

  static IconData iconForIngredientLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'safe':    return Icons.check_circle_outline;
      case 'caution': return Icons.warning_amber_rounded;
      case 'unsafe':
      case 'harmful': return Icons.error_outline;
      default:        return Icons.help_outline;
    }
  }

  // =========================================================
  // THEME
  // =========================================================
  static ThemeData lightTheme() {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: secondary,
        tertiary: accent,
        surface: surface,
        onPrimary: Colors.white,
        onSecondary: primaryText,
        onSurface: primaryText,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          color: primaryText,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: TextStyle(
          color: primaryText,
          height: 1.4,
        ),
        bodyMedium: TextStyle(
          color: secondaryText,
          height: 1.4,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: primaryText,
        elevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color.fromARGB(255, 201, 178, 234)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color.fromARGB(255, 192, 161, 233), width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color.fromARGB(255, 198, 178, 232),
          foregroundColor: const Color.fromARGB(255, 10, 10, 10),
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          side: const BorderSide(color: accent),
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: line),
        ),
      ),
    );
  }
}