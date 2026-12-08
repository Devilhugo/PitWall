// standings_page.dart — l'onglet "Classements" (pilotes ou équipes, F1 ou WEC).
//
// Les données viennent de GET /standings/:series (réseau d'abord, dernière version connue hors ligne).
// Affichage :
//  - grand écran : les points de chaque manche en colonnes, comme sur fiawec.com ;
//  - téléphone   : le total à droite, et le détail par manche en dépliant la ligne.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media/car_image.dart';
import '../../core/network/cached_api.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../paddock/favorites.dart';
import '../paddock/profile_views.dart';
import '../races/race_models.dart';

/// Paramètres d'un classement : championnat ('f1'/'wec') et type ('drivers'/'teams').
typedef StandingsQuery = ({String series, String type});

/// Un classement. La réponse JSON est gardée telle quelle (Map) :
/// { groups: [{ category, standings: [lignes…] }], rounds: [{ round, name }] }
final standingsProvider = FutureProvider.family<CachedResult<Map<String, dynamic>>, StandingsQuery>((ref, q) {
  ref.watch(lastSyncProvider); // recharge après chaque synchronisation
  final year = ref.watch(racesRepositoryProvider).latestYear(q.series) ?? DateTime.now().year;
  return ref.watch(cachedApiProvider).get(
        '/standings/${q.series}',
        query: {'year': year, 'type': q.type},
        parse: (json) => json as Map<String, dynamic>,
      );
});

class StandingsPage extends ConsumerStatefulWidget {
  const StandingsPage({super.key});

  @override
  ConsumerState<StandingsPage> createState() => _StandingsPageState();
}

class _StandingsPageState extends ConsumerState<StandingsPage> {
  String _series = 'f1';
  String _type = 'drivers'; // 'drivers' ou 'teams'

  @override
  Widget build(BuildContext context) {
    final standings = ref.watch(standingsProvider((series: _series, type: _type)));

    final Widget content = standings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => ListView(
        children: const [
          SizedBox(height: 80),
          EmptyState(icon: Icons.wifi_off, message: 'Classement indisponible hors connexion\n(jamais consulté en ligne).'),
        ],
      ),
      data: (result) => _StandingsList(data: result.data, series: _series, type: _type),
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              SeriesSelector(value: _series, onChanged: (s) => setState(() => _series = s ?? 'f1')),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'drivers', label: Text('Pilotes')),
                  ButtonSegment(value: 'teams', label: Text('Équipes')),
                ],
                selected: {_type},
                onSelectionChanged: (selection) => setState(() => _type = selection.first),
                showSelectedIcon: false,
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(onRefresh: () => refreshAll(ref), child: content),
        ),
      ],
    );
  }
}

/// Nom court d'une manche pour les en-têtes de colonnes : "6 Hours of Imola" → "Imola".
/// "Lone Star Le Mans" (Austin) devient "Lone Star", pour ne pas le confondre avec les 24 Heures du Mans.
String _shortRaceName(String name) {
  return name
      .replaceAll(RegExp(r'^\d+ Hours of '), '')
      .replaceAll(RegExp(r' Le Mans$'), '')
      .replaceAll('Spa-Francorchamps', 'Spa')
      .replaceAll(RegExp(r' Grand Prix.*$'), '');
}

// Largeurs des colonnes en mode "grand écran" : rang | voiture + nom | une colonne par manche | total
const _rankWidth = 48.0;
const _roundWidth = 58.0;
const _totalWidth = 64.0;

class _StandingsList extends ConsumerWidget {
  const _StandingsList({required this.data, required this.series, required this.type});

  /// Place minimale pour le rang, la voiture et les noms quand les manches sont en colonnes.
  static const _minNameWidth = 380.0;

  final Map<String, dynamic> data;
  final String series;
  final String type;

  /// Une ligne est "favorite" si son id est dans les favoris.
  /// Pour une ligne d'équipage WEC (plusieurs pilotes), il suffit qu'UN des pilotes soit favori.
  bool _isFavorite(Map<String, dynamic> row, Set<String> favorites, String prefix) {
    final crew = row['drivers'] as List?;
    final ids = crew == null ? [row['id']] : crew.map((driver) => (driver as Map)['id']);
    return ids.any((id) => favorites.contains('$prefix:$id'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = (data['groups'] as List).cast<Map<String, dynamic>>();
    final rounds = (data['rounds'] as List? ?? const []).cast<Map<String, dynamic>>();
    final favorites = ref.watch(favoritesProvider);
    final isDriver = type == 'drivers';
    final favoritePrefix = isDriver ? 'driver' : 'team';

    // Classement des équipes : la photo d'une de leurs voitures (lue dans le cache, donc dispo hors ligne).
    final teamCars = <int, EntryView?>{};
    if (!isDriver) {
      for (final team in ref.watch(paddockProvider(series)).teams) {
        teamCars[team.id] = team.showcaseCar;
      }
    }

    if (groups.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 80),
          EmptyState(icon: Icons.leaderboard, message: 'Aucun résultat cette saison.'),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Colonnes par manche seulement si TOUTES tiennent à l'écran
        // (8 manches WEC : oui sur tablette ; 23 Grands Prix : rarement).
        final tableWidth = _minNameWidth + rounds.length * _roundWidth + _totalWidth;
        final wide = rounds.isNotEmpty && constraints.maxWidth >= tableWidth;

        final children = <Widget>[];
        for (final group in groups) {
          // Titre de catégorie en WEC (en F1, un seul groupe "OVERALL" sans titre)
          if (group['category'] != 'OVERALL') {
            children.add(Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(categoryLabel(group['category'] as String), style: Theme.of(context).textTheme.titleMedium),
            ));
          }
          if (wide) children.add(_RoundsHeader(rounds: rounds));

          for (final row in (group['standings'] as List).cast<Map<String, dynamic>>()) {
            children.add(_StandingRow(
              row: row,
              series: series,
              rounds: rounds,
              wide: wide,
              isDriver: isDriver,
              isFavorite: _isFavorite(row, favorites, favoritePrefix),
              car: teamCars[row['id']],
            ));
          }
        }

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: children);
      },
    );
  }
}

