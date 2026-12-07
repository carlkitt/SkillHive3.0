import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// A session: tutor, real open times with seats left, reviews, and the three actions:
/// Start the Buzz (chat), Request Session (a request card in chat), Catch the Skill! (book).
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  String? _slotId;

  Future<String?> _openChat(SessionDetail s) async {
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': s.tutor.id});
      return res.obj('conversation').str('id');
    } catch (e) {
      if (mounted) showError(context, e);
      return null;
    }
  }

  Future<void> _buzz(SessionDetail s) async {
    if (!requireAccount(context, ref, 'Log in to message tutors.')) return;
    final id = await _openChat(s);
    if (id != null && mounted) context.push('/chat/$id');
  }

  Future<void> _request(SessionDetail s) async {
    if (!requireAccount(context, ref, 'Log in to request a session.')) return;
    final request = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _RequestDialog(title: s.title),
    );
    if (request == null) return;
    final id = await _openChat(s);
    if (id == null) return;
    try {
      await ref
          .read(apiProvider)
          .post(
            '/conversations/$id/messages',
            body: {
              'clientId': 'req-${DateTime.now().microsecondsSinceEpoch}',
              'sessionRequest': {'topic': request.$1, if (request.$2.isNotEmpty) 'preferredTime': request.$2},
            },
          );
      if (mounted) context.push('/chat/$id');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _book(Slot slot) async {
    if (!requireAccount(context, ref, 'Log in to book a session.')) return;
    await showCheckoutSheet(context, slot.id);
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(sessionDetailProvider(widget.sessionId));
    final slots = ref.watch(sessionSlotsProvider(widget.sessionId));
    final me = ref.watch(meProvider);
    final open = (slots.value ?? const <Slot>[]).where((s) => s.status == 'scheduled' && !s.full).toList();
    final selected = open.where((s) => s.id == _slotId).firstOrNull ?? open.firstOrNull;
    final own = detail.value != null && me?.id == detail.value!.tutor.id;

    return Scaffold(
      appBar: AppBar(title: const Text('Session')),
      bottomNavigationBar: detail.value == null || own
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: LayoutBuilder(
                      builder: (context, box) => Row(
                        children: [
                          IconButton.outlined(
                            tooltip: 'Start the Buzz',
                            onPressed: () => _buzz(detail.value!),
                            icon: const Icon(Icons.chat_bubble_outline_rounded),
                          ),
                          const SizedBox(width: 8),
                          // Phones keep the room for "Catch the Skill!"; the request is an icon there.
                          if (box.maxWidth >= 520)
                            OutlinedButton(onPressed: () => _request(detail.value!), child: const Text('Request Session'))
                          else
                            IconButton.outlined(
                              key: const ValueKey('session-request'),
                              tooltip: 'Request Session',
                              onPressed: () => _request(detail.value!),
                              icon: const Icon(Icons.edit_calendar_rounded),
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey('session-book'),
                              onPressed: selected == null ? null : () => _book(selected),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Flexible(child: Text('Catch the Skill!', overflow: TextOverflow.ellipsis)),
                                  const SizedBox(width: 8),
                                  HoneyAmount(detail.value!.priceHoney, style: const TextStyle(fontWeight: FontWeight.w800), iconSize: 16),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
      body: AsyncView(
        value: detail,
        onRetry: () => ref.invalidate(sessionDetailProvider(widget.sessionId)),
        builder: (s) => PageBody(
          onRefresh: () async {
            ref.invalidate(sessionDetailProvider(widget.sessionId));
            ref.invalidate(sessionSlotsProvider(widget.sessionId));
          },
          children: [
            _Header(session: s),
            const SectionTitle('Pick a time'),
            AsyncView(
              value: slots,
              onRetry: () => ref.invalidate(sessionSlotsProvider(widget.sessionId)),
              builder: (list) => list.isEmpty
                  ? const InfoStrip(text: 'No open times right now. Request a session and the tutor can open one for you.')
                  : RadioGroup<String>(
                      groupValue: selected?.id,
                      onChanged: (id) => setState(() => _slotId = id),
                      child: Column(
                        children: [for (final slot in list) _SlotTile(slot: slot, selectable: open.contains(slot))],
                      ),
                    ),
            ),
            if (s.description.isNotEmpty) ...[const SectionTitle('About this session'), Text(s.description)],
            if (s.skills.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final k in s.skills) Chip(label: Text(k))]),
            ],
            _Reviews(sessionId: s.id),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.session});

  final SessionDetail session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = session.tutor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatusChip(session.category.name, color: session.category.color, icon: categoryIcon(session.category.icon)),
        const SizedBox(height: 8),
        Text(session.title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            onTap: () => context.push('/tutor/${t.id}'),
            leading: PersonAvatar.of(t, size: 44),
            title: Text(t.fullName),
            subtitle: Text([if (t.schoolLine.isNotEmpty) t.schoolLine, '${HiveFormat.count(t.tutor?.sessionsDone ?? 0)} sessions done'].join(' · ')),
            trailing: RatingText(avg: session.ratingAvg, count: session.ratingCount),
          ),
        ),
      ],
    );
  }
}

