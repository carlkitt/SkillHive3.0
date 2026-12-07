import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../auth/auth_screens.dart';

/// Cash out earned Honey to GCash: amount (with Max), the pesos it makes, the GCash account
/// (Change needs the password), the Sunday payout date, and the history.
class CashoutScreen extends ConsumerStatefulWidget {
  const CashoutScreen({super.key});

  @override
  ConsumerState<CashoutScreen> createState() => _CashoutScreenState();
}

class _CashoutScreenState extends ConsumerState<CashoutScreen> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// The session's wallet is kept current by live events and by End; the summary may still be
  /// reloading (a screen under the call screen doesn't refresh until it shows again).
  int _cashable(TutorSummary s) => ref.read(meProvider)?.wallet.cashable ?? s.wallet.cashable;

  Future<void> _request(TutorSummary s) async {
    final honey = int.tryParse(_amount.text) ?? 0;
    final cashable = _cashable(s);
    if (honey < s.rules.minHoney) {
      showMessage(context, 'The smallest cash-out is ${HiveFormat.honey(s.rules.minHoney)}.');
      return;
    }
    if (honey > cashable) {
      showMessage(context, 'You can cash out up to ${HiveFormat.honey(cashable)}.');
      return;
    }
    try {
      final res = await ref.read(apiProvider).post('/cashouts', body: {'honey': honey});
      final c = Cashout.fromJson(res.obj('cashout'));
      _amount.clear();
      ref.invalidate(tutorSummaryProvider);
      ref.invalidate(cashoutsProvider);
      await ref.read(sessionProvider.notifier).refreshMe();
      if (mounted) {
        showMessage(context, 'Requested! ${HiveFormat.pesos(c.pesos)} goes to GCash ${HiveFormat.gcash(c.gcashNumber)} on ${HiveFormat.calendarDay(c.payoutDate)}.');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(tutorSummaryProvider);
    final account = ref.watch(cashoutAccountProvider);
    final history = ref.watch(cashoutsProvider);
    final liveCashable = ref.watch(meProvider.select((m) => m?.wallet.cashable));
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Cash out')),
      body: AsyncView(
        value: summary,
        onRetry: () => ref.invalidate(tutorSummaryProvider),
        builder: (s) {
          final honey = int.tryParse(_amount.text) ?? 0;
          final cashable = liveCashable ?? s.wallet.cashable;
          final gcash = account.value?.gcash;
          return PageBody(
            maxWidth: 620,
            onRefresh: () async {
              ref.invalidate(tutorSummaryProvider);
              ref.invalidate(cashoutAccountProvider);
              ref.invalidate(cashoutsProvider);
            },
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: HiveColors.honeySoft, borderRadius: BorderRadius.circular(HiveTheme.cardRadius)),
                child: Row(
                  children: [
                    const Text('Ready to cash out', style: TextStyle(color: HiveColors.propolis)),
                    const Spacer(),
                    HoneyAmount(cashable, style: theme.textTheme.titleLarge?.copyWith(color: HiveColors.propolis)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('cashout-amount'),
                controller: _amount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Honey to cash out',
                  helperText: 'At least ${HiveFormat.honey(s.rules.minHoney)}',
                  suffixIcon: TextButton(
                    key: const ValueKey('cashout-max'),
                    onPressed: () => setState(() => _amount.text = '$cashable'),
                    child: const Text('Max'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('You get ${HiveFormat.pesos(honey * s.rules.pesosPerHoney)} in GCash', style: theme.textTheme.titleMedium),
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.account_balance_wallet_rounded, color: HiveColors.gcashBlue),
                  title: Text(gcash == null ? 'No GCash account yet' : HiveFormat.gcash(gcash.number)),
                  subtitle: Text(gcash?.name ?? 'Add the GCash number your payouts go to'),
                  trailing: TextButton(
                    key: const ValueKey('cashout-change-gcash'),
                    onPressed: () => showDialog<void>(context: context, builder: (_) => _GcashDialog(current: gcash)),
                    child: Text(gcash == null ? 'Add' : 'Change'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              InfoStrip(
                icon: Icons.calendar_month_rounded,
                text: 'Cash-outs are paid on Sundays. Request now and it’s paid on ${HiveFormat.calendarDay(s.rules.payoutDateIfRequestedNow)}.',
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: BusyButton(
                  key: const ValueKey('cashout-submit'),
                  label: 'Request cash-out',
                  onPressed: gcash == null || !s.canRequest || honey <= 0 ? null : () => _request(s),
                ),
              ),
              if (!s.canRequest)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('You can cash out once you have ${HiveFormat.honey(s.rules.minHoney)} earned.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                ),
              const SectionTitle('History'),
              AsyncView(
                value: history,
                onRetry: () => ref.invalidate(cashoutsProvider),
                builder: (p) => p.items.isEmpty
                    ? const Text('Your cash-outs show here.')
                    : Column(children: [for (final c in p.items) _CashoutTile(cashout: c)]),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CashoutTile extends ConsumerWidget {
  const _CashoutTile({required this.cashout});

  final Cashout cashout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = cashout;
    final (label, color) = switch (c.status) {
      'paid' => ('Paid', HiveColors.leaf),
      'rejected' => ('Returned', HiveColors.ember),
      _ => ('Pays ${HiveFormat.calendarDay(c.payoutDate)}', HiveColors.honey),
    };
    return Card(
      key: ValueKey('cashout-${c.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text('${HiveFormat.honey(c.honey)} → ${HiveFormat.pesos(c.pesos)}'),
        subtitle: Text(
          [
            'GCash ${HiveFormat.gcash(c.gcashNumber)}',
            if (c.gcashReference != null) 'Ref ${c.gcashReference}',
            if (c.rejectReason != null) c.rejectReason!,
            'Asked ${HiveFormat.date(c.createdAt)}',
          ].join(' · '),
        ),
        trailing: StatusChip(label, color: color),
        onTap: c.receiptUrl == null
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (dialog) => Dialog(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(padding: const EdgeInsets.all(12), child: Text('GCash receipt', style: Theme.of(context).textTheme.titleMedium)),
                      Flexible(child: AuthImage(api: ref.read(apiProvider), url: c.receiptUrl!, fit: BoxFit.contain)),
                      TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Close')),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _GcashDialog extends ConsumerStatefulWidget {
  const _GcashDialog({this.current});

  final GcashAccount? current;

  @override
  ConsumerState<_GcashDialog> createState() => _GcashDialogState();
}

class _GcashDialogState extends ConsumerState<_GcashDialog> {
  late final _number = TextEditingController(text: widget.current?.number ?? '');
  late final _name = TextEditingController(text: widget.current?.name ?? '');
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await ref.read(apiProvider).put(
        '/cashouts/account',
        body: {'number': _number.text.trim(), 'name': _name.text.trim(), 'password': _password.text},
      );
      ref.invalidate(cashoutAccountProvider);
      if (mounted) {
        Navigator.pop(context);
        showMessage(context, 'GCash account saved.');
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('GCash account'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null) FormNotice(_error!),
            TextField(
              controller: _number,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'GCash number', hintText: '0917 555 0142'),
            ),
            const SizedBox(height: 12),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name on the account')),
            const SizedBox(height: 12),
            PasswordField(controller: _password, label: 'Your SkillHive password', helper: 'Needed to change where your payouts go'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        BusyButton(label: 'Save', onPressed: _save),
      ],
    );
  }
}
