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

typedef StandingsQuery = ({String series, String type});

/// Classements : réseau d'abord, dernière version connue si hors ligne.
final standingsProvider = FutureProvider.family<CachedResult<Map<String, dynamic>>, StandingsQuery>((ref, q) {
  ref.watch(lastSyncProvider); // recharge après chaque synchro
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
  String _type = 'drivers';

  @override
  Widget build(BuildContext context) {
    final standings = ref.watch(standingsProvider((series: _series, type: _type)));

    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: [
          SeriesSelector(value: _series, onChanged: (s) => setState(() => _series = s ?? 'f1')),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'drivers', label: Text('Pilotes')),
              ButtonSegment(value: 'teams', label: Text('Équipes')),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
            showSelectedIcon: false,
          ),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => refreshAll(ref),
          child: standings.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(children: const [
              SizedBox(height: 80),
              EmptyState(icon: Icons.wifi_off, message: 'Classement indisponible hors connexion\n(jamais consulté en ligne).'),
            ]),
            data: (result) => _StandingsList(data: result.data, series: _series, type: _type),
          ),
        ),
      ),
    ]);
  }
}

/// Nom court d'une manche pour les en-têtes de colonnes ("6 Hours of Imola" -> "Imola").
/// "Lone Star Le Mans" (Austin) devient "Lone Star" pour ne pas être confondu avec les 24 Heures du Mans.
String _shortRaceName(String name) => name
    .replaceAll(RegExp(r'^\d+ Hours of '), '')
    .replaceAll(RegExp(r' Le Mans$'), '')
    .replaceAll('Spa-Francorchamps', 'Spa')
    .replaceAll(RegExp(r' Grand Prix.*$'), '');

class _StandingsList extends ConsumerWidget {
  const _StandingsList({required this.data, required this.series, required this.type});

  /// Place minimale pour le rang, la voiture et les noms quand les manches sont en colonnes (comme fiawec.com).
  static const _minNameWidth = 380.0;

  final Map<String, dynamic> data;
  final String series;
  final String type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = (data['groups'] as List).cast<Map<String, dynamic>>();
    final rounds = (data['rounds'] as List? ?? const []).cast<Map<String, dynamic>>();
    final favorites = ref.watch(favoritesProvider);
    final favoritePrefix = type == 'drivers' ? 'driver' : 'team';
    // Photos des voitures (équipes) : lues dans le cache local, disponibles hors ligne.
    final teamCars = <int, EntryView?>{
      if (type == 'teams')
        for (final t in ref.watch(paddockProvider(series)).teams) t.id: t.showcaseCar,
    };

    if (groups.isEmpty) {
      return ListView(children: const [SizedBox(height: 80), EmptyState(icon: Icons.leaderboard, message: 'Aucun résultat cette saison.')]);
    }

    return LayoutBuilder(builder: (context, constraints) {
      // Colonnes par manche seulement si elles tiennent toutes (8 manches WEC : oui sur tablette ;
      // 23 Grands Prix : rarement) ; sinon le détail s'affiche en dépliant la ligne.
      final tableWidth = _minNameWidth + rounds.length * _roundWidth + _totalWidth;
      final wide = rounds.isNotEmpty && constraints.maxWidth >= tableWidth;
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        for (final group in groups) ...[
          if (group['category'] != 'OVERALL')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(categoryLabel(group['category'] as String), style: Theme.of(context).textTheme.titleMedium),
            ),
          if (wide) _RoundsHeader(rounds: rounds),
          for (final row in (group['standings'] as List).cast<Map<String, dynamic>>())
            _StandingRow(
              row: row,
              series: series,
              rounds: rounds,
              wide: wide,
              isDriver: type == 'drivers',
              isFavorite: _isFavorite(row, favorites, favoritePrefix),
              car: teamCars[row['id']],
            ),
        ],
      ]);
    });
  }

  /// Une ligne d'équipage est "favorite" si l'un de ses pilotes l'est.
  bool _isFavorite(Map<String, dynamic> row, Set<String> favorites, String prefix) {
    final ids = (row['drivers'] as List?)?.map((d) => (d as Map)['id']) ?? [row['id']];
    return ids.any((id) => favorites.contains('$prefix:$id'));
  }
}

/// Colonnes : rang | voiture | nom | points de chaque manche | total.
const _rankWidth = 48.0;
const _roundWidth = 58.0;
const _totalWidth = 64.0;

