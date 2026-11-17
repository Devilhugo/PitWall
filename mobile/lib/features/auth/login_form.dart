import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';

/// Formulaire de connexion / inscription (un seul widget, deux modes).
class LoginForm extends ConsumerStatefulWidget {
  const LoginForm({super.key});

  @override
  ConsumerState<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends ConsumerState<LoginForm> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _registerMode = false;
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    final auth = ref.read(authRepositoryProvider);
    try {
      if (_registerMode) {
        await auth.register(email: _email.text.trim(), username: _username.text.trim(), password: _password.text);
      } else {
        await auth.login(email: _email.text.trim(), password: _password.text);
      }
      ref.invalidate(isLoggedInProvider);
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_registerMode ? 'Créer un compte' : 'Connexion', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('Connectez-vous pour rejoindre une ligue et pronostiquer.'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _email,
            decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            validator: (v) => (v ?? '').contains('@') ? null : 'Email invalide',
          ),
          if (_registerMode) ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: _username,
              decoration: const InputDecoration(labelText: 'Pseudo', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().length >= 3 ? null : '3 caractères minimum',
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _password,
            decoration: const InputDecoration(labelText: 'Mot de passe', border: OutlineInputBorder()),
            obscureText: true,
            autofillHints: [_registerMode ? AutofillHints.newPassword : AutofillHints.password],
            validator: (v) => (v ?? '').length >= 8 ? null : '8 caractères minimum',
            onFieldSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _loading ? null : _submit,
            child: _loading
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_registerMode ? "S'inscrire" : 'Se connecter'),
          ),
          TextButton(
            onPressed: _loading ? null : () => setState(() => _registerMode = !_registerMode),
            child: Text(_registerMode ? "J'ai déjà un compte" : 'Pas encore de compte ? Inscription'),
          ),
        ]),
      ),
    );
  }
}
