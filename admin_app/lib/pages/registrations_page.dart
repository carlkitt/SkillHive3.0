import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

const _skipReasons = {
  'not_found': 'no longer exists',
  'not_pending': 'already reviewed',
  'not_strong': 'roster match below 85',
  'username_taken': 'username already taken',
  'student_id_registered': 'student ID already has an account',
};

String matchReason(String r) {
  if (r.startsWith('name:')) return 'name ${r.substring(5)}% alike';
  return switch (r) {
    'student_id' => 'same student ID',
    'course' => 'same course',
    'year' => 'same year',
    'college' => 'same college',
    'inactive' => 'roster entry inactive',
    _ => r,
  };
}

void _refreshSignups(WidgetRef ref) {
  ref.invalidate(registrationsProvider);
  ref.invalidate(registrationDetailProvider);
  ref.invalidate(batchesProvider);
  ref.invalidate(dashboardProvider);
}

/// Sign-ups waiting for review, matched against the enrolled-students roster.
class RegistrationsPage extends ConsumerStatefulWidget {
  const RegistrationsPage({super.key});

  @override
  ConsumerState<RegistrationsPage> createState() => _RegistrationsPageState();
}

class _RegistrationsPageState extends ConsumerState<RegistrationsPage> {
  String _status = 'pending';
  String _q = '';
  int? _minScore;
  String _sort = 'newest';
  int _page = 1;
  String? _selected;
  final _ticked = <String>{};

  RegistrationQuery get _query => (status: _status, q: _q, minScore: _minScore, sort: _sort, page: _page);

  void _set(VoidCallback change) => setState(() {
    change();
    _page = 1;
    _ticked.clear();
  });

