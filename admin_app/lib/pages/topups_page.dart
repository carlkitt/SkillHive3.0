import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

StatusChip topupChip(String status) => switch (status) {
  'honey_added' => const StatusChip('Honey added', tone: Tone.good, icon: Icons.check),
  'awaiting_gcash' => const StatusChip('Awaiting GCash', tone: Tone.warn),
  'failed' => const StatusChip('Failed', tone: Tone.bad),
  'expired' => const StatusChip('Expired'),
  _ => StatusChip(status),
};

/// A "from – to" button that opens the date-range picker; dates are Manila calendar days.
class DateRangeButton extends StatelessWidget {
  const DateRangeButton({super.key, required this.from, required this.to, required this.onChanged, this.allowClear = true});

  final String? from;
  final String? to;
  final void Function(String? from, String? to) onChanged;
  final bool allowClear;

  static String ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final label = from == null ? 'Any date' : (from == to ? HiveFormat.calendarDay(from) : '${HiveFormat.calendarDay(from)} – ${HiveFormat.calendarDay(to)}');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: () async {
            final now = HiveFormat.manila(DateTime.now());
            final today = DateTime(now.year, now.month, now.day);
            final picked = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2024),
              lastDate: today,
              initialDateRange: from == null ? null : DateTimeRange(start: DateTime.parse(from!), end: DateTime.parse(to ?? from!)),
            );
            if (picked != null) onChanged(ymd(picked.start), ymd(picked.end));
          },
          icon: const Icon(Icons.date_range),
          label: Text(label),
        ),
        if (allowClear && from != null) IconButton(tooltip: 'Any date', onPressed: () => onChanged(null, null), icon: const Icon(Icons.close)),
      ],
    );
  }
}

/// GCash top-ups through PayMongo: who paid, how much, and whether the Honey arrived.
class TopupsPage extends ConsumerStatefulWidget {
  const TopupsPage({super.key});

  @override
  ConsumerState<TopupsPage> createState() => _TopupsPageState();
}

class _TopupsPageState extends ConsumerState<TopupsPage> {
  String? _status;
  String _q = '';
  String? _from;
  String? _to;
  int _page = 1;
  String? _selected;

  TopupQuery get _query => (status: _status, q: _q, from: _from, to: _to, page: _page);

  void _set(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  Future<void> _recheck(Topup t) async {
    final ok = await runAction(
      context,
      () async {
        final json = await ref.read(apiProvider).post('/admin/topups/${t.reference}/recheck');
        final status = json.obj('topup').str('status');
        if (mounted) showInfo(context, status == 'honey_added' ? 'PayMongo confirmed the payment; the Honey was added.' : 'PayMongo still shows it unpaid.');
      },
    );
    if (ok) {
      ref.invalidate(topupsProvider);
      ref.invalidate(dashboardProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(topupsProvider(_query));
    return PageFrame(
      title: 'Top-ups',
      subtitle: 'GCash payments that buy Honey.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SearchBox(hint: 'Reference, name or username', onChanged: (q) => _set(() => _q = q)),
              FilterDropdown<String?>(
                label: 'Status',
                value: _status,
                options: const [(null, 'Any status'), ('honey_added', 'Honey added'), ('awaiting_gcash', 'Awaiting GCash'), ('failed', 'Failed'), ('expired', 'Expired')],
                onChanged: (v) => _set(() => _status = v),
              ),
              DateRangeButton(from: _from, to: _to, onChanged: (f, t) => _set(() {
                _from = f;
                _to = t;
              })),
            ],
          ),
          const SizedBox(height: 12),
          if (list.value case final data?) ...[
            Text(
              'Paid in this list: ${HiveFormat.pesos(data.totals.pesos)} · ${HiveFormat.honey(data.totals.honey)} from ${HiveFormat.count(data.totals.count)} top-ups',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
          ],
          Expanded(
            child: AsyncView(
              value: list,
              onRetry: () => ref.invalidate(topupsProvider(_query)),
              data: (data) {
                final selected = data.page.items.where((t) => t.reference == _selected).firstOrNull;
                return SplitView(
                  list: HiveTable<Topup>(
                    columns: const [
                      TableCol('Reference', flex: 2),
                      TableCol('Student', flex: 3),
                      TableCol('Amount', flex: 2, numeric: true),
                      TableCol('Started', flex: 2),
                      TableCol('Status', flex: 2),
                    ],
                    rows: data.page.items,
                    isSelected: (t) => t.reference == _selected,
                    onTap: (t) => setState(() => _selected = t.reference),
                    empty: const EmptyState(icon: Icons.account_balance_wallet_outlined, title: 'No top-ups found'),
                    cells: (t) => [
                      Text(t.reference),
                      TwoLine(t.user.fullName, '@${t.user.username}'),
                      TwoLine(HiveFormat.pesos(t.pesos), HiveFormat.honey(t.honey)),
                      Text(HiveFormat.dateTime(t.createdAt)),
                      topupChip(t.status),
                    ],
                    footer: Pager(page: data.page.page, hasMore: data.page.hasMore, total: data.page.total, onPage: (p) => setState(() => _page = p)),
                  ),
                  detail: selected == null
                      ? null
                      : DetailPanel(
                          title: selected.reference,
                          subtitle: '${HiveFormat.pesos(selected.pesos)} for ${HiveFormat.honey(selected.honey)}',
                          onClose: () => setState(() => _selected = null),
                          actions: [
                            if (selected.status == 'awaiting_gcash' || selected.status == 'expired' || selected.status == 'failed')
                              OutlinedButton.icon(onPressed: () => _recheck(selected), icon: const Icon(Icons.sync), label: const Text('Ask PayMongo again')),
                          ],
                          children: [
                            Row(children: [topupChip(selected.status)]),
                            const PanelHeading('Top-up'),
                            Fact('Student', '${selected.user.fullName} (@${selected.user.username})'),
                            Fact('Started', HiveFormat.dateTime(selected.createdAt)),
                            Fact('Expires', HiveFormat.dateTime(selected.expiresAt)),
                            Fact('Honey added', HiveFormat.dateTime(selected.honeyAddedAt)),
                            if (selected.failureReason != null) Fact('Why it failed', selected.failureReason),
                            const PanelHeading('PayMongo'),
                            Fact('Payment intent', selected.intentId),
                            Fact('Payment', selected.paymentId),
                            Fact('Mode', selected.livemode == null ? null : (selected.livemode! ? 'Live' : 'Test')),
                            Fact('Last checked', HiveFormat.dateTime(selected.lastCheckedAt)),
                          ],
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
