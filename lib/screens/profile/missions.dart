import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// The floating mission bee on Home: the number is rewards waiting to be claimed.
class MissionBee extends StatelessWidget {
  const MissionBee({super.key, required this.claimable});

  final int claimable;

  @override
  Widget build(BuildContext context) {
    final bee = FloatingActionButton(
      key: const ValueKey('mission-bee'),
      tooltip: claimable > 0 ? 'Missions: $claimable to claim' : 'Missions',
      backgroundColor: HiveColors.honey,
      foregroundColor: HiveColors.propolis,
      onPressed: () => showMissionsSheet(context),
      child: const Icon(Icons.emoji_nature_rounded, size: 30),
    );
    return claimable > 0 ? Badge.count(count: claimable, child: bee) : bee;
  }
}

Future<void> showMissionsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('Missions', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Finish them for points and XP. Points buy borders, badges and vouchers in the shop.', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          const MissionsList(),
        ],
      ),
    ),
  );
}

/// Today's and this week's missions with progress and Claim.
class MissionsList extends ConsumerWidget {
  const MissionsList({super.key});

  Future<void> _claim(BuildContext context, WidgetRef ref, Mission m) async {
    try {
      final res = await ref.read(apiProvider).post('/missions/${m.id}/claim');
      ref.read(sessionProvider.notifier).setPoints(res.integer('points'));
      ref.invalidate(missionsProvider);
      final up = res.optObj('levelUp');
      if (up != null) await ref.read(sessionProvider.notifier).refreshMe();
      if (context.mounted) {
        showMessage(
          context,
          up != null
              ? 'Claimed! +${m.rewardPoints} points. Level up: you’re now level ${up.integer('to')}!'
              : 'Claimed! +${m.rewardPoints} points, +${m.rewardXp} XP.',
        );
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView(
      value: ref.watch(missionsProvider),
      onRetry: () => ref.invalidate(missionsProvider),
      builder: (overview) {
        if (overview.missions.isEmpty) {
          return const EmptyView(icon: Icons.emoji_nature_outlined, title: 'No missions right now', body: 'Check back tomorrow.');
        }
        final daily = overview.missions.where((m) => m.period == 'daily').toList();
        final weekly = overview.missions.where((m) => m.period != 'daily').toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (daily.isNotEmpty) ...[
              Text('Today', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              for (final m in daily) _MissionTile(m, onClaim: () => _claim(context, ref, m)),
            ],
            if (weekly.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('This week', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              for (final m in weekly) _MissionTile(m, onClaim: () => _claim(context, ref, m)),
            ],
          ],
        );
      },
    );
  }
}

class _MissionTile extends StatelessWidget {
  const _MissionTile(this.mission, {required this.onClaim});

  final Mission mission;
  final Future<void> Function() onClaim;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = mission;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(m.claimed ? Icons.check_circle_rounded : Icons.flag_rounded, color: m.claimed ? HiveColors.leaf : HiveColors.honey),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: m.target == 0 ? 1 : (m.count / m.target).clamp(0, 1).toDouble(),
                    minHeight: 5,
                    borderRadius: BorderRadius.circular(3),
                    color: HiveColors.honey,
                    backgroundColor: HiveColors.honeySoft,
                  ),
                  const SizedBox(height: 4),
                  Text('${m.count.clamp(0, m.target)} / ${m.target} · +${m.rewardPoints} points · +${m.rewardXp} XP', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (m.claimable)
              BusyButton(label: 'Claim', onPressed: onClaim)
            else if (m.claimed)
              const StatusChip('Claimed', color: HiveColors.leaf)
            else
              Text(HiveFormat.count(m.rewardPoints), style: theme.textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}
