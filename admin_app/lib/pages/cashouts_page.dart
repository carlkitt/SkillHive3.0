import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/files.dart';
import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

enum CashoutTab {
  due('Due', 'requested', 'due'),
  open('Open', 'requested', 'any'),
  paid('Paid', 'paid', 'any'),
  rejected('Rejected', 'rejected', 'any'),
  all('All', 'all', 'any');

  const CashoutTab(this.label, this.status, this.when);

  final String label;
  final String status;
  final String when;
}

StatusChip cashoutChip(Cashout c) => switch (c.status) {
  'paid' => const StatusChip('Paid', tone: Tone.good, icon: Icons.check),
  'rejected' => const StatusChip('Rejected', tone: Tone.bad),
  _ when c.overdue => const StatusChip('Overdue', tone: Tone.bad, icon: Icons.schedule),
  _ when c.due => const StatusChip('Due', tone: Tone.honey),
  _ => const StatusChip('Requested', tone: Tone.info),
};

void refreshMoney(WidgetRef ref) {
  ref.invalidate(cashoutsProvider);
  ref.invalidate(cashoutSummaryProvider);
  ref.invalidate(cashoutDetailProvider);
  ref.invalidate(dashboardProvider);
}

/// Tutors' GCash payouts: pay what's due each Sunday, with the GCash reference and receipt.
class CashoutsPage extends ConsumerStatefulWidget {
  const CashoutsPage({super.key});

  @override
  ConsumerState<CashoutsPage> createState() => _CashoutsPageState();
}

class _CashoutsPageState extends ConsumerState<CashoutsPage> {
  CashoutTab _tab = CashoutTab.due;
  int _page = 1;
  String? _selected;

  CashoutQuery get _query => (status: _tab.status, when: _tab.when, page: _page);

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(cashoutsProvider(_query));
    final summary = ref.watch(cashoutSummaryProvider).value;