  Future<void> _bulkApprove({required bool selectedOnly}) async {
    final count = _ticked.length;
    final ok = await confirm(
      context,
      title: selectedOnly ? 'Approve $count sign-ups?' : 'Approve every strong match?',
      body: selectedOnly
          ? 'Each gets an account and can log in at once. Sign-ups below a strong roster match (85) are skipped. You can undo the whole batch until the accounts are used.'
          : 'Every pending sign-up with a strong roster match (85 or more) gets an account. You can undo the whole batch until the accounts are used.',
      action: 'Approve',
    );
    if (!ok || !mounted) return;
    try {
      final result = await ref.read(apiProvider).post(
        '/admin/registrations/bulk-approve',
        body: selectedOnly ? {'registrationIds': _ticked.toList()} : const <String, Object?>{},
      );
      _ticked.clear();
      _refreshSignups(ref);
      if (mounted) await _showBulkResult(result);
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  Future<void> _showBulkResult(Json result) {
    final approved = result.objs('approved');
    final skipped = result.objs('skipped');
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approved.isEmpty ? 'Nobody was approved' : 'Approved ${approved.length}'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (approved.isNotEmpty) Text('${approved.length} ${approved.length == 1 ? 'account was' : 'accounts were'} created; each student was notified.'),
              if (skipped.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Skipped ${skipped.length}:', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final s in skipped) Text('• ${s.optStr('username') ?? s.str('registrationId')}: ${_skipReasons[s.str('reason')] ?? s.str('reason')}'),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(registrationsProvider(_query));
    final strong = ref.watch(dashboardProvider).value?.attention.strongMatches ?? 0;

    return PageFrame(
      title: 'Registrations',
      subtitle: 'Approve students whose details match the enrolled-students roster.',
      actions: [
        OutlinedButton.icon(onPressed: () => showDialog<void>(context: context, builder: (_) => const _BatchesDialog()), icon: const Icon(Icons.history), label: const Text('Approval batches')),
        if (_ticked.isNotEmpty)
          FilledButton.icon(onPressed: () => _bulkApprove(selectedOnly: true), icon: const Icon(Icons.done_all), label: Text('Approve selected (${_ticked.length})'))
        else if (_status == 'pending')
          FilledButton.icon(
            onPressed: strong > 0 ? () => _bulkApprove(selectedOnly: false) : null,
            icon: const Icon(Icons.done_all),
            label: Text(strong > 0 ? 'Approve all strong matches ($strong)' : 'No strong matches'),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SearchBox(hint: 'Name, username or student ID', onChanged: (q) => _set(() => _q = q)),
              FilterDropdown<String>(
                label: 'Status',
                value: _status,
                options: const [('pending', 'Waiting'), ('approved', 'Approved'), ('rejected', 'Rejected'), ('all', 'All')],
                onChanged: (v) => _set(() => _status = v),
              ),
              FilterDropdown<int?>(
                label: 'Roster match',
                value: _minScore,
                options: const [(null, 'Any score'), (85, 'Strong (85+)'), (50, 'Fair (50+)')],
                onChanged: (v) => _set(() => _minScore = v),
              ),
              FilterDropdown<String>(
                label: 'Order',
                value: _sort,
                options: const [('newest', 'Newest first'), ('oldest', 'Oldest first'), ('score', 'Best match first')],
                onChanged: (v) => _set(() => _sort = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SplitView(
              detailWidth: 460,
              list: AsyncView(
                value: list,
                onRetry: () => ref.invalidate(registrationsProvider(_query)),
                data: (page) {
                  final pending = page.items.where((r) => r.pending).toList();
                  final allTicked = pending.isNotEmpty && pending.every((r) => _ticked.contains(r.id));
                  return HiveTable<Registration>(
                    leading: (
                      header: Checkbox(
                        value: allTicked,
                        onChanged: pending.isEmpty
                            ? null
                            : (v) => setState(() {
                                if (v ?? false) {
                                  _ticked.addAll(pending.map((r) => r.id));
                                } else {
                                  _ticked.removeAll(pending.map((r) => r.id));
                                }
                              }),
                      ),
                      cell: (r) => r.pending
                          ? Checkbox(
                              value: _ticked.contains(r.id),
                              onChanged: (v) => setState(() => (v ?? false) ? _ticked.add(r.id) : _ticked.remove(r.id)),
                            )
                          : const SizedBox(),
                    ),
                    columns: const [
                      TableCol('Student', flex: 3),
                      TableCol('Student ID', flex: 2),
                      TableCol('Course', flex: 3),
                      TableCol('Match', flex: 1),
                      TableCol('Signed up', flex: 2),
                    ],
                    rows: page.items,
                    isSelected: (r) => r.id == _selected,
                    onTap: (r) => setState(() => _selected = r.id),
                    empty: EmptyState(
                      icon: Icons.how_to_reg_outlined,
                      title: _status == 'pending' ? 'No sign-ups waiting' : 'No sign-ups found',
                    ),
                    cells: (r) => [
                      TwoLine(r.fullName, '@${r.username}${r.wantsToTutor ? ' · wants to tutor' : ''}'),
                      Text(r.studentId),
                      Text(r.courseYear.isEmpty ? '—' : r.courseYear, overflow: TextOverflow.ellipsis),
                      ScoreChip(r.bestScore),
                      r.pending ? Text(HiveFormat.ago(r.createdAt)) : StatusChip(r.status == 'approved' ? 'Approved' : 'Rejected', tone: r.status == 'approved' ? Tone.good : Tone.bad),
                    ],
                    footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
                  );
                },
              ),
              detail: _selected == null ? null : _RegistrationDetail(id: _selected!, onClose: () => setState(() => _selected = null)),
            ),
          ),
        ],
      ),
    );
  }
}

class _RegistrationDetail extends ConsumerWidget {
  const _RegistrationDetail({required this.id, required this.onClose});

  final String id;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(registrationDetailProvider(id));
    final api = ref.watch(apiProvider);
    return AsyncView(
      value: detail,
      onRetry: () => ref.invalidate(registrationDetailProvider(id)),
      data: (r) {
        final blocked = r.usernameTaken || r.studentIdRegistered;
        return DetailPanel(
          title: r.fullName,
          subtitle: '@${r.username} · signed up ${HiveFormat.dateTime(r.createdAt)}',
          onClose: onClose,
          actions: [
            if (r.pending) ...[
              OutlinedButton(onPressed: () => _reject(context, ref, r), child: const Text('Reject')),
              FilledButton.icon(
                onPressed: blocked ? null : () => _approve(context, ref, r),
                icon: const Icon(Icons.check),
                label: const Text('Approve'),
              ),
            ],
          ],
          children: [
            Row(
              children: [
                ScoreChip(r.bestScore),
                const SizedBox(width: 8),
                if (r.strongMatch) const StatusChip('Strong match', tone: Tone.good),
                if (!r.pending) ...[const SizedBox(width: 8), StatusChip(r.status == 'approved' ? 'Approved' : 'Rejected', tone: r.status == 'approved' ? Tone.good : Tone.bad)],
              ],
            ),
            if (blocked) ...[
              const SizedBox(height: 12),
              _Warning([
                if (r.usernameTaken) 'The username @${r.username} is already taken by another account.',
                if (r.studentIdRegistered) 'Student ID ${r.studentId} already has an account.',
              ]),
            ],
            if (r.idPhotoUrl != null) ...[
              const PanelHeading('School ID photo'),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AuthImage(api: api, url: r.idPhotoUrl!, height: 200, fit: BoxFit.contain, semanticLabel: 'School ID photo of ${r.fullName}'),
              ),
            ],
            const PanelHeading('What they entered'),
            Fact('Student ID', r.studentId),
            Fact('Course', r.courseYear),
            Fact('College', r.college),
            Fact('Email', r.email),
            Fact('Wants to tutor', r.wantsToTutor ? 'Yes' : 'No'),
            if (r.referrer != null) Fact('Invited by', '${r.referrer!.fullName} (@${r.referrer!.username})'),
            if (r.reviewNote != null) Fact('Review note', r.reviewNote),
            const PanelHeading('Roster matches'),
            if (r.linkedRoster != null) _RosterCard(entry: r.linkedRoster!, label: 'Linked by an admin', score: null, reasons: const []),
            if (r.matches.isEmpty) const Text('No roster entry looks like this student.'),
            for (final m in r.matches)
              _RosterCard(
                entry: m.roster,
                score: m.score,
                reasons: m.reasons,
                label: m.rosterId == r.linkedRosterId ? 'Linked' : null,
                onLink: r.pending && m.rosterId != r.linkedRosterId ? () => _link(context, ref, r, m.rosterId) : null,
              ),
          ],
        );
      },
    );
  }

  Future<void> _approve(BuildContext context, WidgetRef ref, Registration r) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Approve ${r.fullName}?',
      intro: 'They get an account and can log in at once.${r.bestScore < 85 ? ' Their roster match is only ${r.bestScore}: check the ID photo first.' : ''}',
      fields: const [TextSpec('note', 'Note (optional)', lines: 2, maxLength: 1000)],
      submit: 'Approve',
      onSubmit: (v) => api.post('/admin/registrations/${r.id}/approve', body: v),
    );
    if (values != null) {
      _refreshSignups(ref);
      if (context.mounted) showInfo(context, '${r.fullName} was approved and notified.');
    }
  }

