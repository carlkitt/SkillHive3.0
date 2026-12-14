import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_look.dart';
import '../home/home_frame.dart';
import '../home/home_sections.dart';
import 'live_actions.dart';

/// "Your hive", the tutor's home: money ready to cash out, Honey on the way, the next Sunday
/// payout, the next slot with Go live, what's coming up, and your sessions.
class HiveScreen extends ConsumerWidget {
  const HiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null) return const SizedBox.shrink();
    if (!me.isTutor) {
      return Scaffold(
        appBar: AppBar(title: const Text('Your hive')),
        body: EmptyView(
          icon: Icons.hive_outlined,
          title: 'Teach what you know',
          body: 'Tutors open sessions, earn Honey and cash it out to GCash every Sunday.',
          action: FilledButton(onPressed: () => context.push('/apply-tutor'), child: const Text('Apply as tutor')),
        ),
      );
    }
    final summary = ref.watch(tutorSummaryProvider);
    final slots = ref.watch(ownSlotsProvider('upcoming'));
    final sessions = ref.watch(ownSessionsProvider);
    final theme = Theme.of(context);
    final phone = !isWide(context);

    return HomeFrame(
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('hive-new-session'),
        backgroundColor: HiveLook.honey,
        foregroundColor: HiveLook.propolis,
        onPressed: () => context.push('/hive/new-session'),
        icon: const Icon(Icons.add_rounded),
        label: Text('New session', style: hiveText(14, weight: FontWeight.w700)),
      ),
      body: PageBody(
        maxWidth: 900,
        padding: EdgeInsets.fromLTRB(phone ? 16 : 28, HomeFrame.topGap(context), phone ? 16 : 28, 32),
        onRefresh: () async {
          ref.invalidate(tutorSummaryProvider);
          ref.invalidate(ownSlotsProvider);
          ref.invalidate(ownSessionsProvider);
        },
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: LearnHiveToggle(hive: true, expand: phone, tall: phone),
          ),
          const SizedBox(height: 16),
          AsyncView(
            value: summary,
            onRetry: () => ref.invalidate(tutorSummaryProvider),
            builder: (s) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _MoneyCard(summary: s),
                const SizedBox(height: 10),
                StatusChip(
                  '${HiveFormat.count(s.followerCount)} ${s.followerCount == 1 ? 'follower' : 'followers'}',
                  key: const ValueKey('hive-followers'),
                  icon: Icons.people_alt_outlined,
                ),
              ],
            ),
          ),
          const SectionTitle('Next up'),
          AsyncView(
            value: slots,
            onRetry: () => ref.invalidate(ownSlotsProvider('upcoming')),
            builder: (p) {
              if (p.items.isEmpty) {
                return const InfoStrip(text: 'No upcoming slots. Open times on one of your sessions so learners can book.', icon: Icons.event_busy_rounded);
              }
              final next = p.items.first;
              final rest = p.items.skip(1).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _NextSlotCard(slot: next),
                  if (rest.isNotEmpty) ...[
                    const SectionTitle('Coming up'),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final s in rest)
                            ListTile(
                              leading: Icon(s.slot.online ? Icons.videocam_outlined : Icons.place_outlined),
                              title: Text(s.sessionTitle),
                              subtitle: Text('${s.slot.when} · ${s.slot.where}'),
                              trailing: Text('${s.bookedCount}/${s.slot.capacity}', style: theme.textTheme.titleSmall),
                              onTap: () => context.push('/hive/slot/${s.id}'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          const SectionTitle('Your sessions'),
          AsyncView(
            value: sessions,
            onRetry: () => ref.invalidate(ownSessionsProvider),
            builder: (list) => list.isEmpty
                ? EmptyView(
                    icon: Icons.hive_outlined,
                    title: 'No sessions yet',
                    body: 'Create your first session, then open times for it.',
                    action: FilledButton(onPressed: () => context.push('/hive/new-session'), child: const Text('New session')),
                  )
                : Column(
                    children: [
                      for (final s in list)
                        Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(s.title),
                            subtitle: Text(
                              [
                                // The cheapest open topic; nothing until the first topic opens.
                                if (s.priceHoney > 0) 'from ${HiveFormat.honey(s.priceHoney)}',
                                '${s.upcomingSlotCount} upcoming',
                                '${s.completedCount} done',
                                if (s.reactions.total > 0) '${s.reactions.top.map((k) => k.emoji).join()} ${s.reactions.total}',
                                if (s.images.isNotEmpty) '${s.images.length} ${s.images.length == 1 ? 'picture' : 'pictures'}',
                                if (s.postedAt == null && s.active) 'not in the feed until its first time',
                                if (!s.active) 'hidden',
                              ].join(' · '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  key: ValueKey('hive-pictures-${s.id}'),
                                  tooltip: 'Pictures',
                                  onPressed: () => context.push('/hive/session/${s.id}/pictures'),
                                  icon: const Icon(Icons.photo_library_outlined),
                                ),
                                TextButton(onPressed: () => context.push('/hive/session/${s.id}/slots'), child: const Text('Add times')),
                              ],
                            ),
                            onTap: () => context.push('/session/${s.id}'),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

class _MoneyCard extends ConsumerWidget {
  const _MoneyCard({required this.summary});

  final TutorSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    const ink = HiveColors.propolis;
    final s = summary;
    // Current even while the summary reloads (the session's wallet follows live events).
    final cashable = ref.watch(meProvider.select((m) => m?.wallet.cashable)) ?? s.wallet.cashable;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: HiveColors.honeySoft, borderRadius: BorderRadius.circular(HiveTheme.cardRadius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ready to cash out', style: theme.textTheme.labelLarge?.copyWith(color: ink)),
          const SizedBox(height: 2),
          Row(
            children: [
              HoneyAmount(
                cashable,
                key: const ValueKey('hive-cashable'),
                style: theme.textTheme.headlineMedium?.copyWith(color: ink, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              FilledButton(
                key: const ValueKey('hive-cashout'),
                style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: HiveColors.white),
                onPressed: () => context.push('/hive/cashout'),
                child: const Text('Cash out'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('Incoming: ${HiveFormat.honey(s.incomingHoney)} (paid when those sessions are done)', style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
          const SizedBox(height: 4),
          Text(
            s.nextPayoutDate == null
                ? 'Cash-outs are paid to GCash on Sundays.'
                : 'Next payout: ${HiveFormat.calendarDay(s.nextPayoutDate)} · ${HiveFormat.pesos(s.nextPayoutPesos)} to GCash',
            style: theme.textTheme.bodyMedium?.copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

class _NextSlotCard extends ConsumerWidget {
  const _NextSlotCard({required this.slot});

  final OwnSlot slot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = slot.slot;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (s.live) ...[const LiveBadge(), const SizedBox(width: 8)],
                Expanded(child: Text(slot.sessionTitle, style: theme.textTheme.titleMedium)),
                StatusChip('${slot.bookedCount}/${s.capacity} booked', color: HiveColors.leaf),
              ],
            ),
            const SizedBox(height: 6),
            Text(s.when),
            Text(s.where, style: theme.textTheme.bodySmall),
            if (s.topic != null) Text(s.topic!, style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (s.live) ...[
                  if (s.online)
                    FilledButton.icon(
                      onPressed: () => context.push('/call/${s.id}'),
                      icon: const Icon(Icons.videocam_rounded),
                      label: const Text('Back to the call'),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('hive-end'),
                    style: OutlinedButton.styleFrom(foregroundColor: HiveColors.ember),
                    onPressed: () => endLive(context, ref, s.id),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('End'),
                  ),
                ] else
                  FilledButton.icon(
                    key: const ValueKey('hive-go-live'),
                    style: FilledButton.styleFrom(backgroundColor: HiveColors.leaf, foregroundColor: HiveColors.white),
                    onPressed: () => goLive(context, ref, s),
                    icon: const Icon(Icons.sensors_rounded),
                    label: const Text('Go live'),
                  ),
                OutlinedButton(onPressed: () => context.push('/hive/slot/${s.id}'), child: const Text('Bookings')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
