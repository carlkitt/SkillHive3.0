import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../widgets/common.dart';

/// Shown while a saved session is checked at start.
class StartingPage extends StatelessWidget {
  const StartingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HiveBrand.logoMark(size: 72),
            const SizedBox(height: 20),
            const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(height: 12),
            Text('Signing in…', style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// The card both sign-in pages sit in.
class _AuthCard extends StatelessWidget {
  const _AuthCard({required this.title, required this.subtitle, required this.child});

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: HiveColors.propolis,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 32, 32, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: HiveBrand.logoMark(size: 56)),
                    const SizedBox(height: 16),
                    Semantics(header: true, child: Text(title, textAlign: TextAlign.center, style: text.headlineSmall)),
                    const SizedBox(height: 4),
                    Text(subtitle, textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    child,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(message, style: TextStyle(color: scheme.onErrorContainer)),
      ),
    );
  }
}

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _problem;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(_username.text.trim(), _password.text);
    } catch (e) {
      if (mounted) setState(() => _problem = messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final api = ref.watch(apiProvider);
    final notice = _problem ?? session.notice;

    return _AuthCard(
      title: 'SkillHive Admin',
      subtitle: 'Sign in with your admin account.',
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (notice != null) ...[_Notice(notice), const SizedBox(height: 16)],
              if (session.canRetry && _problem == null) ...[
                OutlinedButton.icon(
                  onPressed: () => ref.read(sessionProvider.notifier).restore(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                key: const ValueKey('login-username'),
                controller: _username,
                autofocus: true,
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline)),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your username.' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const ValueKey('login-password'),
                controller: _password,
                obscureText: _hide,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _hide ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _hide = !_hide),
                    icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  ),
                ),
                validator: (v) => (v ?? '').isEmpty ? 'Enter your password.' : null,
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const ValueKey('login-submit'),
                onPressed: _busy ? null : _submit,
                child: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Sign in'),
              ),
              const SizedBox(height: 16),
              Text(
                'Server: ${api.serverUrl}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A new or reset admin account must choose its own password before anything else.
class ChangePasswordPage extends ConsumerStatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  ConsumerState<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends ConsumerState<ChangePasswordPage> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _problem;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  /// The server's rules (auth/passwords.ts), checked here first so mistakes show at once.
  static String? passwordProblem(String v) {
    if (v.length < 8) return 'Use at least 8 characters.';
    if (v.length > 72) return 'Use at most 72 characters.';
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(v) || !RegExp(r'\p{N}', unicode: true).hasMatch(v)) {
      return 'Use at least one letter and one number.';
    }
    return null;
  }

  Future<void> _submit() async {
    setState(() {
      _problem = null;
      _fieldErrors = const {};
    });
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).changePassword(_current.text, _next.text);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _fieldErrors = e.fieldErrors;
          _problem = e.fieldErrors.isEmpty ? e.displayMessage : null;
        });
        _form.currentState!.validate();
      }
    } catch (e) {
      if (mounted) setState(() => _problem = messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).user;
    return _AuthCard(
      title: 'Choose a new password',
      subtitle: 'Signed in as ${user?.username ?? 'admin'}. Replace the temporary password before you continue.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_problem != null) ...[_Notice(_problem!), const SizedBox(height: 16)],
            TextFormField(
              controller: _current,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Current password'),
              validator: (v) => _fieldErrors['currentPassword'] ?? ((v ?? '').isEmpty ? 'Enter your current password.' : null),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _next,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password', helperText: 'At least 8 characters, with a letter and a number.'),
              validator: (v) => _fieldErrors['newPassword'] ?? passwordProblem(v ?? ''),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _again,
              obscureText: true,
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'New password again'),
              validator: (v) => v != _next.text ? 'The two passwords differ.' : null,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save password'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).logout(), child: const Text('Log out')),
          ],
        ),
      ),
    );
  }
}
