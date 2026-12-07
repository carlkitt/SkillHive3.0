import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../profile/missions.dart';

/// "You're booked!" after paying, with the mission reward it may have unlocked.
class BookedScreen extends ConsumerWidget {
  const BookedScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booking = ref.watch(bookingProvider(bookingId));
    final claimable = ref.watch(missionsProvider).value?.claimable ?? 0;
    final balance = ref.watch(meProvider)?.wallet.balance;
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, actions: [IconButton(tooltip: 'Close', onPressed: () => context.go('/bookings'), icon: const Icon(Icons.close_rounded))]),
      body: AsyncView(
        value: booking,
        onRetry: () => ref.invalidate(bookingProvider(bookingId)),
        builder: (b) {
          final theme = Theme.of(context);
          return PageBody(
            maxWidth: 520,
            children: [
              const SizedBox(height: 12),
              const Center(
                child: CircleAvatar(radius: 40, backgroundColor: HiveColors.honeySoft, child: Icon(Icons.check_rounded, size: 48, color: HiveColors.leaf)),
              ),
              const SizedBox(height: 16),
              Text('You’re booked!', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(b.sessionTitle, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      if (b.tutor != null)
                        ListTile(contentPadding: EdgeInsets.zero, leading: PersonAvatar.of(b.tutor!), title: Text(b.tutor!.fullName), subtitle: const Text('Your tutor')),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_rounded),
                        title: Text(b.slot?.when ?? HiveFormat.dateTime(b.startsAt)),
                        subtitle: Text(b.slot?.where ?? ''),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const HoneyIcon(size: 24),
                        title: Text('Paid ${HiveFormat.honey(b.paidHoney)}'),
                        subtitle: balance == null ? null : Text('Balance now ${HiveFormat.honey(balance)}'),
                      ),
                    ],
                  ),
                ),
              ),
              if (b.cancelDeadline != null) ...[
                const SizedBox(height: 8),
                InfoStrip(text: 'Plans changed? Cancel in Bookings before ${HiveFormat.dateTime(b.cancelDeadline)} for a full refund.'),
              ],
              if (claimable > 0) ...[
                const SizedBox(height: 12),
                Card(
                  color: HiveColors.honeySoft,
                  child: ListTile(
                    leading: const Icon(Icons.emoji_nature_rounded, color: HiveColors.propolis),
                    title: const Text('Mission complete!', style: TextStyle(color: HiveColors.propolis, fontWeight: FontWeight.w700)),
                    subtitle: Text('$claimable reward${claimable == 1 ? '' : 's'} to claim', style: const TextStyle(color: HiveColors.propolis)),
                    trailing: FilledButton(onPressed: () => showMissionsSheet(context), child: const Text('Claim')),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(onPressed: () => context.go('/bookings'), child: const Text('See my bookings')),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => context.go('/home'), child: const Text('Keep exploring')),
            ],
          );
        },
      ),
    );
  }
}
