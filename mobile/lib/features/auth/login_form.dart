// login_form.dart — formulaire de connexion / inscription.
// Un seul widget avec deux modes : on passe de l'un à l'autre avec le bouton du bas.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';

class LoginForm extends ConsumerStatefulWidget {
  const LoginForm({super.key});

  @override
  ConsumerState<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends ConsumerState<LoginForm> {
  final _formKey = GlobalKey<FormState>(); // permet de lancer la validation de tous les champs

  // Un "controller" contient le texte saisi dans un champ.
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();

  bool _registerMode = false; // false = connexion, true = inscription
  bool _loading = false; // vrai pendant l'appel au serveur (bouton désactivé)

  @override
  void dispose() {
    // Les controllers doivent être libérés quand le widget disparaît.
    _email.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // validate() appelle le "validator" de chaque champ ; on s'arrête si l'un d'eux renvoie une erreur.
    if (!_formKey.currentState!.validate()) return;

    setState(() => _loading = true);
    final auth = ref.read(authRepositoryProvider);
    try {
      if (_registerMode) {
        await auth.register(email: _email.text.trim(), username: _username.text.trim(), password: _password.text);
      } else {
        await auth.login(email: _email.text.trim(), password: _password.text);
      }
      // Connecté : on recalcule isLoggedInProvider, l'onglet affiche alors la liste des ligues.
      ref.invalidate(isLoggedInProvider);
    } on DioException catch (e) {
      // `mounted` : le widget est-il encore à l'écran ? (l'utilisateur a pu changer de page entre-temps)
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Règles de validation : renvoient un message d'erreur, ou null si c'est bon.
  String? _validateEmail(String? value) {
    return (value ?? '').contains('@') ? null : 'Email invalide';
  }

  String? _validateUsername(String? value) {
    return (value ?? '').trim().length >= 3 ? null : '3 caractères minimum';
  }

  String? _validatePassword(String? value) {
    return (value ?? '').length >= 8 ? null : '8 caractères minimum';
  }

  @override
  Widget build(BuildContext context) {
    final Widget buttonContent;
    if (_loading) {
      buttonContent = const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2));
    } else {
      buttonContent = Text(_registerMode ? "S'inscrire" : 'Se connecter');
    }

    return Form(
      key: _formKey,
      // AutofillGroup permet au gestionnaire de mots de passe du téléphone de remplir les champs.
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_registerMode ? 'Créer un compte' : 'Connexion', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text('Connectez-vous pour rejoindre une ligue et pronostiquer.'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              validator: _validateEmail,
            ),
            // Champ "Pseudo" seulement en mode inscription
            if (_registerMode) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _username,
                decoration: const InputDecoration(labelText: 'Pseudo', border: OutlineInputBorder()),
                validator: _validateUsername,
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              decoration: const InputDecoration(labelText: 'Mot de passe', border: OutlineInputBorder()),
              obscureText: true, // masque le texte saisi
              autofillHints: [_registerMode ? AutofillHints.newPassword : AutofillHints.password],
              validator: _validatePassword,
              onFieldSubmitted: (_) => _submit(), // touche "Entrée" du clavier
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _loading ? null : _submit, // null = bouton désactivé
              child: buttonContent,
            ),
            TextButton(
              onPressed: _loading ? null : () => setState(() => _registerMode = !_registerMode),
              child: Text(_registerMode ? "J'ai déjà un compte" : 'Pas encore de compte ? Inscription'),
            ),
          ],
        ),
      ),
    );
  }
}
