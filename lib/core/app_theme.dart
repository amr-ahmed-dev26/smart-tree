import 'package:flutter/material.dart';
import 'app_colors.dart';
class AppTheme {
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      surface: AppColors.bg,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AppColors.textDark,
    ),
    textTheme: const TextTheme(
      headlineSmall:
      TextStyle(fontWeight: FontWeight.w700, color: AppColors.textDark),
      titleLarge:
      TextStyle(fontWeight: FontWeight.w700, color: AppColors.textDark),
      titleMedium:
      TextStyle(fontWeight: FontWeight.w600, color: AppColors.textDark),
      bodyMedium: TextStyle(color: AppColors.textGrey),
    ),
  );

  static ThemeData get dark => ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: Brightness.dark),
    scaffoldBackgroundColor: const Color(0xFF101815),
    appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF101815), elevation: 0, surfaceTintColor: Colors.transparent),
  );
}

