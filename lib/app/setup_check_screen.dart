import 'package:flutter/material.dart';
import 'package:skillhive_core/skillhive_core.dart';

/// Phase 0 placeholder: proves the shared fonts, colours and hexagon avatars render
/// on phones and on Windows. Replaced by the real screens in Phase 10.
class SetupCheckScreen extends StatelessWidget {
  const SetupCheckScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: HiveColors.propolis,
            padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
            child: Column(
              children: [
                HiveBrand.logoMark(size: 88),
                const SizedBox(height: 16),
                Text('SkillHive', style: text.displaySmall?.copyWith(color: HiveColors.white)),
                const SizedBox(height: 8),
                Text(
                  'Learn from fellow students. Teach what you know.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(color: HiveColors.cloud),
                ),
              ],
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Catch the Skill!', style: text.headlineMedium),
                    const SizedBox(height: 4),
                    Text(
                      'SkillHive 2.0 set-up check. The real screens arrive in Phase 10.',
                      style: text.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.hexagon_rounded),
                      label: const Text('Pay 85 Honey'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: HiveColors.gcashBlue,
                        foregroundColor: HiveColors.white,
                      ),
                      onPressed: () {},
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: const Text('Pay ₱500.00 with GCash'),
                    ),
                    const SizedBox(height: 20),
                    const Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Chip(label: Text('Students')),
                        Chip(label: Text('Tutors')),
                        Chip(label: Text('Programming')),
                        Chip(label: Text('2 seats left')),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Row(
                      children: [
                        HexAvatar(initials: 'MS', showBadge: true, semanticLabel: 'Maria Santos'),
                        SizedBox(width: 16),
                        HexAvatar(initials: 'LM', color: Color(0xFFD0435B), semanticLabel: 'Liza Moreno'),
                        SizedBox(width: 16),
                        HexAvatar(
                          initials: 'DG',
                          color: Color(0xFF2F7FD6),
                          borderColor: null,
                          online: true,
                          semanticLabel: 'Daniel Gomez',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
