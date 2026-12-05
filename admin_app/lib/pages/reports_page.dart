import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/files.dart';
import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'topups_page.dart' show DateRangeButton;

enum ReportKind {
  summary('summary', 'Summary', 'Money in and out, sign-ups and classes for the period.', Icons.summarize_outlined),
  topups('topups', 'Top-ups', 'Every GCash top-up, with its PayMongo reference.', Icons.account_balance_wallet_outlined),
  cashouts('cashouts', 'Cash-outs', 'Tutor payouts: requested, paid and rejected.', Icons.payments_outlined),
  bookings('bookings', 'Bookings', 'Seats booked, with the Honey paid and any voucher.', Icons.event_available_outlined),
  ledger('honey-ledger', 'Honey ledger', 'Every Honey movement in every wallet.', Icons.receipt_long_outlined),
  users('users', 'Users', 'Accounts created in the period.', Icons.people_outline);

  const ReportKind(this.slug, this.label, this.description, this.icon);

  final String slug;
  final String label;
  final String description;
  final IconData icon;
}

const auditActions = [
  ('', 'Every action'),
  ('cashout.', 'Cash-outs'),
  ('registration.', 'Sign-up reviews'),
  ('roster.', 'Roster changes'),
  ('tutor_application.', 'Tutor applications'),
  ('user.', 'User accounts'),
  ('wallet.adjusted', 'Honey corrections'),
  ('topup.', 'Top-up rechecks'),
  ('live.', 'Classes ended by an admin'),
  ('announcement.', 'Announcements'),
  ('report.', 'Report downloads'),
  ('auth.', 'Sign-ins and passwords'),
  ('category.', 'Categories'),
  ('featured.', 'Featured tutors'),
  ('shop_item.', 'Shop items'),
  ('mission.', 'Missions'),
];

/// CSV and PDF reports for a date range, and the audit trail of every admin action.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  late String _from;
  late String _to;
  String? _busy;
  String _action = '';
  int _auditPage = 1;

  @override
  void initState() {
    super.initState();
    final now = HiveFormat.manila(DateTime.now());
    _from = DateRangeButton.ymd(DateTime(now.year, now.month));
    _to = DateRangeButton.ymd(DateTime(now.year, now.month, now.day));
  }

  Future<void> _download(ReportKind kind, String format) async {
    setState(() => _busy = '${kind.slug}.$format');
    try {
      final file = await ref.read(apiProvider).download('/admin/reports/${kind.slug}', query: {'from': _from, 'to': _to, 'format': format});
      final where = await ref.read(filesProvider).save(
        filename: file.filename,
        bytes: file.bytes,
        mimeType: format == 'pdf' ? 'application/pdf' : 'text/csv',
        dialogTitle: 'Save the ${kind.label.toLowerCase()} report',
      );
      ref.invalidate(auditLogProvider);
      if (where != null && mounted) {
        final rows = file.headers['x-report-rows'];
        final truncated = file.headers['x-report-truncated'] == 'true';
        showInfo(
          context,
          truncated
              ? 'Saved, but only the first $rows rows fit in a ${format.toUpperCase()}. Narrow the dates${format == 'pdf' ? ' or use the CSV' : ''} for the rest.'
              : 'Saved ${rows ?? ''} rows to $where.',
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final audit = ref.watch(auditLogProvider((action: _action, page: _auditPage)));
    final text = Theme.of(context).textTheme;
    return PageFrame(
      title: 'Reports',
      subtitle: 'Download a report for any period, and see who did what.',
      scroll: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Period', style: text.titleSmall),
              const SizedBox(width: 12),
              DateRangeButton(
                from: _from,
                to: _to,
                allowClear: false,
                onChanged: (f, t) => setState(() {
                  if (f != null && t != null) {
                    _from = f;
                    _to = t;
                  }
                }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TileGrid(
            minWidth: 300,
            children: [
              for (final k in ReportKind.values)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [Icon(k.icon, size: 20), const SizedBox(width: 8), Text(k.label, style: text.titleMedium)]),
                        const SizedBox(height: 6),
                        SizedBox(height: 40, child: Text(k.description, style: text.bodySmall)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (final f in const ['csv', 'pdf']) ...[
                              OutlinedButton.icon(
                                onPressed: _busy != null ? null : () => _download(k, f),
                                icon: _busy == '${k.slug}.$f'
                                    ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                    : Icon(f == 'pdf' ? Icons.picture_as_pdf_outlined : Icons.table_view_outlined, size: 18),
                                label: Text(f.toUpperCase()),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(child: Semantics(header: true, child: Text('Audit trail', style: text.titleLarge))),
              FilterDropdown<String>(
                label: 'Show',
                value: _action,
                options: auditActions,
                onChanged: (v) => setState(() {
                  _action = v;
                  _auditPage = 1;
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 520,
            child: AsyncView(
              value: audit,
              onRetry: () => ref.invalidate(auditLogProvider),
              data: (page) => HiveTable<AuditEntry>(
                columns: const [TableCol('When', flex: 2), TableCol('Who', flex: 2), TableCol('What', flex: 2), TableCol('Details', flex: 5)],
                rows: page.items,
                empty: const EmptyState(icon: Icons.history, title: 'Nothing recorded'),
                cells: (e) => [
                  Text(HiveFormat.dateTime(e.createdAt)),
                  Text(e.actor == null ? 'System' : '@${e.actor!.username}', overflow: TextOverflow.ellipsis),
                  Text(e.action, overflow: TextOverflow.ellipsis),
                  Tooltip(
                    message: _details(e.details, pretty: true),
                    child: Text(_details(e.details), overflow: TextOverflow.ellipsis, maxLines: 2, style: text.bodySmall),
                  ),
                ],
                footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _auditPage = p)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _details(Object? details, {bool pretty = false}) {
    if (details == null) return '';
    if (details is Map && details.isEmpty) return '';
    return pretty ? const JsonEncoder.withIndent('  ').convert(details) : jsonEncode(details);
  }
}
