import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';

/// What needs attention now, today at a glance, the payout schedule and the ledger check.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider);
    final updated = dashboard.value?.generatedAt;
    return PageFrame(
      title: 'Dashboard',
      subtitle: updated == null ? 'What needs you today.' : 'What needs you today · updated ${HiveFormat.time(updated)}',
      scroll: true,
      actions: [
        OutlinedButton.icon(onPressed: () => ref.invalidate(dashboardProvider), icon: const Icon(Icons.refresh), label: const Text('Refresh')),
      ],
      child: AsyncView(
        value: dashboard,
        onRetry: () => ref.invalidate(dashboardProvider),
        data: (d) => _DashboardBody(d),
      ),
    );
  }
}

class _DashboardBody extends StatelessWidget {
  const _DashboardBody(this.d);

  final Dashboard d;

  @override
  Widget build(BuildContext context) {
    final a = d.attention;
    final text = Theme.of(context).textTheme;
    final users = d.users;
    final today = d.today;

    Widget heading(String label) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Semantics(header: true, child: Text(label, style: text.titleMedium)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Needs attention'),
        TileGrid(
          children: [
            StatTile(
              key: const ValueKey('tile-cashouts'),
              label: 'Cash-outs to pay',
              value: HiveFormat.count(a.cashoutsDue),
              caption: a.cashoutsDue == 0
                  ? 'Nothing due'
                  : '${HiveFormat.pesos(d.cashouts.due.pesos)}${a.cashoutsOverdue > 0 ? ' · ${a.cashoutsOverdue} overdue' : ''}',
              icon: Icons.payments_outlined,
              tone: a.cashoutsOverdue > 0 ? Tone.bad : (a.cashoutsDue > 0 ? Tone.honey : Tone.neutral),
              onTap: () => context.go('/cashouts'),
            ),
            StatTile(
              label: 'Sign-ups to review',
              value: HiveFormat.count(a.pendingRegistrations),
              caption: a.strongMatches > 0 ? '${a.strongMatches} strong roster matches' : 'No strong matches',
              icon: Icons.how_to_reg_outlined,
              tone: a.pendingRegistrations > 0 ? Tone.warn : Tone.neutral,
              onTap: () => context.go('/registrations'),
            ),
            StatTile(
              label: 'Tutor applications',
              value: HiveFormat.count(a.pendingTutorApplications),
              caption: 'Waiting for a decision',
              icon: Icons.verified_outlined,
              tone: a.pendingTutorApplications > 0 ? Tone.warn : Tone.neutral,
              onTap: () => context.go('/tutor-applications'),
            ),
            StatTile(
              label: 'Unread support chats',
              value: HiveFormat.count(a.unreadSupport),
              caption: 'Students waiting for a reply',
              icon: Icons.support_agent_outlined,
              tone: a.unreadSupport > 0 ? Tone.warn : Tone.neutral,
              onTap: () => context.go('/support'),
            ),
            StatTile(
              label: 'Top-ups awaiting GCash',
              value: HiveFormat.count(d.awaitingTopups),
              caption: 'Started, not yet paid',
              icon: Icons.account_balance_wallet_outlined,
              onTap: () => context.go('/topups'),
            ),
            StatTile(
              label: 'Live now',
              value: HiveFormat.count(d.liveSessions),
              caption: d.liveSessions == 1 ? 'session in progress' : 'sessions in progress',
              icon: Icons.videocam_outlined,
              tone: d.liveSessions > 0 ? Tone.good : Tone.neutral,
              onTap: () => context.go('/sessions'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        heading('Today · ${HiveFormat.calendarDay(today.optStr('date'))}'),
        TileGrid(
          minWidth: 180,
          children: [
            StatTile(label: 'New students', value: HiveFormat.count(today.integer('newUsers')), icon: Icons.person_add_alt),
            StatTile(label: 'Bookings', value: HiveFormat.count(today.integer('bookings')), icon: Icons.event_available_outlined),
            StatTile(label: 'Sessions done', value: HiveFormat.count(today.integer('completedSessions')), icon: Icons.task_alt),
            StatTile(
              label: 'Top-ups',
              value: HiveFormat.pesos(today.number('topupPesos')),
              caption: '${today.integer('topups')} paid',
              icon: Icons.add_card_outlined,
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 900;
            final left = _PayoutSchedule(d.cashouts);
            final right = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionCard(
                  title: 'Students',
                  child: Column(
                    children: [
                      Fact('Active accounts', HiveFormat.count(users.integer('active'))),
                      Fact('Forager Bees (tutors)', HiveFormat.count(users.integer('tutors'))),
                      Fact('Apprentice Bees only', HiveFormat.count(users.integer('learnersOnly'))),
                      Fact('New this week', HiveFormat.count(users.integer('newThisWeek'))),
                      Fact('Deactivated', HiveFormat.count(users.integer('deactivated'))),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const _LedgerCheck(),
              ],
            );
            if (!wide) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 16), right]);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(flex: 3, child: left), const SizedBox(width: 16), Expanded(flex: 2, child: right)],
            );
          },
        ),
      ],
    );
  }
}

