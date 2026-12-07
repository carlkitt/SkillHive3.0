import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// My bookings: upcoming (join when live, cancel before the deadline) and past (review).
class BookingsScreen extends StatelessWidget {
  const BookingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Bookings'),
          actions: [IconButton(tooltip: 'HiveCart', onPressed: () => context.push('/cart'), icon: const Icon(Icons.shopping_basket_outlined))],
          bottom: const TabBar(tabs: [Tab(text: 'Upcoming'), Tab(text: 'Past')]),
        ),
        body: const TabBarView(children: [_BookingList(when: 'upcoming'), _BookingList(when: 'past')]),
      ),
    );
  }
}

class _BookingList extends ConsumerWidget {
  const _BookingList({required this.when});

  final String when;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(bookingsProvider(when));
    return AsyncView(
      value: page,
      onRetry: () => ref.invalidate(bookingsProvider(when)),
      builder: (p) => p.items.isEmpty
          ? EmptyView(
              icon: Icons.event_available_outlined,
              title: when == 'upcoming' ? 'Nothing booked yet' : 'No past sessions yet',
              body: when == 'upcoming' ? 'Find a session and catch the skill!' : null,
              action: when == 'upcoming' ? FilledButton(onPressed: () => context.go('/home'), child: const Text('Find sessions')) : null,
            )
          : PageBody(
              onRefresh: () async => ref.invalidate(bookingsProvider(when)),
              children: [for (final b in p.items) BookingCard(booking: b)],
            ),
    );
  }
}

class BookingCard extends ConsumerWidget {
  const BookingCard({super.key, required this.booking});

  final Booking booking;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Cancel this booking?',
      body: 'You get your ${HiveFormat.honey(booking.paidHoney)} back right away.',
      confirmLabel: 'Cancel booking',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(apiProvider).post('/bookings/${booking.id}/cancel');
      ref.invalidate(bookingsProvider);
      await ref.read(sessionProvider.notifier).refreshMe();
      if (context.mounted) showMessage(context, 'Cancelled. ${HiveFormat.honey(booking.paidHoney)} is back in your wallet.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _review(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<(int, String)>(context: context, builder: (_) => _ReviewDialog(title: booking.sessionTitle));
    if (result == null) return;
    try {
      await ref.read(apiProvider).post('/bookings/${booking.id}/review', body: {'rating': result.$1, 'comment': result.$2});
      ref.invalidate(bookingsProvider);
      ref.invalidate(missionsProvider);
      if (context.mounted) showMessage(context, 'Thanks for the review!');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _message(BuildContext context, WidgetRef ref) async {
    final tutor = booking.tutor;
    if (tutor == null) return;
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': tutor.id});
      if (context.mounted) context.push('/chat/${res.obj('conversation').str('id')}');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final b = booking;
    final slot = b.slot;
    final live = b.status == 'confirmed' && slot != null && slot.live;
    final (statusLabel, statusColor) = switch (b.status) {
      'confirmed' => live ? ('Live now', HiveColors.ember) : ('Booked', HiveColors.leaf),
      'completed' => ('Done', HiveColors.lavender),
      'cancelled' => ('Cancelled', HiveColors.muted),
      'declined' => ('Declined by tutor', HiveColors.ember),
      _ => (b.status, HiveColors.muted),
    };
    return Card(
      key: ValueKey('booking-${b.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (b.tutor != null) ...[PersonAvatar.of(b.tutor!, size: 40), const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.sessionTitle, style: theme.textTheme.titleSmall),
                      if (b.tutor != null) Text(b.tutor!.fullName, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.secondary)),
                    ],
                  ),
                ),
                StatusChip(statusLabel, color: statusColor),
              ],
            ),
            const SizedBox(height: 8),
            Text(slot?.when ?? HiveFormat.dateTime(b.startsAt), style: theme.textTheme.bodyMedium),
            if (slot != null) Text(slot.where, style: theme.textTheme.bodySmall),
            if (b.cancelReason != null && (b.status == 'cancelled' || b.status == 'declined'))
              Padding(padding: const EdgeInsets.only(top: 4), child: Text('Reason: ${b.cancelReason}', style: theme.textTheme.bodySmall)),
            if (b.reviewRating != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [for (var i = 1; i <= 5; i++) Icon(i <= b.reviewRating! ? Icons.star_rounded : Icons.star_outline_rounded, size: 18, color: HiveColors.honey)]),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (live && slot.online)
                  FilledButton.icon(
                    key: ValueKey('join-${b.id}'),
                    style: FilledButton.styleFrom(backgroundColor: HiveColors.leaf, foregroundColor: HiveColors.white),
                    onPressed: () => context.push('/call/${slot.id}'),
                    icon: const Icon(Icons.videocam_rounded),
                    label: const Text('Join'),
                  ),
                if (b.canReview) FilledButton.tonal(onPressed: () => _review(context, ref), child: const Text('Rate this session')),
                if (b.tutor != null && b.status == 'confirmed')
                  OutlinedButton.icon(onPressed: () => _message(context, ref), icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18), label: const Text('Message')),
                if (b.canCancel) TextButton(onPressed: () => _cancel(context, ref), child: const Text('Cancel')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.title});

  final String title;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  int _rating = 0;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Rate “${widget.title}”'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  onPressed: () => setState(() => _rating = i),
                  icon: Icon(i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded, color: HiveColors.honey, size: 36),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(controller: _comment, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'What was it like? (optional)')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
        FilledButton(onPressed: _rating == 0 ? null : () => Navigator.pop(context, (_rating, _comment.text.trim())), child: const Text('Send')),
      ],
    );
  }
}