  Future<void> _reject(BuildContext context, WidgetRef ref, Registration r) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Reject ${r.fullName}?',
      intro: 'They can see your reason and sign up again.',
      fields: const [TextSpec('note', 'Reason', required: true, lines: 3, maxLength: 1000, hint: 'e.g. The ID photo is unreadable; please sign up again with a clear photo.')],
      submit: 'Reject',
      danger: true,
      onSubmit: (v) => api.post('/admin/registrations/${r.id}/reject', body: v),
    );
    if (values != null) {
      _refreshSignups(ref);
      if (context.mounted) showInfo(context, 'Sign-up rejected.');
    }
  }

  Future<void> _link(BuildContext context, WidgetRef ref, Registration r, String rosterId) async {
    final ok = await runAction(
      context,
      () => ref.read(apiProvider).post('/admin/registrations/${r.id}/link', body: {'rosterId': rosterId}),
      done: 'Linked to that roster entry.',
    );
    if (ok) _refreshSignups(ref);
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(child: Text(lines.join('\n'), style: TextStyle(color: scheme.onErrorContainer))),
        ],
      ),
    );
  }
}

class _RosterCard extends StatelessWidget {
  const _RosterCard({required this.entry, required this.score, required this.reasons, this.label, this.onLink});

  final RosterEntry? entry;
  final int? score;
  final List<String> reasons;
  final String? label;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: TwoLine(e?.fullName ?? 'Removed roster entry', e == null ? null : '${e.studentId}${e.courseYear.isEmpty ? '' : ' · ${e.courseYear}'}')),
                if (score != null) ScoreChip(score!),
              ],
            ),
            if (e?.college != null) Text(e!.college!, style: text.bodySmall),
            if (reasons.isNotEmpty) ...[const SizedBox(height: 4), Text(reasons.map(matchReason).join(' · '), style: text.bodySmall)],
            if (label != null || onLink != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (label != null) StatusChip(label!, tone: Tone.info, icon: Icons.link),
                  const Spacer(),
                  if (onLink != null) TextButton.icon(onPressed: onLink, icon: const Icon(Icons.link), label: const Text('Link to this entry')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Bulk approvals, newest first; the newest can be undone until its accounts are used.
class _BatchesDialog extends ConsumerWidget {
  const _BatchesDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final batches = ref.watch(batchesProvider);
    return AlertDialog(
      title: const Text('Approval batches'),
      content: SizedBox(
        width: 520,
        height: 360,
        child: AsyncView(
          value: batches,
          onRetry: () => ref.invalidate(batchesProvider),
          data: (page) => page.items.isEmpty
              ? const EmptyState(icon: Icons.history, title: 'No bulk approvals yet')
              : ListView.separated(
                  itemCount: page.items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final b = page.items[i];
                    return ListTile(
                      title: Text('${b.approvedCount} approved'),
                      subtitle: Text(b.undoneAt == null ? HiveFormat.dateTime(b.createdAt) : '${HiveFormat.dateTime(b.createdAt)} · undone ${HiveFormat.dateTime(b.undoneAt)}'),
                      trailing: b.undoneAt != null
                          ? const StatusChip('Undone')
                          : b.isLatest
                          ? OutlinedButton(onPressed: () => _undo(context, ref, b), child: const Text('Undo'))
                          : null,
                    );
                  },
                ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }

  Future<void> _undo(BuildContext context, WidgetRef ref, ApprovalBatch b) async {
    final ok = await confirm(
      context,
      title: 'Undo this batch?',
      body: 'The ${b.approvedCount} accounts it created are removed and their sign-ups go back to the queue.',
      action: 'Undo batch',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    try {
      final result = await ref.read(apiProvider).post('/admin/registrations/batches/${b.id}/undo');
      _refreshSignups(ref);
      if (context.mounted) showInfo(context, '${result.integer('restored')} sign-ups are back in the queue.');
    } catch (e) {
      if (context.mounted) showProblem(context, e);
    }
  }
}
