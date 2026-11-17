import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../leagues/leagues_repository.dart';
import '../races/race_models.dart';
import 'predictions_repository.dart';

/// Saisie d'un pronostic : podium (obligatoire) + pole position (facultative)
/// + en WEC, vainqueur de la catégorie LMGT3 (facultatif, "catégorie gagnante").
/// Fonctionne hors connexion : le pronostic est alors mis en file d'attente.
class PredictionFormPage extends ConsumerStatefulWidget {
  const PredictionFormPage({super.key, required this.league, required this.race});

  final League league;
  final RaceView race;

  @override
  ConsumerState<PredictionFormPage> createState() => _PredictionFormPageState();
}

/// Un champ du formulaire : libellé, obligatoire ou non, et catégorie de voitures proposées.
typedef _Pick = ({String label, bool required, String? category});

class _PredictionFormPageState extends ConsumerState<PredictionFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final bool _isWec = widget.race.series == 'wec';
  // En WEC, podium et pole se jouent en Hypercar (catégorie reine) ; même règle que le serveur.
  late final String? _mainCategory = _isWec ? 'HYPERCAR' : null;
  late final List<_Pick> _fields = [
    (label: '1er', required: true, category: _mainCategory),
    (label: '2e', required: true, category: _mainCategory),
    (label: '3e', required: true, category: _mainCategory),
    (label: 'Pole position (bonus)', required: false, category: _mainCategory),
    if (_isWec) (label: 'Vainqueur LMGT3 (bonus catégorie)', required: false, category: 'LMGT3'),
  ];
  late final List<int?> _picks = List.filled(_fields.length, null);
  bool _sending = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  /// Pré-remplit avec le pronostic déjà envoyé (ou en attente) : modifier plutôt que tout ressaisir.
  Future<void> _loadExisting() async {
    final draft = await ref.read(predictionsRepositoryProvider).existing(widget.league.id, widget.race.race.id);
    if (!mounted) return;
    setState(() {
      if (draft != null) {
        _picks.setAll(0, [draft.p1, draft.p2, draft.p3, draft.pole, if (_isWec) draft.classWinner]);
      }
      _loading = false;
    });
  }

  /// Une voiture ne peut apparaître qu'une fois sur le podium.
  String? _validatePodium(int index) {
    final value = _picks[index];
    if (value == null) return 'Obligatoire';
    final duplicate = [0, 1, 2].any((i) => i != index && _picks[i] == value);
    return duplicate ? 'Déjà choisi' : null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _sending = true);
    final draft = PredictionDraft(
      leagueId: widget.league.id,
      raceId: widget.race.race.id,
      p1: _picks[0]!,
      p2: _picks[1]!,
      p3: _picks[2]!,
      pole: _picks[3],
      classWinner: _isWec ? _picks[4] : null,
    );
    final messenger = ScaffoldMessenger.of(context);
    try {
      final outcome = await ref.read(predictionsRepositoryProvider).submit(draft);
      messenger.showSnackBar(SnackBar(
        content: Text(outcome == SubmitOutcome.sent
            ? 'Pronostic enregistré ✔'
            : 'Hors connexion : pronostic enregistré sur le téléphone, il sera envoyé à la prochaine synchronisation.'),
      ));
      if (mounted) Navigator.of(context).pop();
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(racesRepositoryProvider);
    final seasonId = widget.race.race.seasonId;
    // Une liste de voitures par catégorie utilisée (une seule en F1).
    final entriesByCategory = {
      for (final category in _fields.map((f) => f.category).toSet()) category: repo.getEntries(seasonId, category: category),
    };
    final noEntries = entriesByCategory.values.every((list) => list.isEmpty);

    return Scaffold(
      appBar: AppBar(title: Text(widget.race.race.name)),
      body: ResponsiveBody(
        maxWidth: 560,
        child: Form(
          key: _formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('Ligue ${widget.league.name}', style: Theme.of(context).textTheme.titleMedium),
            Text('Clôture : ${formatDateTime(widget.race.predictionDeadline)}'),
            if (_isWec) const Text('Podium et pole : catégorie Hypercar.'),
            const SizedBox(height: 24),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            else if (noEntries)
              const EmptyState(icon: Icons.sync_problem, message: 'Liste des engagés absente du cache. Synchronisez en ligne.')
            else
              for (var i = 0; i < _fields.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DropdownButtonFormField<int>(
                    initialValue: _picks[i],
                    isExpanded: true,
                    items: [
                      if (!_fields[i].required) const DropdownMenuItem<int>(value: null, child: Text('Aucune')),
                      for (final e in entriesByCategory[_fields[i].category]!)
                        DropdownMenuItem<int>(value: e.id, child: Text(e.label, overflow: TextOverflow.ellipsis)),
                    ],
                    decoration: InputDecoration(labelText: _fields[i].label, border: const OutlineInputBorder()),
                    validator: i < 3 ? (_) => _validatePodium(i) : null,
                    onChanged: (v) => setState(() => _picks[i] = v),
                  ),
                ),
            FilledButton.icon(
              onPressed: _sending || _loading || noEntries ? null : _submit,
              icon: const Icon(Icons.send),
              label: const Text('Valider mon pronostic'),
            ),
            const SizedBox(height: 12),
            Text(
              'Barème : 10 pts par place exacte, 3 pts si sur le podium à une autre place, 5 pts pour la pole'
              '${_isWec ? ', 5 pts pour le vainqueur LMGT3' : ''}.',
            ),
          ]),
        ),
      ),
    );
  }
}