    return PageFrame(
      title: 'Cash-outs',
      subtitle: 'Requests are paid by GCash on Sundays. Mark each one paid with its GCash reference.',
      actions: [
        OutlinedButton.icon(onPressed: () => refreshMoney(ref), icon: const Icon(Icons.refresh), label: const Text('Refresh')),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (summary != null) ...[_SummaryStrip(summary), const SizedBox(height: 16)],
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<CashoutTab>(
              showSelectedIcon: false,
              segments: [
                for (final t in CashoutTab.values)
                  ButtonSegment(
                    value: t,
                    label: Text(t == CashoutTab.due && summary != null && summary.due.count > 0 ? 'Due (${summary.due.count})' : t.label),
                  ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() {
                _tab = s.first;
                _page = 1;
                _selected = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SplitView(
              list: AsyncView(
                value: list,
                onRetry: () => ref.invalidate(cashoutsProvider(_query)),
                data: (page) => HiveTable<Cashout>(
                  columns: const [
                    TableCol('Tutor', flex: 3),
                    TableCol('GCash', flex: 3),
                    TableCol('Amount', flex: 2, numeric: true),
                    TableCol('Payout', flex: 2),
                    TableCol('Status', flex: 2),
                  ],
                  rows: page.items,
                  isSelected: (c) => c.id == _selected,
                  onTap: (c) => setState(() => _selected = c.id),
                  empty: EmptyState(
                    icon: Icons.payments_outlined,
                    title: _tab == CashoutTab.due ? 'Nothing to pay today' : 'No cash-outs here',
                    body: _tab == CashoutTab.due ? 'Requests show here on their payout Sunday.' : null,
                  ),
                  cells: (c) => [
                    TwoLine(c.tutor.fullName, '@${c.tutor.username}'),
                    TwoLine(c.gcashName, HiveFormat.gcash(c.gcashNumber)),
                    TwoLine(HiveFormat.pesos(c.pesos), HiveFormat.honey(c.honey)),
                    Text(HiveFormat.calendarDay(c.payoutDate)),
                    cashoutChip(c),
                  ],
                  footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
                ),
              ),
              detail: _selected == null ? null : CashoutDetail(id: _selected!, onClose: () => setState(() => _selected = null)),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip(this.s);

  final CashoutSummary s;

  @override
  Widget build(BuildContext context) {
    final upcoming = s.byPayoutDate.where((b) => b.payoutDate.compareTo(s.today) > 0).toList();
    final next = upcoming.isEmpty ? null : upcoming.first;
    return TileGrid(
      minWidth: 240,
      children: [
        StatTile(
          label: 'Due now',
          value: HiveFormat.pesos(s.due.pesos),
          caption: '${s.due.count} ${s.due.count == 1 ? 'request' : 'requests'} · ${HiveFormat.honey(s.due.honey)}',
          icon: Icons.payments_outlined,
          tone: s.due.count > 0 ? Tone.honey : Tone.neutral,
        ),
        StatTile(
          label: 'Overdue',
          value: HiveFormat.count(s.overdue.count),
          caption: s.overdue.count == 0 ? 'None missed' : '${HiveFormat.pesos(s.overdue.pesos)} past their Sunday',
          icon: Icons.schedule,
          tone: s.overdue.count > 0 ? Tone.bad : Tone.neutral,
        ),
        StatTile(
          label: next == null ? 'Next payout' : 'Next payout · ${HiveFormat.calendarDay(next.payoutDate)}',
          value: next == null ? '—' : HiveFormat.pesos(next.bucket.pesos),
          caption: next == null ? 'No requests for later Sundays' : '${next.bucket.count} ${next.bucket.count == 1 ? 'request' : 'requests'}',
          icon: Icons.event_outlined,
        ),
      ],
    );
  }
}

class CashoutDetail extends ConsumerWidget {
  const CashoutDetail({super.key, required this.id, required this.onClose});

  final String id;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(cashoutDetailProvider(id));
    return AsyncView(
      value: detail,
      onRetry: () => ref.invalidate(cashoutDetailProvider(id)),
      data: (c) {
        final api = ref.watch(apiProvider);
        return DetailPanel(
          title: '${HiveFormat.pesos(c.pesos)} to ${c.tutor.fullName}',
          subtitle: '${HiveFormat.honey(c.honey)} · requested ${HiveFormat.dateTime(c.createdAt)}',
          onClose: onClose,
          actions: [
            if (c.requested) ...[
              OutlinedButton(
                key: const ValueKey('cashout-reject'),
                onPressed: () => _reject(context, ref, c),
                child: const Text('Reject'),
              ),
              Tooltip(
                message: c.due ? '' : 'Payable from ${HiveFormat.calendarDay(c.payoutDate)}.',
                child: FilledButton.icon(
                  key: const ValueKey('cashout-mark-paid'),
                  onPressed: c.due ? () => _markPaid(context, ref, c) : null,
                  icon: const Icon(Icons.check),
                  label: const Text('Mark paid'),
                ),
              ),
            ],
          ],
          children: [
            Row(children: [cashoutChip(c)]),
            const PanelHeading('Send to'),
            Card(
              color: HiveColors.gcashBlue.withValues(alpha: 0.06),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_outlined, color: HiveColors.gcashBlue),
                    const SizedBox(width: 12),
                    Expanded(child: TwoLine(c.gcashName, 'GCash ${HiveFormat.gcash(c.gcashNumber)}')),
                    IconButton(
                      tooltip: 'Copy GCash number',
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: c.gcashNumber.replaceAll(RegExp(r'D'), '')));
                        if (context.mounted) showInfo(context, 'GCash number copied.');
                      },
                      icon: const Icon(Icons.copy),
                    ),
                  ],
                ),
              ),
            ),
            const PanelHeading('Request'),
            Fact('Tutor', '${c.tutor.fullName} (@${c.tutor.username})'),
            Fact('Amount', '${HiveFormat.pesos(c.pesos)} for ${HiveFormat.honey(c.honey)}'),
            Fact('Payout date', HiveFormat.calendarDay(c.payoutDate)),
            Fact('Requested', HiveFormat.dateTime(c.createdAt)),
            if (c.status == 'paid') ...[
              const PanelHeading('Paid'),
              Fact('GCash reference', c.gcashReference),
              Fact('Paid', HiveFormat.dateTime(c.paidAt)),
              if (c.receiptUrl != null) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => _showReceipt(context, api, c.receiptUrl!),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AuthImage(api: api, url: c.receiptUrl!, height: 220, fit: BoxFit.contain, semanticLabel: 'Payout receipt'),
                  ),
                ),
              ] else
                const Fact('Receipt', 'None attached'),
            ],
            if (c.status == 'rejected') ...[
              const PanelHeading('Rejected'),
              Fact('Reason', c.rejectReason),
              Fact('Rejected', HiveFormat.dateTime(c.rejectedAt)),
              const Text('The Honey went back to the tutor\'s wallet.'),
            ],
          ],
        );
      },
    );
  }

  Future<void> _markPaid(BuildContext context, WidgetRef ref, Cashout c) async {
    final done = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => MarkPaidDialog(cashout: c));
    if (done == true) {
      refreshMoney(ref);
      if (context.mounted) showInfo(context, 'Marked paid. ${c.tutor.fullName} was notified.');
    }
  }

  Future<void> _reject(BuildContext context, WidgetRef ref, Cashout c) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Reject this cash-out?',
      intro: '${HiveFormat.honey(c.honey)} goes back to ${c.tutor.fullName}\'s wallet, and they see your reason.',
      fields: const [TextSpec('reason', 'Reason', required: true, lines: 3, maxLength: 300, hint: 'e.g. The GCash name doesn\'t match the account.')],
      submit: 'Reject',
      danger: true,
      onSubmit: (v) => api.post('/admin/cashouts/${c.id}/reject', body: v),
    );
    if (values != null) {
      refreshMoney(ref);
      if (context.mounted) showInfo(context, 'Cash-out rejected; the Honey is back in the tutor\'s wallet.');
    }
  }

  void _showReceipt(BuildContext context, HiveApi api, String url) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Stack(
          children: [
            Padding(padding: const EdgeInsets.all(16), child: AuthImage(api: api, url: url, fit: BoxFit.contain, semanticLabel: 'Payout receipt')),
            Positioned(top: 4, right: 4, child: IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))),
          ],
        ),
      ),
    );
  }
}

