import 'package:flutter/material.dart';

class AppColors {
  static const navy = Color(0xFF0B3A7C);
  static const fieldBorder = Color(0xFFC9D3E0);
  static const hint = Color(0xFF9AA5B5);
  static const text = Color(0xFF0F172A);
  static const surface = Colors.white;
}

ThemeData buildTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(seedColor: AppColors.navy),
  scaffoldBackgroundColor: Colors.white,
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    hintStyle: const TextStyle(color: AppColors.hint),
    contentPadding:
    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.navy, width: 1.5),
    ),
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: AppColors.navy,
    surfaceTintColor: Colors.transparent,
    indicatorColor: Colors.white.withValues(alpha: 0.2),
    iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
        color: states.contains(WidgetState.selected)
            ? Colors.white
            : Colors.white70,
      ),
    ),
    labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: states.contains(WidgetState.selected)
            ? Colors.white
            : Colors.white70,
      ),
    ),
  ),
);