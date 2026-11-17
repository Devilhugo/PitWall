import 'package:flutter/material.dart';

/// Thèmes clair et sombre générés à partir d'une seule couleur (Material 3).
/// Le thème sombre réduit la consommation sur les écrans OLED.
class AppTheme {
  const AppTheme._();

  static const _seed = Color(0xFFD32F2F);

  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: brightness),
        cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6)),
      );
}
