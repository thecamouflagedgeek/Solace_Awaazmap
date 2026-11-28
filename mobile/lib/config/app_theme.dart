import 'package:flutter/material.dart';

final appTheme = ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF176C60),
    primary: const Color(0xFF176C60),
    secondary: const Color(0xFF172B4D),
    surface: Colors.white,
    onSurface: const Color(0xFF172B2A),
    error: const Color(0xFFB83939),
  ),
  scaffoldBackgroundColor: const Color(0xFFF7F9F8),
  appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF7F9F8)),
  materialTapTargetSize: MaterialTapTargetSize.padded,
  inputDecorationTheme: const InputDecorationTheme(
    border: OutlineInputBorder(),
  ),
);
