import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

void _refreshTutor(WidgetRef ref) {
  ref.invalidate(ownSlotsProvider);
  ref.invalidate(slotBookingsProvider);
  ref.invalidate(tutorSummaryProvider);
  ref.invalidate(ownSessionsProvider);
}

/// Go live: an online slot opens its video call; a face-to-face class just starts.
Future<void> goLive(BuildContext context, WidgetRef ref, Slot slot) async {
  try {
    final res = await ref.read(apiProvider).post('/slots/${slot.id}/live/start');
    _refreshTutor(ref);
    if (!context.mounted) return;
    if (res.optObj('call') != null) {
      context.push('/call/${slot.id}');
    } else {
      showMessage(context, 'You’re live! Your learners were told. Tap End when the class is over.');
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// End: completes the slot and pays the held bookings to the tutor. True when it ended.
Future<bool> endLive(BuildContext context, WidgetRef ref, String slotId, {bool ask = true}) async {
  if (ask &&
      !await confirm(
        context,
        title: 'End this session?',
        body: 'The call closes for everyone and you’re paid for each booking.',
        confirmLabel: 'End session',
        cancelLabel: 'Keep going',
        destructive: true,
      )) {
    return false;
  }
  try {
    final res = await ref.read(apiProvider).post('/slots/$slotId/live/end');
    final wallet = res.optObj('wallet');
    if (wallet != null) ref.read(sessionProvider.notifier).setWallet(WalletState.fromJson(wallet));
    _refreshTutor(ref);
    final earned = res.integer('earnedHoney');
    final completed = res.integer('completed');
    if (context.mounted) {
      showMessage(
        context,
        completed == 0 ? 'Session ended.' : 'Session complete! You earned ${HiveFormat.honey(earned)} from $completed booking${completed == 1 ? '' : 's'}.',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}
