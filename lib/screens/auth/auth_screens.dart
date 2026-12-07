import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../widgets/common.dart';

/// Shown while a saved session is checked at start.
class StartingScreen extends StatelessWidget {
  const StartingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HiveBrand.logoMark(size: 80),
            const SizedBox(height: 24),
            const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          ],
        ),
      ),
    );
  }
}

/// The card the sign-in screens sit in: full width on phones, a centred card on Windows.
class AuthFrame extends StatelessWidget {
  const AuthFrame({super.key, required this.title, this.subtitle, required this.children, this.showBack = false});

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: showBack ? AppBar() : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: HiveBrand.logoMark(size: 64)),
                  const SizedBox(height: 16),
                  Semantics(header: true, child: Text(title, textAlign: TextAlign.center, style: text.headlineSmall)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 6),
                    Text(subtitle!, textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: muted)),
                  ],
                  const SizedBox(height: 24),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FormNotice extends StatelessWidget {
  const FormNotice(this.message, {super.key, this.error = true});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? HiveColors.ember : HiveColors.lavender;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(error ? Icons.error_outline_rounded : Icons.info_outline_rounded, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, required this.label, this.onSubmitted, this.textInputAction, this.fieldKey, this.helper});

  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final Key? fieldKey;
  final String? helper;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      obscureText: _hidden,
      autofillHints: const [AutofillHints.password],
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helper,
        suffixIcon: IconButton(
          tooltip: _hidden ? 'Show password' : 'Hide password',
          icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
      ),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your username and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(_username.text.trim(), _password.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final notice = _error ?? session.notice;
    return AuthFrame(
      title: 'Welcome to SkillHive',
      subtitle: 'Learn from fellow students. Teach what you know.',
      children: [
        if (notice != null) FormNotice(notice),
        if (session.canRetry && _error == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: OutlinedButton.icon(
              onPressed: () => ref.read(sessionProvider.notifier).restore(),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ),
        AutofillGroup(
          child: Column(
            children: [
              TextField(
                key: const ValueKey('login-username'),
                controller: _username,
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 12),
              PasswordField(
                fieldKey: const ValueKey('login-password'),
                controller: _password,
                label: 'Password',
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton(
            key: const ValueKey('login-submit'),
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Log in'),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: () => context.push('/signup'), child: const Text('Create an account')),
        const SizedBox(height: 4),
        TextButton(
          key: const ValueKey('login-guest'),
          onPressed: () => ref.read(sessionProvider.notifier).browseAsGuest(),
          child: const Text('Look around first'),
        ),
        TextButton(onPressed: () => context.push('/signup/status'), child: const Text('Signed up already? Check your sign-up')),
      ],
    );
  }
}

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_next.text != _again.text) {
      setState(() => _error = 'The new passwords don’t match.');
      return;
    }
    setState(() => _error = null);
    try {
      await ref.read(sessionProvider.notifier).changePassword(_current.text, _next.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthFrame(
      title: 'Choose a new password',
      subtitle: 'Your password was reset. Pick a new one to continue.',
      children: [
        if (_error != null) FormNotice(_error!),
        PasswordField(controller: _current, label: 'Temporary password', textInputAction: TextInputAction.next),
        const SizedBox(height: 12),
        PasswordField(controller: _next, label: 'New password', helper: 'At least 8 characters', textInputAction: TextInputAction.next),
        const SizedBox(height: 12),
        PasswordField(controller: _again, label: 'New password again', onSubmitted: (_) => _submit()),
        const SizedBox(height: 20),
        SizedBox(height: 52, child: BusyButton(label: 'Save password', onPressed: _submit)),
        TextButton(onPressed: () => ref.read(sessionProvider.notifier).logout(), child: const Text('Log out')),
      ],
    );
  }
}
