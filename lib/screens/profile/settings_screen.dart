import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../app/settings.dart';
import '../../app/updates.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/update_card.dart';
import '../auth/auth_screens.dart';

/// Appearance, profile details, password, log out, and which version this is.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageBody(
        children: [
          const SectionTitle('Appearance'),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Automatic'), icon: Icon(Icons.brightness_auto_rounded)),
              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_rounded)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_rounded)),
            ],
            selected: {mode},
            onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
          ),
          const SectionTitle('Account'),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.edit_rounded),
                  title: const Text('Bio and email'),
                  subtitle: Text(me?.email ?? 'No email'),
                  onTap: me == null ? null : () => showDialog<void>(context: context, builder: (_) => _ProfileDialog(me: me)),
                ),
                ListTile(
                  leading: const Icon(Icons.lock_reset_rounded),
                  title: const Text('Change password'),
                  onTap: () => showDialog<void>(context: context, builder: (_) => const _PasswordDialog()),
                ),
                ListTile(
                  leading: const Icon(Icons.logout_rounded, color: HiveColors.ember),
                  title: const Text('Log out'),
                  onTap: () async {
                    if (await confirm(context, title: 'Log out?', body: 'You can log in again any time.', confirmLabel: 'Log out', cancelLabel: 'Stay')) {
                      await ref.read(sessionProvider.notifier).logout();
                    }
                  },
                ),
              ],
            ),
          ),
          const SectionTitle('About'),
          const _AboutCard(),
        ],
      ),
    );
  }
}

/// Which version this is, and whether a newer one is waiting (Install, even after "Later" on the
/// card). The server's address is never shown: it is private.
class _AboutCard extends ConsumerWidget {
  const _AboutCard();

  Future<void> _check(BuildContext context, WidgetRef ref) async {
    final answered = await ref.read(updatesProvider.notifier).check(byHand: true);
    if (!answered && context.mounted) showMessage(context, "Couldn't check for updates. Check your connection and try again.");
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updatesProvider);
    final controller = ref.read(updatesProvider.notifier);
    final update = u.available;
    final theme = Theme.of(context);
    final status = !u.supported
        ? null
        : u.installing
        ? ((u.progress ?? 0) < 1 ? 'Downloading the update… ${((u.progress ?? 0) * 100).floor()}%' : 'Starting the installer…')
        : u.error ??
              (update != null
                  ? 'Version ${update.version.labelBeside(u.installed)} is ready to install.'
                  : u.checking
                  ? 'Checking for updates…'
                  : u.checked
                  ? 'You have the latest version.'
                  : null);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                HiveBrand.logoMark(size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.installed == null ? 'SkillHive' : 'SkillHive ${u.installed!.label}',
                        key: const ValueKey('about-version'),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (status != null)
                        Text(
                          status,
                          key: const ValueKey('about-status'),
                          style: theme.textTheme.bodySmall?.copyWith(color: u.error != null && !u.installing ? theme.colorScheme.error : null),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (u.installing) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: u.progress),
            ],
            if (u.supported) ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (update != null && update.changes.isNotEmpty)
                    TextButton(
                      onPressed: () => showWhatsNew(context, update, installed: u.installed, onInstall: u.installing ? null : controller.install),
                      child: const Text("What's new"),
                    ),
                  if (update != null)
                    FilledButton(
                      key: const ValueKey('about-install'),
                      onPressed: u.installing ? null : controller.install,
                      child: Text(u.installing ? 'Installing…' : 'Install ${update.version.labelBeside(u.installed)}'),
                    )
                  else
                    OutlinedButton.icon(
                      key: const ValueKey('about-check'),
                      onPressed: u.checking ? null : () => _check(context, ref),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Check for updates'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProfileDialog extends ConsumerStatefulWidget {
  const _ProfileDialog({required this.me});

  final Me me;

  @override
  ConsumerState<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends ConsumerState<_ProfileDialog> {
  late final _bio = TextEditingController(text: widget.me.person.user.bio ?? '');
  late final _email = TextEditingController(text: widget.me.email ?? '');
  String? _error;

  @override
  void dispose() {
    _bio.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      final res = await ref.read(apiProvider).patch(
        '/me',
        body: {'bio': _bio.text.trim().isEmpty ? null : _bio.text.trim(), 'email': _email.text.trim().isEmpty ? null : _email.text.trim()},
      );
      ref.read(sessionProvider.notifier).setMe(Me.fromJson(res.obj('user')));
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Bio and email'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null) FormNotice(_error!),
            TextField(controller: _bio, maxLines: 4, maxLength: 500, decoration: const InputDecoration(labelText: 'Bio')),
            const SizedBox(height: 8),
            TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Save', onPressed: _save),
      ],
    );
  }
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog();

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await ref.read(sessionProvider.notifier).changePassword(_current.text, _next.text);
      if (mounted) {
        Navigator.pop(context);
        showMessage(context, 'Password changed. Other devices were signed out.');
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change password'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null) FormNotice(_error!),
            PasswordField(controller: _current, label: 'Current password'),
            const SizedBox(height: 12),
            PasswordField(controller: _next, label: 'New password', helper: 'At least 8 characters, with a letter and a number'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Change', onPressed: _save),
      ],
    );
  }
}
