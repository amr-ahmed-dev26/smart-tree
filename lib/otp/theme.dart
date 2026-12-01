import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  AppColors._();

  static const black = Color(0xFF000000);
  static const field = Color(0xFF1C1C1E);
  static const fieldBorder = Color(0xFF2A2A2C);
  static const grey = Color(0xFF8E8E93);
  static const yellow = Color(0xFFF4D35E);
  static const gold = Color(0xFFE2B84B);
  static const badgeYellow = Color(0xFFF7E083);
  static const amber = Color(0xFFFBB817);
  static const green = Color(0xFF22C55E);
  static const error = Color(0xFFEF4444);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.black,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.yellow,
      surface: AppColors.black,
    ),
  );

  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme),
  );
}