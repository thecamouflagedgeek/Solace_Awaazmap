import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const ivory = Color(0xfffaf7ee);
const paper = Color(0xfffffbf4);
const ink = Color(0xff151619);
const gold = Color(0xffffc323);
const honey = Color(0xffffdf75);
const emergencyRed = Color(0xffa52229);

const appSystemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: ivory,
  systemNavigationBarIconBrightness: Brightness.dark,
);

final appTheme = ThemeData(
  fontFamily: 'Manrope',
  colorScheme: ColorScheme.fromSeed(
    seedColor: gold,
    surface: ivory,
    primary: ink,
    onPrimary: Colors.white,
    secondary: gold,
    onSecondary: ink,
    error: emergencyRed,
  ),
  scaffoldBackgroundColor: ivory,
  appBarTheme: const AppBarTheme(
    systemOverlayStyle: appSystemBars,
    backgroundColor: ivory,
    foregroundColor: ink,
    centerTitle: true,
    titleTextStyle: TextStyle(
      color: ink,
      fontSize: 21,
      fontWeight: FontWeight.w800,
    ),
  ),
  textTheme: const TextTheme(
    headlineLarge: TextStyle(
      fontSize: 37,
      fontWeight: FontWeight.w900,
      height: 1.08,
      letterSpacing: -1.3,
    ),
    headlineSmall: TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w800,
      height: 1.1,
    ),
    titleMedium: TextStyle(fontWeight: FontWeight.w800),
  ),
  materialTapTargetSize: MaterialTapTargetSize.padded,
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 52),
      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: paper,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: const BorderSide(color: Color(0xffe3d9c8)),
    ),
  ),
);
