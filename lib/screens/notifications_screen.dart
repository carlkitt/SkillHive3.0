import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/live_events.dart';
import '../app/session.dart';
import '../data/providers.dart';
import '../widgets/common.dart';

/// Where a notification takes you.
String? routeForNotification(NotificationItem n) {
  final data = n.data;
  return switch (n.type) {
    'booking.new' => data.optStr('slotId') != null ? '/hive/slot/${data.str('slotId')}' : '/hive',
    'cashout.paid' || 'cashout.rejected' => '/hive/cashout',
    'topup.credited' || 'topup.failed' || 'wallet.adjusted' => '/wallet',
    'level.up' || 'mission.completed' || 'referral.joined' => '/profile',
    'review.new' || 'tutor_application.approved' => '/hive',
    'tutor_application.rejected' => '/apply-tutor',
    'support.reply' => data.optStr('conversationId') != null ? '/chat/${data.str('conversationId')}' : '/chat',
    // The feed (FEED_PLAN F5, F9).
    'tutor.posted' => data.optStr('sessionId') != null ? '/session/${data.str('sessionId')}' : '/home',
    'tutor.followed' => '/hive',
    'session.image_removed' => data.optStr('sessionId') != null ? '/hive/session/${data.str('sessionId')}/pictures' : '/hive',
    _ when n.type.startsWith('slot.') || n.type.startsWith('booking.') || n.type.startsWith('session.') || n.type.startsWith('review.') => '/bookings',
    _ => null,
  };
}

IconData _iconFor(String type) {
  if (type == 'tutor.posted') return Icons.dynamic_feed_rounded;
  if (type == 'tutor.followed') return Icons.person_add_alt_1_rounded;
  if (type == 'session.image_removed') return Icons.hide_image_outlined;
  if (type.startsWith('topup') || type.startsWith('wallet')) return Icons.account_balance_wallet_rounded;
  if (type.startsWith('cashout')) return Icons.payments_rounded;
  if (type.startsWith('slot') || type.startsWith('booking') || type.startsWith('session')) return Icons.event_rounded;
  if (type.startsWith('review')) return Icons.star_rounded;
  if (type.startsWith('level') || type.startsWith('mission')) return Icons.emoji_events_rounded;
  if (type.startsWith('support')) return Icons.support_agent_rounded;
  return Icons.notifications_rounded;
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, NotificationItem n) async {
    if (!n.read) {
      try {
        final res = await ref.read(apiProvider).post('/notifications/${n.id}/read');
        ref.read(unreadNotificationsProvider.notifier).set(res.integer('unreadCount'));
        ref.invalidate(notificationsProvider);
      } catch (_) {
        // Still open it.
      }
    }
    final route = routeForNotification(n);
    if (route != null && context.mounted) context.push(route);
  }

  Future<void> _readAll(BuildContext context, WidgetRef ref) async {
    try {
      final res = await ref.read(apiProvider).post('/notifications/read-all');
      ref.read(unreadNotificationsProvider.notifier).set(res.integer('unreadCount'));
      ref.invalidate(notificationsProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [TextButton(onPressed: () => _readAll(context, ref), child: const Text('Mark all read'))],
      ),
      body: AsyncView(
        value: page,
        onRetry: () => ref.invalidate(notificationsProvider),
        builder: (p) => p.items.isEmpty
            ? const EmptyView(icon: Icons.notifications_none_rounded, title: 'You’re all caught up')
            : PageBody(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                onRefresh: () async => ref.invalidate(notificationsProvider),
                children: [
                  for (final n in p.items)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: n.read ? Theme.of(context).colorScheme.surfaceContainerHighest : HiveColors.honeySoft,
                        child: Icon(_iconFor(n.type), color: n.read ? HiveColors.muted : HiveColors.propolis),
                      ),
                      title: Text(n.title, style: TextStyle(fontWeight: n.read ? null : FontWeight.w800)),
                      subtitle: Text('${n.body}\n${HiveFormat.ago(n.createdAt)}'),
                      isThreeLine: true,
                      trailing: n.read ? null : const Icon(Icons.circle, size: 10, color: HiveColors.honey),
                      onTap: () => _open(context, ref, n),
                    ),
                ],
              ),
      ),
    );
  }
}
