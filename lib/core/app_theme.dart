import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract class AppColors {
  static const Color background   = Color(0xFF000000);
  static const Color surface      = Color(0xFF111111);
  static const Color surfaceHigh  = Color(0xFF1C1C1C);
  static const Color border       = Color(0xFF2A2A2A);
  static const Color primary      = Color(0xFFFFD700); // oro Mister Group
  static const Color primaryDark  = Color(0xFFCC9900);
  static const Color onPrimary    = Color(0xFF000000);
  static const Color textPrimary  = Color(0xFFFFFFFF);
  static const Color textSecondary= Color(0xFF9E9E9E);
  static const Color textDisabled = Color(0xFF555555);
  static const Color success      = Color(0xFF4CAF50);
  static const Color error        = Color(0xFFE53935);
  static const Color warning      = Color(0xFFFF9800);
  static const Color info         = Color(0xFF2196F3);

  // Colores semánticos por tipo de cuenta
  static const Color activo     = Color(0xFF4CAF50);  // verde
  static const Color pasivo     = Color(0xFFE53935);  // rojo
  static const Color patrimonio = Color(0xFF9C27B0);  // morado
  static const Color ingreso    = Color(0xFF2196F3);  // azul
  static const Color egreso     = Color(0xFFFF9800);  // naranja
}

abstract class AppTheme {
  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.dark(
          surface: AppColors.surface,
          primary: AppColors.primary,
          onPrimary: AppColors.onPrimary,
          secondary: AppColors.primary,
          onSecondary: AppColors.onPrimary,
          error: AppColors.error,
          onSurface: AppColors.textPrimary,
        ),
        textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.background,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        cardTheme: CardTheme(
          color: AppColors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: AppColors.border,
          thickness: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.surfaceHigh,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide:
                const BorderSide(color: AppColors.primary, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.error),
          ),
          labelStyle:
              const TextStyle(color: AppColors.textSecondary, fontSize: 14),
          hintStyle:
              const TextStyle(color: AppColors.textDisabled, fontSize: 14),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            elevation: 0,
            padding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
            padding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: AppColors.surfaceHigh,
          labelStyle: const TextStyle(
              color: AppColors.textPrimary, fontSize: 12),
          side: const BorderSide(color: AppColors.border),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          elevation: 2,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.surfaceHigh,
          contentTextStyle: const TextStyle(color: AppColors.textPrimary),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          behavior: SnackBarBehavior.floating,
        ),
      );
}

// ─────────────────────────────────────────────────────────────
// Helpers de color por tipo de cuenta
// ─────────────────────────────────────────────────────────────

Color accountTypeColor(String type) => switch (type) {
      'ACTIVO'     => AppColors.activo,
      'PASIVO'     => AppColors.pasivo,
      'PATRIMONIO' => AppColors.patrimonio,
      'INGRESO'    => AppColors.ingreso,
      'EGRESO'     => AppColors.egreso,
      _            => AppColors.textSecondary,
    };

String accountTypeIcon(String type) => switch (type) {
      'ACTIVO'     => '📦',
      'PASIVO'     => '📄',
      'PATRIMONIO' => '💼',
      'INGRESO'    => '💰',
      'EGRESO'     => '💸',
      _            => '📊',
    };
