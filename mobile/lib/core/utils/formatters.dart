import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Fonctions de formatage partagées par tous les écrans.

final _dateTime = DateFormat('dd/MM HH:mm');
final _date = DateFormat('dd/MM/yyyy');
const _weekdays = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

String formatDateTime(DateTime d) => _dateTime.format(d);
String formatDate(DateTime d) => _date.format(d);

/// "sam. 7 nov. · 15:20" (sans dépendre des données de locale d'intl).
String formatLongDateTime(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// "dans 2 j 5 h", "dans 3 h 20", "dans 12 min" ; "Terminé" si la date est passée.
/// Calculé à l'affichage (pas de Timer permanent : économie de batterie).
String countdownLabel(DateTime start, {DateTime? now}) {
  final diff = start.difference(now ?? DateTime.now());
  if (diff.isNegative) return 'Terminé';
  if (diff.inDays >= 1) return 'dans ${diff.inDays} j ${diff.inHours % 24} h';
  if (diff.inHours >= 1) return 'dans ${diff.inHours} h ${(diff.inMinutes % 60).toString().padLeft(2, '0')}';
  return 'dans ${diff.inMinutes.clamp(1, 59)} min';
}

const _sessionLabels = {
  'PRACTICE': 'Essais libres',
  'SPRINT_QUALIFYING': 'Qualifications sprint',
  'SPRINT': 'Sprint',
  'QUALIFYING': 'Qualifications',
  'HYPERPOLE': 'Hyperpole',
  'RACE': 'Course',
};

String sessionLabel(String type) => _sessionLabels[type] ?? type;

const _seriesLabels = {'f1': 'F1', 'wec': 'WEC'};
String seriesLabel(String code) => _seriesLabels[code] ?? code.toUpperCase();

const _categoryLabels = {'HYPERCAR': 'Hypercar', 'LMGT3': 'LMGT3'};
String categoryLabel(String code) => _categoryLabels[code] ?? code;

/// "25" ou "12.5" : les demi-points existent (course raccourcie).
String formatPoints(double points) => points.toStringAsFixed(points % 1 == 0 ? 0 : 1);

/// Convertit "#FF8000" en Color.
Color hexColor(String hex) => Color(int.parse(hex.replaceFirst('#', ''), radix: 16) | 0xFF000000);