/// Ligne d'en-tête des colonnes (grand écran) : noms courts des manches + "Total".
class _RoundsHeader extends StatelessWidget {
  const _RoundsHeader({required this.rounds});

  final List<Map<String, dynamic>> rounds;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.bold);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          const Spacer(), // pousse les colonnes vers la droite
          for (final round in rounds)
            SizedBox(
              width: _roundWidth,
              child: Tooltip(
                message: round['name'] as String, // nom complet au survol / appui long
                child: Text(
                  _shortRaceName(round['name'] as String),
                  style: style,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          SizedBox(width: _totalWidth, child: Text('Total', style: style, textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}

/// Une ligne du classement.
class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.row,
    required this.series,
    required this.rounds,
    required this.wide,
    required this.isDriver,
    required this.isFavorite,
    this.car,
  });

  final Map<String, dynamic> row; // la ligne JSON renvoyée par le serveur
  final String series;
  final List<Map<String, dynamic>> rounds;
  final bool wide; // mode colonnes (grand écran)
  final bool isDriver; // ligne pilote (ou équipage WEC) plutôt qu'équipe
  final bool isFavorite;
  final EntryView? car; // voiture de l'équipe, pour sa photo

  /// Points d'une manche : "–" si rien n'a été marqué.
  static String _roundCell(dynamic points) {
    if (points == null) return '–';
    return formatPoints((points as num).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = row['color'] as String? ?? '#888888';
    final carNumber = row['car_number'] as String?; // ex. "8", ou "15, 20" pour une équipe
    final roundPoints = (row['round_points'] as Map?)?.cast<String, dynamic>() ?? const {};
    final points = formatPoints((row['points'] as num).toDouble());
    final highlight = isFavorite ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null;

    // WEC : le numéro de voiture accompagne toujours la ligne, comme sur fiawec.com.
    final showNumber = series == 'wec' && carNumber != null;

    // À gauche : la photo (équipes), sinon le numéro (WEC), sinon rien.
    Widget? leading;
    if (car != null) {
      leading = CarImage(imagePath: car!.imagePath, teamColor: color, width: 76, height: 48);
    } else if (showNumber) {
      leading = _CarNumberBadge(numbers: carNumber, color: color);
    }

    final title = Row(
      children: [
        if (leading == null) ...[TeamColorBar(color), const SizedBox(width: 8)],
        Flexible(child: Text(row['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis)),
        if (isFavorite)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Icon(Icons.star, size: 16, color: Colors.amber.shade700),
          ),
      ],
    );

    // Sous-titre : l'équipe (ligne pilote), ou les numéros "#15 #20" (ligne équipe WEC).
    String subtitle = '';
    if (isDriver) {
      subtitle = row['team'] as String? ?? '';
    } else if (showNumber) {
      subtitle = '#${carNumber.replaceAll(', ', ' #')}';
    }

    final rank = SizedBox(
      width: _rankWidth,
      child: CircleAvatar(radius: 16, child: Text('${row['rank']}', style: const TextStyle(fontSize: 13))),
    );

    // --- Grand écran : une ligne avec une colonne par manche ---
    if (wide) {
      return Container(
        color: highlight,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            rank,
            if (leading != null) ...[leading, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  if (subtitle.isNotEmpty) Text(subtitle, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            for (final round in rounds)
              SizedBox(
                width: _roundWidth,
                child: Text(
                  _roundCell(roundPoints['${round['round']}']),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            SizedBox(
              width: _totalWidth,
              child: Text(points, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    }

    // --- Téléphone : total à droite, détail par manche en dépliant la ligne ---
    return ExpansionTile(
      leading: Row(mainAxisSize: MainAxisSize.min, children: [rank, if (leading != null) leading]),
      title: title,
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Text('$points pts', style: const TextStyle(fontWeight: FontWeight.bold)),
      backgroundColor: highlight,
      collapsedBackgroundColor: highlight,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedAlignment: Alignment.centerLeft,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final round in rounds)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text('${_shortRaceName(round['name'] as String)} ${_roundCell(roundPoints['${round['round']}'])}'),
              ),
          ],
        ),
      ],
    );
  }
}

/// Pastille "#8" à la couleur de l'équipe (une équipe peut avoir plusieurs numéros : "#15 #20").
class _CarNumberBadge extends StatelessWidget {
  const _CarNumberBadge({required this.numbers, required this.color});

  final String numbers; // "8" ou "15, 20"
  final String color;

  @override
  Widget build(BuildContext context) {
    final background = hexColor(color);
    // Texte noir sur fond clair, blanc sur fond foncé, pour rester lisible.
    final textColor = background.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    final label = numbers.split(', ').map((n) => '#$n').join(' ');

    return Container(
      constraints: const BoxConstraints(minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6)),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(color: textColor, fontWeight: FontWeight.w800),
      ),
    );
  }
}