/// The GCash reference (required) and the receipt screenshot (optional), sent as one multipart form.
class MarkPaidDialog extends ConsumerStatefulWidget {
  const MarkPaidDialog({super.key, required this.cashout});

  final Cashout cashout;

  @override
  ConsumerState<MarkPaidDialog> createState() => _MarkPaidDialogState();
}

class _MarkPaidDialogState extends ConsumerState<MarkPaidDialog> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  PickedFile? _receipt;
  bool _busy = false;
  String? _referenceError;
  String? _problem;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final file = await ref.read(filesProvider).pick(extensions: const ['png', 'jpg', 'jpeg', 'webp'], dialogTitle: 'Choose the GCash receipt');
      if (file != null && mounted) setState(() => _receipt = file);
    } catch (e) {
      if (mounted) setState(() => _problem = messageOf(e));
    }
  }

  Future<void> _submit() async {
    setState(() {
      _referenceError = null;
      _problem = null;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).upload(
        '/admin/cashouts/${widget.cashout.id}/mark-paid',
        fields: {'gcashReference': _reference.text.trim()},
        fileField: _receipt == null ? null : 'receipt',
        fileBytes: _receipt?.bytes,
        filename: _receipt?.name,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _referenceError = e.fieldErrors['gcashReference'];
        _problem = _referenceError == null ? e.displayMessage : null;
      });
      _form.currentState!.validate();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = messageOf(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cashout;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Mark as paid'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Send ${HiveFormat.pesos(c.pesos)} by GCash to ${c.gcashName} (${HiveFormat.gcash(c.gcashNumber)}), then enter the reference number from the GCash receipt.'),
              const SizedBox(height: 16),
              TextFormField(
                key: const ValueKey('markpaid-reference'),
                controller: _reference,
                autofocus: true,
                enabled: !_busy,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'GCash reference number'),
                validator: (v) {
                  if (_referenceError != null) return _referenceError;
                  final t = (v ?? '').trim();
                  if (t.length < 4) return 'Enter the GCash reference number.';
                  return null;
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('markpaid-receipt'),
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.attach_file),
                    label: Text(_receipt == null ? 'Attach receipt (optional)' : 'Change receipt'),
                  ),
                  const SizedBox(width: 12),
                  if (_receipt != null) ...[
                    Expanded(child: Text(_receipt!.name, overflow: TextOverflow.ellipsis)),
                    IconButton(tooltip: 'Remove receipt', onPressed: _busy ? null : () => setState(() => _receipt = null), icon: const Icon(Icons.close)),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text('The tutor is notified and can see the reference${_receipt == null ? '' : ' and receipt'}.', style: Theme.of(context).textTheme.bodySmall),
              if (_problem != null) ...[
                const SizedBox(height: 12),
                Semantics(liveRegion: true, child: Text(_problem!, style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600))),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('markpaid-submit'),
          onPressed: _busy ? null : _submit,
          child: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Mark paid'),
        ),
      ],
    );
  }
}