class _RoundsHeader extends StatelessWidget {
  const _RoundsHeader({required this.rounds});

  final List<Map<String, dynamic>> rounds;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.bold);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(children: [
        const Spacer(),
        for (final r in rounds)
          SizedBox(
            width: _roundWidth,
            child: Tooltip(
              message: r['name'] as String,
              child: Text(_shortRaceName(r['name'] as String), style: style, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis),
            ),
          ),
        SizedBox(width: _totalWidth, child: Text('Total', style: style, textAlign: TextAlign.end)),
      ]),
    );
  }
}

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

  final Map<String, dynamic> row;
  final String series;
  final List<Map<String, dynamic>> rounds;
  final bool wide;
  final bool isDriver; // ligne pilote (ou équipage WEC) plutôt qu'équipe
  final bool isFavorite;
  final EntryView? car; // voiture de l'équipe, pour sa photo

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = row['color'] as String? ?? '#888888';
    final carNumber = row['car_number'] as String?;
    final roundPoints = (row['round_points'] as Map?)?.cast<String, dynamic>() ?? const {};
    final points = formatPoints((row['points'] as num).toDouble());

    // WEC (pilotes et équipes) : le numéro de voiture accompagne toujours l'équipe, comme sur fiawec.com.
    final showNumber = series == 'wec' && carNumber != null;
    final leading = car != null
        ? CarImage(imagePath: car!.imagePath, teamColor: color, width: 76, height: 48)
        : showNumber
            ? _CarNumberBadge(numbers: carNumber, color: color)
            : null;

    final title = Row(children: [
      if (car == null && !showNumber) ...[TeamColorBar(color), const SizedBox(width: 8)],
      Flexible(child: Text(row['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis)),
      if (isFavorite) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.star, size: 16, color: Colors.amber.shade700)),
    ]);
    final subtitle = [
      if (isDriver) row['team'] as String?,
      if (!isDriver && showNumber) '#${carNumber.replaceAll(', ', ' #')}',
    ].whereType<String>().join(' · ');

    final rank = SizedBox(width: _rankWidth, child: CircleAvatar(radius: 16, child: Text('${row['rank']}', style: const TextStyle(fontSize: 13))));

    if (wide) {
      return Container(
        color: isFavorite ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [
          rank,
          if (leading != null) ...[leading, const SizedBox(width: 12)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title,
              if (subtitle.isNotEmpty) Text(subtitle, style: theme.textTheme.bodySmall),
            ]),
          ),
          for (final r in rounds)
            SizedBox(
              width: _roundWidth,
              child: Text(_roundCell(roundPoints['${r['round']}']), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
            ),
          SizedBox(width: _totalWidth, child: Text(points, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.bold))),
        ]),
      );
    }

    // Téléphone : total à droite, détail par manche en dépliant la ligne.
    return ExpansionTile(
      leading: Row(mainAxisSize: MainAxisSize.min, children: [rank, if (leading != null) leading]),
      title: title,
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Text('$points pts', style: const TextStyle(fontWeight: FontWeight.bold)),
      backgroundColor: isFavorite ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
      collapsedBackgroundColor: isFavorite ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedAlignment: Alignment.centerLeft,
      children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final r in rounds)
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text('${_shortRaceName(r['name'] as String)} ${_roundCell(roundPoints['${r['round']}'])}'),
            ),
        ]),
      ],
    );
  }

  /// Points d'une manche : "–" si la voiture / le pilote n'y a pas marqué de résultat.
  static String _roundCell(dynamic points) => points == null ? '–' : formatPoints((points as num).toDouble());
}

/// Pastille "#8" à la couleur de l'équipe (plusieurs numéros possibles pour une équipe : "#15 #20").
class _CarNumberBadge extends StatelessWidget {
  const _CarNumberBadge({required this.numbers, required this.color});

  final String numbers;
  final String color;

  @override
  Widget build(BuildContext context) {
    final background = hexColor(color);
    final onBackground = background.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Container(
      constraints: const BoxConstraints(minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6)),
      child: Text(
        numbers.split(', ').map((n) => '#$n').join(' '),
        textAlign: TextAlign.center,
        style: TextStyle(color: onBackground, fontWeight: FontWeight.w800),
      ),
    );
  }
}
