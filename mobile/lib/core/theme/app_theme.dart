// app_theme.dart — couleurs de l'application.
//
// Material 3 sait fabriquer toute une palette (boutons, fonds, textes…) à partir d'UNE couleur.
// On génère un thème clair et un thème sombre (le sombre consomme moins sur les écrans OLED).

import 'package:flutter/material.dart';

class AppTheme {
  const AppTheme._();

  static const _seedColor = Color(0xFFD32F2F); // rouge

  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: _seedColor, brightness: brightness),
      cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6)),
    );
  }
}
