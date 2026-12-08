// prediction_form_page.dart — formulaire de pronostic.
//
// Champs : podium (1er, 2e, 3e : obligatoires), pole position (facultative)
// et, en WEC, vainqueur de la catégorie LMGT3 (facultatif).
// Fonctionne hors connexion : le pronostic est alors mis en attente sur le téléphone.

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

class PredictionFormPage extends ConsumerStatefulWidget {
  const PredictionFormPage({super.key, required this.league, required this.race});

  final League league;
  final RaceView race;

  @override
  ConsumerState<PredictionFormPage> createState() => _PredictionFormPageState();
}

/// Description d'un champ du formulaire.
class _PickField {
  const _PickField({required this.label, required this.required, required this.category});

  final String label;
  final bool required; // obligatoire ?
  final String? category; // catégorie des voitures proposées (null en F1 = toutes)
}

class _PredictionFormPageState extends ConsumerState<PredictionFormPage> {
  final _formKey = GlobalKey<FormState>();

  // `late` : calculé au premier usage (on a alors accès à `widget`).
  late final bool _isWec = widget.race.series == 'wec';

  // En WEC, le podium et la pole se jouent en Hypercar (même règle que sur le serveur).
  late final String? _mainCategory = _isWec ? 'HYPERCAR' : null;

  // Les champs, dans l'ordre : index 0, 1, 2 = podium ; 3 = pole ; 4 = vainqueur LMGT3 (WEC).
  late final List<_PickField> _fields = [
    _PickField(label: '1er', required: true, category: _mainCategory),
    _PickField(label: '2e', required: true, category: _mainCategory),
    _PickField(label: '3e', required: true, category: _mainCategory),
    _PickField(label: 'Pole position (bonus)', required: false, category: _mainCategory),
    if (_isWec) const _PickField(label: 'Vainqueur LMGT3 (bonus catégorie)', required: false, category: 'LMGT3'),
  ];

  // Voiture choisie pour chaque champ (id), null = rien de choisi.
  late final List<int?> _picks = List.filled(_fields.length, null);

  bool _sending = false; // envoi en cours
  bool _loading = true; // chargement du pronostic existant

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  /// Pré-remplit avec le pronostic déjà envoyé (ou en attente) : on le modifie au lieu de tout ressaisir.
  Future<void> _loadExisting() async {
    final draft = await ref.read(predictionsRepositoryProvider).existing(widget.league.id, widget.race.race.id);
    if (!mounted) return;
    setState(() {
      if (draft != null) {
        _picks[0] = draft.p1;
        _picks[1] = draft.p2;
        _picks[2] = draft.p3;
        _picks[3] = draft.pole;
        if (_isWec) _picks[4] = draft.classWinner;
      }
      _loading = false;
    });
  }

  /// Validation d'une place du podium : obligatoire, et une voiture ne peut y être qu'une fois.
  String? _validatePodium(int index) {
    final value = _picks[index];
    if (value == null) return 'Obligatoire';
    for (var other = 0; other < 3; other++) {
      if (other != index && _picks[other] == value) return 'Déjà choisi';
    }
    return null;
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

    // On récupère le messager AVANT l'attente : après pop(), le context de cette page n'existe plus.
    final messenger = ScaffoldMessenger.of(context);
    try {
      final outcome = await ref.read(predictionsRepositoryProvider).submit(draft);
      final message = outcome == SubmitOutcome.sent
          ? 'Pronostic enregistré ✔'
          : 'Hors connexion : pronostic enregistré sur le téléphone, il sera envoyé à la prochaine synchronisation.';
      messenger.showSnackBar(SnackBar(content: Text(message)));
      if (mounted) Navigator.of(context).pop();
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Liste déroulante pour le champ numéro `index`.
  Widget _pickDropdown(int index, List<EntryView> cars) {
    final field = _fields[index];
    final isPodium = index < 3;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DropdownButtonFormField<int>(
        initialValue: _picks[index],
        isExpanded: true,
        items: [
          if (!field.required) const DropdownMenuItem<int>(value: null, child: Text('Aucune')),
          for (final car in cars)
            DropdownMenuItem<int>(value: car.id, child: Text(car.label, overflow: TextOverflow.ellipsis)),
        ],
        decoration: InputDecoration(labelText: field.label, border: const OutlineInputBorder()),
        validator: isPodium ? (_) => _validatePodium(index) : null,
        onChanged: (value) => setState(() => _picks[index] = value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(racesRepositoryProvider);
    final seasonId = widget.race.race.seasonId;

    // Voitures proposées, par catégorie utilisée (une seule liste en F1).
    final carsByCategory = <String?, List<EntryView>>{};
    for (final field in _fields) {
      carsByCategory.putIfAbsent(field.category, () => repo.getEntries(seasonId, category: field.category));
    }
    final noCars = carsByCategory.values.every((list) => list.isEmpty);

    // Contenu principal : chargement, message d'erreur, ou les listes déroulantes.
    final List<Widget> fields;
    if (_loading) {
      fields = [const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))];
    } else if (noCars) {
      fields = [const EmptyState(icon: Icons.sync_problem, message: 'Liste des engagés absente du cache. Synchronisez en ligne.')];
    } else {
      fields = [
        for (var i = 0; i < _fields.length; i++) _pickDropdown(i, carsByCategory[_fields[i].category]!),
      ];
    }

    final bonusText = _isWec ? ', 5 pts pour le vainqueur LMGT3' : '';

    return Scaffold(
      appBar: AppBar(title: Text(widget.race.race.name)),
      body: ResponsiveBody(
        maxWidth: 560,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Ligue ${widget.league.name}', style: Theme.of(context).textTheme.titleMedium),
              Text('Clôture : ${formatDateTime(widget.race.predictionDeadline)}'),
              if (_isWec) const Text('Podium et pole : catégorie Hypercar.'),
              const SizedBox(height: 24),
              ...fields,
              FilledButton.icon(
                onPressed: _sending || _loading || noCars ? null : _submit,
                icon: const Icon(Icons.send),
                label: const Text('Valider mon pronostic'),
              ),
              const SizedBox(height: 12),
              Text(
                'Barème : 10 pts par place exacte, 3 pts si sur le podium à une autre place, '
                '5 pts pour la pole$bonusText.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
