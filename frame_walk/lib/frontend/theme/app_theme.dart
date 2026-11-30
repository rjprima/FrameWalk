import 'package:flutter/material.dart';

// Theme to be used for entire app
class AppTheme {
  // these colors can be accessed by importing this file and then doing AppTheme.colorName
  static const teal = Color(0xFF195B50);
  static const cream = Color(0xFFFAF8F2);
  static const black = Color(0xFF171717);
  static const lightGreen = Color(0xFFE2E9DF);

  // these text styles/other theme data can be accessed by using Theme.of(context)
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: cream,
      colorScheme: ColorScheme.fromSeed(seedColor: teal, surface: cream),
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          // For landing page title
          fontSize: 48,
          fontWeight: FontWeight.bold,
          color: black,
        ),
        headlineMedium: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.bold,
          color: black,
        ),
        titleLarge: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: black,
        ),
        bodySmall: TextStyle(fontSize: 16),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 55),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(),
      ),
    );
  }
}