class _SlotTile extends StatelessWidget {
  const _SlotTile({required this.slot, required this.selectable});

  final Slot slot;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seats = slot.live
        ? const LiveBadge()
        : slot.full
        ? const StatusChip('Full', color: HiveColors.ember)
        : StatusChip('${slot.seatsLeft} ${slot.seatsLeft == 1 ? 'seat' : 'seats'} left', color: HiveColors.leaf);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: RadioListTile<String>(
        key: ValueKey('slot-${slot.id}'),
        value: slot.id,
        enabled: selectable,
        title: Text(slot.when, style: theme.textTheme.titleSmall),
        subtitle: Text([slot.where, if (slot.topic != null) slot.topic!].join(' · ')),
        secondary: seats,
      ),
    );
  }
}

class _Reviews extends ConsumerWidget {
  const _Reviews({required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviews = ref.watch(sessionReviewsProvider(sessionId)).value;
    if (reviews == null || reviews.items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Reviews'),
        for (final r in reviews.items)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (r.learner != null) PersonAvatar.of(r.learner!, size: 32),
                      const SizedBox(width: 8),
                      Expanded(child: Text(r.learner?.fullName ?? 'A learner', style: Theme.of(context).textTheme.labelLarge)),
                      for (var i = 1; i <= 5; i++) Icon(i <= r.rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 16, color: HiveColors.honey),
                    ],
                  ),
                  if (r.comment.isNotEmpty) ...[const SizedBox(height: 6), Text(r.comment)],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        if (!requireAccount(context, ref, 'Log in to mark reviews helpful.')) return;
                        try {
                          await ref.read(apiProvider).post('/reviews/${r.id}/helpful');
                          ref.invalidate(sessionReviewsProvider(sessionId));
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                      icon: const Icon(Icons.thumb_up_alt_outlined, size: 16),
                      label: Text('Helpful (${r.helpfulCount})'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _RequestDialog extends StatefulWidget {
  const _RequestDialog({required this.title});

  final String title;

  @override
  State<_RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<_RequestDialog> {
  late final _topic = TextEditingController(text: widget.title);
  final _time = TextEditingController();

  @override
  void dispose() {
    _topic.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Request a session'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('The tutor gets a request card in HiveChat and can accept it and open a time for you.'),
          const SizedBox(height: 12),
          TextField(
            controller: _topic,
            decoration: const InputDecoration(labelText: 'What do you need help with?'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _time,
            decoration: const InputDecoration(labelText: 'When suits you? (optional)', hintText: 'e.g. Saturday afternoon'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (_topic.text.trim().length < 2) return;
            Navigator.pop(context, (_topic.text.trim(), _time.text.trim()));
          },
          child: const Text('Send request'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Checkout sheet

Future<void> showCheckoutSheet(BuildContext context, String slotId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => CheckoutSheet(slotId: slotId),
  );
}

/// Voucher, price, discount, you pay, balance after, Top up, Pay N Honey, Add to HiveCart.
class CheckoutSheet extends ConsumerStatefulWidget {
  const CheckoutSheet({super.key, required this.slotId});

  final String slotId;

  @override
  ConsumerState<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends ConsumerState<CheckoutSheet> {
  String? _voucherId;

  Future<void> _pay(Quote q) async {
    try {
      final res = await ref.read(apiProvider).post('/bookings', body: {'slotId': widget.slotId, 'voucherItemId': _voucherId, 'expectedPaidHoney': q.paidHoney});
      ref.read(sessionProvider.notifier).setWallet(WalletState.fromJson(res.obj('wallet')));
      ref.invalidate(bookingsProvider);
      ref.invalidate(sessionSlotsProvider);
      ref.invalidate(missionsProvider);
      final id = res.obj('booking').str('id');
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.pop(context);
      router.push('/booked/$id');
    } catch (e) {
      ref.invalidate(quoteProvider((widget.slotId, _voucherId)));
      if (mounted) showError(context, e);
    }
  }

  Future<void> _addToCart() async {
    try {
      await ref.read(apiProvider).post('/cart/items', body: {'slotId': widget.slotId, 'voucherItemId': _voucherId});
      ref.invalidate(cartProvider);
      if (!mounted) return;
      final router = GoRouter.of(context);
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Added to HiveCart.'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(label: 'View', onPressed: () => router.push('/cart')),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = ref.watch(quoteProvider((widget.slotId, _voucherId)));
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: AsyncView(
          value: quote,
          onRetry: () => ref.invalidate(quoteProvider((widget.slotId, _voucherId))),
          builder: (q) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(q.sessionTitle, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('${q.slot.when} · ${q.slot.where}', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 16),
              if (q.vouchers.isNotEmpty)
                DropdownButtonFormField<String?>(
                  key: const ValueKey('checkout-voucher'),
                  initialValue: _voucherId,
                  decoration: const InputDecoration(labelText: 'Voucher', prefixIcon: Icon(Icons.local_offer_outlined)),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('No voucher')),
                    for (final v in q.vouchers) DropdownMenuItem<String?>(value: v.id, child: Text('${v.name} · −${HiveFormat.honey(v.discountHoney ?? 0)}')),
                  ],
                  onChanged: (v) => setState(() => _voucherId = v),
                ),
              const SizedBox(height: 12),
              _Line('Price', q.priceHoney),
              if (q.discountHoney > 0) _Line('Voucher', -q.discountHoney),
              const Divider(height: 20),
              _Line('You pay', q.paidHoney, bold: true),
              const SizedBox(height: 8),
              _Line('Your balance', q.balance, muted: true),
              _Line('Balance after', q.balanceAfter, muted: true),
              const SizedBox(height: 12),
              if (q.problem != null)
                InfoStrip(text: q.problem!.message, icon: Icons.block_rounded, color: HiveColors.ember, background: HiveColors.ember.withValues(alpha: 0.10))
              else if (q.shortBy > 0)
                InfoStrip(
                  text: 'You need ${HiveFormat.honey(q.shortBy)} more. Top up with GCash, then come back.',
                  icon: Icons.account_balance_wallet_outlined,
                  background: HiveColors.honeySoft,
                  color: HiveColors.propolis,
                )
              else if (q.cancelDeadline != null)
                InfoStrip(text: 'Cancel before ${HiveFormat.dateTime(q.cancelDeadline)} for a full refund.', icon: Icons.verified_user_outlined),
              const SizedBox(height: 16),
              if (q.shortBy > 0 && q.problem == null)
                FilledButton.icon(
                  key: const ValueKey('checkout-topup'),
                  onPressed: () {
                    final router = GoRouter.of(context);
                    Navigator.pop(context);
                    router.go('/wallet');
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Top up'),
                )
              else
                SizedBox(
                  height: 52,
                  child: BusyButton(
                    key: const ValueKey('checkout-pay'),
                    label: 'Pay ${HiveFormat.honey(q.paidHoney)}',
                    onPressed: q.canBook ? () => _pay(q) : null,
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('checkout-add-cart'),
                onPressed: q.problem == null ? _addToCart : null,
                icon: const Icon(Icons.shopping_basket_outlined),
                label: const Text('Add to HiveCart'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.amount, {this.bold = false, this.muted = false});

  final String label;
  final int amount;
  final bool bold;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = bold ? theme.textTheme.titleMedium : theme.textTheme.bodyLarge?.copyWith(color: muted ? theme.colorScheme.onSurfaceVariant : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(amount < 0 ? '−${HiveFormat.honey(-amount)}' : HiveFormat.honey(amount), style: style),
        ],
      ),
    );
  }
}