/// Cash-outs still to pay, by the Sunday they're due.
class _PayoutSchedule extends StatelessWidget {
  const _PayoutSchedule(this.s);

  final CashoutSummary s;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SectionCard(
      title: 'Payout schedule',
      trailing: TextButton(onPressed: () => context.go('/cashouts'), child: const Text('Open cash-outs')),
      child: s.byPayoutDate.isEmpty
          ? const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No cash-out requests waiting.'))
          : Column(
              children: [
                for (final b in s.byPayoutDate)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Text(HiveFormat.calendarDay(b.payoutDate), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                              const SizedBox(width: 8),
                              if (b.payoutDate.compareTo(s.today) < 0)
                                const StatusChip('Overdue', tone: Tone.bad)
                              else if (b.payoutDate == s.today)
                                const StatusChip('Due today', tone: Tone.honey),
                            ],
                          ),
                        ),
                        SizedBox(width: 90, child: Text('${b.bucket.count} ${b.bucket.count == 1 ? 'request' : 'requests'}', style: text.bodySmall)),
                        SizedBox(width: 110, child: Text(HiveFormat.pesos(b.bucket.pesos), textAlign: TextAlign.right, style: text.bodyMedium)),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Rebuilds every balance from its ledger on request; anything listed is drift to investigate.
class _LedgerCheck extends ConsumerStatefulWidget {
  const _LedgerCheck();

  @override
  ConsumerState<_LedgerCheck> createState() => _LedgerCheckState();
}

class _LedgerCheckState extends ConsumerState<_LedgerCheck> {
  bool _run = false;

  @override
  Widget build(BuildContext context) {
    final result = _run ? ref.watch(ledgerAuditProvider) : null;
    return SectionCard(
      title: 'Ledger check',
      trailing: TextButton(
        onPressed: result?.isLoading ?? false
            ? null
            : () {
                if (_run) ref.invalidate(ledgerAuditProvider);
                setState(() => _run = true);
              },
        child: Text(_run ? 'Check again' : 'Run check'),
      ),
      child: switch (result) {
        null => const Text('Rebuilds every Honey and points balance from its history and lists any that differ.'),
        AsyncValue(isLoading: true) => const LinearProgressIndicator(),
        AsyncValue(:final error?) => Text(messageOf(error), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        AsyncValue(:final value?) => _LedgerResult(value),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

class _LedgerResult extends StatelessWidget {
  const _LedgerResult(this.json);

  final Json json;

  @override
  Widget build(BuildContext context) {
    final honey = json.obj('honey');
    final honeyDrift = honey.objs('drift');
    final pointsDrift = json.obj('points').objs('drift');
    final clean = json.flag('clean');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            StatusChip(clean ? 'All balances match' : 'Differences found', tone: clean ? Tone.good : Tone.bad, icon: clean ? Icons.check : Icons.warning_amber),
            const SizedBox(width: 8),
            Text('${HiveFormat.count(honey.integer('checkedUsers'))} wallets checked', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        for (final d in honeyDrift)
          Fact(
            'Honey · ${d.str('userId')}',
            'wallet ${HiveFormat.honey(d.obj('wallet').integer('balance'))} · history says ${HiveFormat.honey(d.obj('ledger').integer('balance'))}',
          ),
        for (final d in pointsDrift)
          Fact('Points · ${d.str('userId')}', 'balance ${HiveFormat.count(d.integer('points'))} · history says ${HiveFormat.count(d.integer('ledger'))}'),
      ],
    );
  }
}
