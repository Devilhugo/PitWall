// formatters.dart — petites fonctions de mise en forme (dates, libellés, points, couleurs)
// utilisées par tous les écrans.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

// ---------------------------------------------------------------------------
// Dates
// ---------------------------------------------------------------------------

final _dateTimeFormat = DateFormat('dd/MM HH:mm');
final _dateFormat = DateFormat('dd/MM/yyyy');
const _weekdays = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

/// "07/11 15:20"
String formatDateTime(DateTime d) => _dateTimeFormat.format(d);

/// "07/11/2026"
String formatDate(DateTime d) => _dateFormat.format(d);

/// Ajoute un zéro devant les nombres à un chiffre : 7 → "07".
String _twoDigits(int n) => n.toString().padLeft(2, '0');

/// "sam. 7 nov. · 15:20" (écrit à la main pour ne pas dépendre des données de langue d'intl).
String formatLongDateTime(DateTime d) {
  final weekday = _weekdays[d.weekday - 1]; // weekday va de 1 (lundi) à 7 (dimanche)
  final month = _months[d.month - 1];
  return '$weekday ${d.day} $month · ${_twoDigits(d.hour)}:${_twoDigits(d.minute)}';
}

/// Compte à rebours : "dans 2 j 5 h", "dans 3 h 20", "dans 12 min" ; "Terminé" si la date est passée.
/// Il est calculé à l'affichage (pas de minuterie permanente, pour économiser la batterie).
String countdownLabel(DateTime start, {DateTime? now}) {
  final remaining = start.difference(now ?? DateTime.now());
  if (remaining.isNegative) return 'Terminé';
  if (remaining.inDays >= 1) {
    return 'dans ${remaining.inDays} j ${remaining.inHours % 24} h';
  }
  if (remaining.inHours >= 1) {
    return 'dans ${remaining.inHours} h ${_twoDigits(remaining.inMinutes % 60)}';
  }
  final minutes = remaining.inMinutes.clamp(1, 59); // jamais "dans 0 min"
  return 'dans $minutes min';
}

// ---------------------------------------------------------------------------
// Libellés
// ---------------------------------------------------------------------------

const _sessionLabels = {
  'PRACTICE': 'Essais libres',
  'SPRINT_QUALIFYING': 'Qualifications sprint',
  'SPRINT': 'Sprint',
  'QUALIFYING': 'Qualifications',
  'HYPERPOLE': 'Hyperpole',
  'RACE': 'Course',
};

/// 'QUALIFYING' → 'Qualifications' (le code tel quel s'il est inconnu).
String sessionLabel(String type) => _sessionLabels[type] ?? type;

const _seriesLabels = {'f1': 'F1', 'wec': 'WEC'};

/// 'wec' → 'WEC'
String seriesLabel(String code) => _seriesLabels[code] ?? code.toUpperCase();

const _categoryLabels = {'HYPERCAR': 'Hypercar', 'LMGT3': 'LMGT3'};

/// 'HYPERCAR' → 'Hypercar'
String categoryLabel(String code) => _categoryLabels[code] ?? code;

// ---------------------------------------------------------------------------
// Nombres et couleurs
// ---------------------------------------------------------------------------

/// 25.0 → "25" ; 12.5 → "12.5" (les demi-points existent quand une course est raccourcie).
String formatPoints(double points) {
  final isWholeNumber = points % 1 == 0;
  return points.toStringAsFixed(isWholeNumber ? 0 : 1);
}

/// "#FF8000" → Color(0xFFFF8000) (on ajoute FF devant pour une couleur opaque).
Color hexColor(String hex) {
  final rgb = int.parse(hex.replaceFirst('#', ''), radix: 16);
  return Color(rgb | 0xFF000000);
}
