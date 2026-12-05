import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

/// Students asking to become Forager Bees (tutors).
class TutorApplicationsPage extends ConsumerStatefulWidget {
  const TutorApplicationsPage({super.key});

  @override
  ConsumerState<TutorApplicationsPage> createState() => _TutorApplicationsPageState();
}

class _TutorApplicationsPageState extends ConsumerState<TutorApplicationsPage> {
  String _status = 'pending';
  int _page = 1;
  String? _selected;

  ({String status, int page}) get _query => (status: _status, page: _page);

  void _refresh() {
    ref.invalidate(tutorApplicationsProvider);
    ref.invalidate(dashboardProvider);
    ref.invalidate(usersProvider);
  }

  Future<void> _decide(TutorApplication a, {required bool approve}) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: approve ? 'Make ${a.user.fullName} a tutor?' : 'Turn down ${a.user.fullName}?',
      intro: approve
          ? 'They can create sessions and earn Honey at once.'
          : 'They see your reason and can apply again later.',
      fields: [
        approve
            ? const TextSpec('note', 'Note to the student (optional)', lines: 2, maxLength: 1000)
            : const TextSpec('note', 'Reason', required: true, lines: 3, maxLength: 1000, hint: 'e.g. Attend a few more sessions first, then apply again.'),
      ],
      submit: approve ? 'Approve' : 'Turn down',
      danger: !approve,
      onSubmit: (v) => api.post('/admin/tutor-applications/${a.user.id}/${approve ? 'approve' : 'reject'}', body: v),
    );
    if (values != null) {
      setState(() => _selected = null);
      _refresh();
      if (mounted) showInfo(context, approve ? '${a.user.fullName} is now a Forager Bee.' : 'Application turned down.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(tutorApplicationsProvider(_query));
    return PageFrame(
      title: 'Tutor applications',
      subtitle: 'Students who want to teach. Approve to let them create sessions.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'pending', label: Text('Waiting')),
                ButtonSegment(value: 'approved', label: Text('Approved')),
                ButtonSegment(value: 'rejected', label: Text('Turned down')),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() {
                _status = s.first;
                _page = 1;
                _selected = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: AsyncView(
              value: list,
              onRetry: () => ref.invalidate(tutorApplicationsProvider(_query)),
              data: (page) {
                final selected = page.items.where((a) => a.user.id == _selected).firstOrNull;
                return SplitView(
                  list: HiveTable<TutorApplication>(
                    columns: const [
                      TableCol('Student', flex: 3),
                      TableCol('Teaches', flex: 4),
                      TableCol('Attended', flex: 1, numeric: true),
                      TableCol('Applied', flex: 2),
                    ],
                    rows: page.items,
                    isSelected: (a) => a.user.id == _selected,
                    onTap: (a) => setState(() => _selected = a.user.id),
                    empty: EmptyState(icon: Icons.verified_outlined, title: _status == 'pending' ? 'No applications waiting' : 'None here'),
                    cells: (a) => [
                      TwoLine(a.user.fullName, '@${a.user.username}${a.studentId == null ? '' : ' · ${a.studentId}'}'),
                      Text([...a.categories, ...a.skills].join(', '), overflow: TextOverflow.ellipsis, maxLines: 2),
                      Text('${a.sessionsAttended}'),
                      Text(HiveFormat.ago(a.submittedAt)),
                    ],
                    footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
                  ),
                  detail: selected == null
                      ? null
                      : DetailPanel(
                          title: selected.user.fullName,
                          subtitle: '@${selected.user.username} · level ${selected.user.level}',
                          onClose: () => setState(() => _selected = null),
                          actions: [
                            if (selected.status == 'pending') ...[
                              OutlinedButton(onPressed: () => _decide(selected, approve: false), child: const Text('Turn down')),
                              FilledButton.icon(onPressed: () => _decide(selected, approve: true), icon: const Icon(Icons.check), label: const Text('Approve')),
                            ],
                          ],
                          children: [
                            if (selected.headline != null) Text(selected.headline!, style: Theme.of(context).textTheme.titleSmall),
                            if (selected.about != null) ...[const SizedBox(height: 6), Text(selected.about!)],
                            const PanelHeading('Wants to teach'),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final c in selected.categories) StatusChip(c, tone: Tone.honey),
                                for (final s in selected.skills) StatusChip(s, tone: Tone.info),
                              ],
                            ),
                            const PanelHeading('Student'),
                            Fact('Student ID', selected.studentId),
                            Fact('Course', [?selected.user.course, if (selected.user.yearLevel != null) 'Year ${selected.user.yearLevel}'].join(' · ')),
                            Fact('College', selected.user.college),
                            Fact('Sessions attended', '${selected.sessionsAttended}'),
                            Fact('Applied', HiveFormat.dateTime(selected.submittedAt)),
                            if (selected.reviewNote != null) Fact('Review note', selected.reviewNote),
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
