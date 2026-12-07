import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// The Honey wallet: balance, GCash top-up (packs or another amount) and recent activity.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(walletProvider);
    final txs = ref.watch(transactionsProvider);
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Honey wallet')),
      body: AsyncView(
        value: page,
        onRetry: () => ref.invalidate(walletProvider),
        builder: (w) => PageBody(
          onRefresh: () async {
            ref.invalidate(walletProvider);
            ref.invalidate(transactionsProvider);
          },
          children: [
            _BalanceCard(wallet: w.wallet, tutor: me?.isTutor == true),
            const SectionTitle('Top up with GCash'),
            if (!w.options.available)
              const InfoStrip(text: 'GCash top-ups aren’t available right now. Please try again later.', icon: Icons.cloud_off_rounded)
            else
              TopupForm(options: w.options),
            if (w.pending.isNotEmpty) ...[
              const SectionTitle('Waiting for GCash'),
              for (final t in w.pending)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(Icons.hourglass_top_rounded, color: HiveColors.honey),
                    title: Text('${HiveFormat.pesos(t.pesos)} → ${HiveFormat.honey(t.honey)}'),
                    subtitle: Text('${t.reference} · started ${HiveFormat.ago(t.createdAt)}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/wallet/topup/${t.reference}'),
                  ),
                ),
            ],
            const SectionTitle('Recent activity'),
            AsyncView(
              value: txs,
              onRetry: () => ref.invalidate(transactionsProvider),
              builder: (p) => p.items.isEmpty
                  ? const Padding(padding: EdgeInsets.all(16), child: Text('Your Honey activity shows here.'))
                  : Card(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final t in p.items)
                            ListTile(
                              leading: Icon(
                                t.amount >= 0 ? Icons.south_west_rounded : Icons.north_east_rounded,
                                color: t.amount >= 0 ? HiveColors.leaf : HiveColors.muted,
                              ),
                              title: Text(t.label),
                              subtitle: Text([HiveFormat.dateTime(t.createdAt), if (t.note != null) t.note!].join(' · ')),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${t.amount >= 0 ? '+' : '−'}${HiveFormat.count(t.amount.abs())}',
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                  Text('Balance ${HiveFormat.count(t.balanceAfter)}', style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.wallet, required this.tutor});

  final WalletState wallet;
  final bool tutor;

  @override
  Widget build(BuildContext context) {
    const ink = HiveColors.propolis;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: HiveColors.honeySoft, borderRadius: BorderRadius.circular(HiveTheme.cardRadius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your Honey', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: ink)),
          const SizedBox(height: 4),
          HoneyAmount(
            wallet.balance,
            key: const ValueKey('wallet-balance'),
            style: Theme.of(context).textTheme.displaySmall?.copyWith(color: ink, fontWeight: FontWeight.w800),
          ),
          if (tutor) ...[
            const SizedBox(height: 8),
            Text(
              'Ready to cash out: ${HiveFormat.honey(wallet.cashable)}${wallet.cashoutHeld > 0 ? ' · on the way to GCash: ${HiveFormat.honey(wallet.cashoutHeld)}' : ''}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ink),
            ),
          ],
        ],
      ),
    );
  }
}

/// Packs (100/200/500/1,000 pesos), any other amount in steps, and "Pay ₱X with GCash".
class TopupForm extends ConsumerStatefulWidget {
  const TopupForm({super.key, required this.options});

  final TopupOptions options;

  @override
  ConsumerState<TopupForm> createState() => _TopupFormState();
}

class _TopupFormState extends ConsumerState<TopupForm> {
  late int _pesos = widget.options.packs.isNotEmpty ? widget.options.packs[min(1, widget.options.packs.length - 1)].pesos : widget.options.minPesos;
  final _other = TextEditingController();
  bool _custom = false;

  static int min(int a, int b) => a < b ? a : b;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  int get _amount => _custom ? (int.tryParse(_other.text) ?? 0) : _pesos;

  Future<void> _pay() async {
    final problem = widget.options.problemWith(_amount);
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    try {
      final res = await ref.read(apiProvider).post('/wallet/topups', body: {'pesos': _amount});
      final topup = Topup.fromJson(res.obj('topup'));
      ref.invalidate(walletProvider);
      final url = topup.checkoutUrl;
      if (url != null) {
        final opened = await ref.read(urlOpenerProvider)(Uri.parse(url));
        if (!opened && mounted) showMessage(context, 'Couldn’t open GCash. Use “Open GCash again” on the next screen.');
      }
      if (mounted) context.push('/wallet/topup/${topup.reference}');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.options;
    final amount = _amount;
    final problem = _custom && _other.text.isNotEmpty ? o.problemWith(amount) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 520 ? 4 : 2;
            final w = (c.maxWidth - (cols - 1) * 8) / cols;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in o.packs)
                  SizedBox(
                    width: w,
                    child: _PackTile(
                      pack: p,
                      selected: !_custom && _pesos == p.pesos,
                      onTap: () => setState(() {
                        _custom = false;
                        _pesos = p.pesos;
                      }),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('topup-amount'),
          controller: _other,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onTap: () => setState(() => _custom = true),
          onChanged: (_) => setState(() => _custom = true),
          decoration: InputDecoration(
            labelText: 'Another amount',
            prefixText: '₱ ',
            helperText: 'From ${HiveFormat.pesos(o.minPesos)} to ${HiveFormat.pesos(o.maxPesos)}, in steps of ${HiveFormat.pesos(o.stepPesos)}',
            errorText: problem,
          ),
        ),
        const SizedBox(height: 12),
        if (amount > 0 && problem == null)
          Text(
            'You get ${HiveFormat.honey(o.honeyFor(amount))} (${o.honeyPer100Pesos} Honey per ₱100).',
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        const SizedBox(height: 12),
        SizedBox(
          height: 54,
          child: BusyButton(
            key: const ValueKey('topup-pay'),
            label: 'Pay ${HiveFormat.pesos(amount)} with GCash',
            style: FilledButton.styleFrom(backgroundColor: HiveColors.gcashBlue, foregroundColor: HiveColors.white),
            onPressed: amount > 0 && problem == null ? _pay : null,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'You’ll finish paying in GCash. Honey is added as soon as GCash confirms.',
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _PackTile extends StatelessWidget {
  const _PackTile({required this.pack, required this.selected, required this.onTap});

  final TopupPack pack;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: ValueKey('pack-${pack.pesos}'),
      color: selected ? HiveColors.honeySoft : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? HiveColors.honey : scheme.outlineVariant, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            children: [
              HoneyAmount(pack.honey, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: selected ? HiveColors.propolis : null)),
              const SizedBox(height: 2),
              Text(HiveFormat.pesos(pack.pesos), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: selected ? HiveColors.propolis : null)),
            ],
          ),
        ),
      ),
    );
  }
}
