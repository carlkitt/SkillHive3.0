import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// A top-up waiting for GCash, or its result. Opened after starting a top-up and by the GCash
/// return page (skillhive://wallet?topup=…). While waiting it asks the server every few seconds;
/// the server checks PayMongo itself, so this works even before PayMongo's webhook arrives.
class TopupScreen extends ConsumerStatefulWidget {
  const TopupScreen({super.key, required this.reference});

  final String reference;

  @override
  ConsumerState<TopupScreen> createState() => _TopupScreenState();
}

class _TopupScreenState extends ConsumerState<TopupScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      final t = ref.read(topupProvider(widget.reference)).value;
      if (t == null || t.waiting) ref.invalidate(topupProvider(widget.reference));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topup = ref.watch(topupProvider(widget.reference));
    ref.listen(topupProvider(widget.reference), (prev, next) {
      if (next.value?.paid == true && prev?.value?.paid != true) {
        ref.read(sessionProvider.notifier).refreshMe();
        ref.invalidate(walletProvider);
        ref.invalidate(transactionsProvider);
      }
    });
    return Scaffold(
      appBar: AppBar(title: const Text('GCash top-up')),
      body: AsyncView(
        value: topup,
        onRetry: () => ref.invalidate(topupProvider(widget.reference)),
        builder: (t) => PageBody(maxWidth: 480, children: [const SizedBox(height: 24), _body(context, t)]),
      ),
    );
  }

  Widget _body(BuildContext context, Topup t) {
    final theme = Theme.of(context);
    final balance = ref.watch(meProvider)?.wallet.balance;
    Widget icon(IconData i, Color c) => Center(child: CircleAvatar(radius: 40, backgroundColor: c.withValues(alpha: 0.14), child: Icon(i, size: 44, color: c)));
    final summary = Text('${HiveFormat.pesos(t.pesos)} → ${HiveFormat.honey(t.honey)} · ${t.reference}', textAlign: TextAlign.center, style: theme.textTheme.bodySmall);

    if (t.paid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          icon(Icons.check_rounded, HiveColors.leaf),
          const SizedBox(height: 16),
          Text('Honey added!', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text('+${HiveFormat.honey(t.honey)}', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
          if (balance != null) Text('Balance: ${HiveFormat.honey(balance)}', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          summary,
          const SizedBox(height: 24),
          FilledButton(key: const ValueKey('topup-done'), onPressed: () => context.canPop() ? context.pop() : context.go('/wallet'), child: const Text('Done')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => context.go('/home'), child: const Text('Find a session')),
        ],
      );
    }
    if (t.waiting) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: SizedBox.square(dimension: 64, child: CircularProgressIndicator(strokeWidth: 5))),
          const SizedBox(height: 20),
          Text('Waiting for GCash', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          const Text('Finish paying in GCash. This page updates by itself when it’s done.', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          summary,
          const SizedBox(height: 24),
          if (t.checkoutUrl != null)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: HiveColors.gcashBlue, foregroundColor: HiveColors.white),
              onPressed: () => ref.read(urlOpenerProvider)(Uri.parse(t.checkoutUrl!)),
              child: const Text('Open GCash again'),
            ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('topup-check'),
            onPressed: () => ref.invalidate(topupProvider(widget.reference)),
            child: const Text('I’ve paid: check now'),
          ),
          if (t.expiresAt != null) ...[
            const SizedBox(height: 12),
            Text('This checkout closes at ${HiveFormat.time(t.expiresAt)}.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          ],
        ],
      );
    }
    final expired = t.status == 'expired';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        icon(expired ? Icons.timer_off_rounded : Icons.close_rounded, HiveColors.ember),
        const SizedBox(height: 16),
        Text(expired ? 'This top-up timed out' : 'The payment didn’t go through', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 6),
        Text(
          t.failureReason ?? 'No money was taken for this top-up. You can try again.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        summary,
        const SizedBox(height: 24),
        FilledButton(onPressed: () => context.go('/wallet'), child: const Text('Try again')),
      ],
    );
  }
}
