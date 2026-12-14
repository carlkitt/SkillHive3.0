import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/updates.dart';
import '../models/app_update.dart';

/// The newer SkillHive, offered from the corner of the app's pages (inside the shell, so dialogs
/// open above it and it never covers a live call). "Later" folds it away for this version; a newer
/// one brings it back, and Settings offers it any time.
class UpdateCard extends ConsumerWidget {
  const UpdateCard({super.key});

  /// How many changes the card lists before "What's new" takes over.
  static const _shownOnCard = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(updatesProvider);
    final update = u.available;
    if (update == null || !u.showCard) return const SizedBox.shrink();
    final controller = ref.read(updatesProvider.notifier);
    final windows = ref.watch(updateHostProvider).platform == 'windows';
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final listed = update.changes.take(_shownOnCard).toList();
    final hidden = update.changes.length - listed.length;

    return TweenAnimationBuilder<double>(
      // Keyed on the version, so a newer one arrives the way the first did.
      key: ValueKey('update-${update.version}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
      ),
      child: Card(
        key: const ValueKey('update-card'),
        elevation: 6,
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  HiveBrand.logoMark(size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('A new SkillHive is ready', style: text.titleMedium),
                        Text(
                          u.installed == null
                              ? 'Version ${update.version.label}'
                              : 'Version ${update.version.labelBeside(u.installed)} · you have ${u.installed!.labelBeside(update.version)}',
                          style: text.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (update.notes.isNotEmpty) ...[const SizedBox(height: 10), Text(update.notes, style: text.bodyMedium)],
              if (listed.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text("WHAT'S NEW", style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6)),
                    const Spacer(),
                    Flexible(child: Text(update.changeSummary, style: text.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                ),
                const SizedBox(height: 6),
                for (final change in listed) Padding(padding: const EdgeInsets.only(bottom: 6), child: UpdateChangeRow(change: change)),
                if (hidden > 0) Text('and $hidden more', style: text.bodySmall),
              ],
              const SizedBox(height: 10),
              Text(_progressText(u, update, windows: windows), style: text.bodySmall),
              if (u.installing) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(key: const ValueKey('update-progress'), value: u.progress, minHeight: 5),
                ),
              ],
              if (u.error != null) ...[
                const SizedBox(height: 8),
                Text(u.error!, key: const ValueKey('update-error'), style: text.bodySmall?.copyWith(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  if (hidden > 0)
                    TextButton(
                      key: const ValueKey('update-whats-new'),
                      onPressed: () => showWhatsNew(context, update, installed: u.installed, onInstall: u.installing ? null : controller.install),
                      child: const Text("What's new"),
                    ),
                  if (!u.installing) TextButton(key: const ValueKey('update-later'), onPressed: controller.later, child: const Text('Later')),
                  FilledButton(
                    key: const ValueKey('update-install'),
                    onPressed: u.installing ? null : controller.install,
                    child: Text(u.installing ? 'Installing…' : 'Install now'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the card says under the list: what Install now will do, or how far it has got.
String _progressText(UpdateState u, AppUpdate update, {required bool windows}) {
  if (u.installing) {
    final progress = u.progress ?? 0;
    if (progress < 1) return 'Downloading the update… ${(progress * 100).floor()}%';
    return windows ? 'Starting the installer. SkillHive will close and open again by itself.' : "Opening Android's installer…";
  }
  if (u.handedOver) return "Confirm the install in Android's installer. Closed it? Press Install now again.";
  return windows
      ? 'Installing closes SkillHive for a moment and opens it again on the new version.'
      : 'Android will ask you to confirm the install.';
}

/// The card's place: above the bottom bar on phones, the bottom-right corner on wider windows.
class UpdateCardSlot extends StatelessWidget {
  const UpdateCardSlot({super.key, required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return wide
        ? Positioned(right: 24, bottom: 24, width: math.min(420, width - 48), child: const UpdateCard())
        : const Positioned(left: 12, right: 12, bottom: 12, child: UpdateCard());
  }
}

/// Everything a release changed, for when the card has no room for all of it.
Future<void> showWhatsNew(BuildContext context, AppUpdate update, {AppVersion? installed, VoidCallback? onInstall}) {
  final text = Theme.of(context).textTheme;
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text("What's new in ${update.version.labelBeside(installed)}"),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (installed != null)
                Text('You have ${installed.labelBeside(update.version)}. ${update.changeSummary}', style: text.bodySmall),
              if (update.notes.isNotEmpty) ...[const SizedBox(height: 10), Text(update.notes, style: text.bodyMedium)],
              const SizedBox(height: 12),
              for (final change in update.changes) Padding(padding: const EdgeInsets.only(bottom: 8), child: UpdateChangeRow(change: change)),
              if (update.changes.isEmpty) Text('This update came without a list of changes.', style: text.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        if (onInstall != null)
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              onInstall();
            },
            child: const Text('Install now'),
          ),
      ],
    ),
  );
}

/// One line of a release: its banner, the sentence, and the screen it lands on.
class UpdateChangeRow extends StatelessWidget {
  const UpdateChangeRow({super.key, required this.change});

  final UpdateChange change;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UpdateChangeBanner(kind: change.kind),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(change.summary, style: text.bodyMedium?.copyWith(height: 1.3)),
              if (change.area != null) Text(change.area!, style: text.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

/// NEW, CHANGED, FIXED or REMOVED: green for something gained, lavender for something that works
/// differently, honey for something that was wrong, red for something gone. One width for all,
/// so the sentences beside them line up.
class UpdateChangeBanner extends StatelessWidget {
  const UpdateChangeBanner({super.key, required this.kind});

  final UpdateChangeKind kind;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Darker inks on light, lighter on dark: the banner word stays readable (≥ 4.5:1) on its tint.
    final ink = switch (kind) {
      UpdateChangeKind.feature => dark ? const Color(0xFF6FD39C) : const Color(0xFF1F7A4A),
      UpdateChangeKind.change => dark ? const Color(0xFFB3A8F2) : const Color(0xFF5443B8),
      UpdateChangeKind.fix => dark ? const Color(0xFFFFC766) : const Color(0xFF8A5300),
      UpdateChangeKind.removal => dark ? const Color(0xFFFF8A8E) : const Color(0xFFB4232A),
    };
    return Container(
      width: 72,
      padding: const EdgeInsets.symmetric(vertical: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.12),
        border: Border.all(color: ink.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        kind.label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: ink),
      ),
    );
  }
}
