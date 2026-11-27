import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF0A0E13);
  static const card = Color(0xFF121821);
  static const card2 = Color(0xFF19212C);
  static const line = Color(0xFF243041);
  static const text = Color(0xFFE7EDF4);
  static const muted = Color(0xFF8A97A8);
  static const faint = Color(0xFF5B6778);
  static const green = Color(0xFF19C37D);
  static const red = Color(0xFFF0475A);
  static const amber = Color(0xFFF2B33D);
  static const blue = Color(0xFF4C8DFF);
  static const greenBg = Color(0x2619C37D);
  static const redBg = Color(0x26F0475A);
  static const amberBg = Color(0x26F2B33D);
  static const blueBg = Color(0x264C8DFF);
}

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.green,
      secondary: AppColors.blue,
      surface: AppColors.card,
      error: AppColors.red,
    ),
  );
}

/// Text style for prices and numbers (digits line up in columns).
TextStyle numStyle({double size = 14, Color color = AppColors.text, FontWeight weight = FontWeight.w600}) {
  return TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

const TextStyle mutedSmall = TextStyle(fontSize: 12, color: AppColors.muted);
const TextStyle labelTiny = TextStyle(fontSize: 10.5, color: AppColors.muted, letterSpacing: 0.8, fontWeight: FontWeight.w600);
const TextStyle bodyText = TextStyle(fontSize: 13.5, color: AppColors.text, height: 1.35);
const TextStyle titleText = TextStyle(fontSize: 17, color: AppColors.text, fontWeight: FontWeight.w700);
