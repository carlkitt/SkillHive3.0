import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/files.dart';
import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

void _refreshRoster(WidgetRef ref) {
  ref.invalidate(rosterProvider);
  // Pending sign-ups are re-matched whenever the roster changes.
  ref.invalidate(registrationsProvider);
  ref.invalidate(registrationDetailProvider);
  ref.invalidate(dashboardProvider);
}

/// The registrar's list of enrolled students that sign-ups are matched against.
class RosterPage extends ConsumerStatefulWidget {
  const RosterPage({super.key});

  @override
  ConsumerState<RosterPage> createState() => _RosterPageState();
}

class _RosterPageState extends ConsumerState<RosterPage> {
  String _q = '';
  String _active = 'all';
  int _page = 1;

  RosterQuery get _query => (q: _q, active: _active, page: _page);

  List<FieldSpec> _fields([RosterEntry? e]) => [
    TextSpec('studentId', 'Student ID', initial: e?.studentId, required: true, maxLength: 20),
    TextSpec('fullName', 'Full name', initial: e?.fullName, required: true, maxLength: 100),
    TextSpec('course', 'Course', initial: e?.course, maxLength: 40, hint: 'e.g. BSIT'),
    IntSpec('yearLevel', 'Year level', initial: e?.yearLevel, min: 1, max: 6),
    TextSpec('college', 'College', initial: e?.college, maxLength: 80, hint: 'e.g. CCS'),
    TextSpec('section', 'Section', initial: e?.section, maxLength: 40),
    SwitchSpec('active', 'Enrolled this term', initial: e?.active ?? true, help: 'Inactive entries no longer count as a match.'),
  ];

  Future<void> _add() async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Add a student',
      fields: _fields(),
      submit: 'Add',
      onSubmit: (v) => api.post('/admin/roster', body: v),
    );
    if (values != null) {
      _refreshRoster(ref);
      if (mounted) showInfo(context, '${values['fullName']} was added to the roster.');
    }
  }

  Future<void> _edit(RosterEntry e) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Edit ${e.fullName}',
      fields: _fields(e),
      onSubmit: (v) => api.patch('/admin/roster/${e.id}', body: {
        ...v,
        // A cleared text box clears the field.
        for (final k in const ['course', 'college', 'section']) k: v[k] ?? '',
      }),
    );
    if (values != null) {
      _refreshRoster(ref);
      if (mounted) showInfo(context, 'Saved.');
    }
  }

  Future<void> _downloadTemplate() async {
    try {
      final file = await ref.read(apiProvider).download('/admin/roster/template');
      final where = await ref.read(filesProvider).save(filename: file.filename, bytes: file.bytes, mimeType: 'text/csv', dialogTitle: 'Save the roster template');
      if (where != null && mounted) showInfo(context, 'Template saved.');
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  Future<void> _import() async {
    final PickedFile? file;
    try {
      file = await ref.read(filesProvider).pick(extensions: const ['csv'], dialogTitle: 'Choose the roster CSV');
    } catch (e) {
      if (mounted) showProblem(context, e);
      return;
    }
    if (file == null || !mounted) return;
    final imported = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _ImportDialog(file: file!));
    if (imported == true) _refreshRoster(ref);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(rosterProvider(_query));
    return PageFrame(
      title: 'Enrolled students',
      subtitle: 'The registrar\'s roster. Sign-ups are matched against it.',
      actions: [
        TextButton.icon(onPressed: _downloadTemplate, icon: const Icon(Icons.download), label: const Text('CSV template')),
        OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.upload_file), label: const Text('Import CSV')),
        FilledButton.icon(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Add student')),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SearchBox(hint: 'Name or student ID', onChanged: (q) => setState(() {
                _q = q;
                _page = 1;
              })),
              FilterDropdown<String>(
                label: 'Show',
                value: _active,
                options: const [('all', 'Everyone'), ('true', 'Enrolled'), ('false', 'Inactive')],
                onChanged: (v) => setState(() {
                  _active = v;
                  _page = 1;
                }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: AsyncView(
              value: list,
              onRetry: () => ref.invalidate(rosterProvider(_query)),
              data: (page) => HiveTable<RosterEntry>(
                columns: const [
                  TableCol('Student ID', flex: 2),
                  TableCol('Name', flex: 3),
                  TableCol('Course', flex: 2),
                  TableCol('College', flex: 2),
                  TableCol('Section', flex: 1),
                  TableCol('Status', flex: 2),
                ],
                rows: page.items,
                onTap: _edit,
                empty: const EmptyState(icon: Icons.school_outlined, title: 'No students found', body: 'Import the registrar\'s CSV or add students one by one.'),
                cells: (e) => [
                  Text(e.studentId),
                  Text(e.fullName, overflow: TextOverflow.ellipsis),
                  Text(e.courseYear.isEmpty ? '—' : e.courseYear, overflow: TextOverflow.ellipsis),
                  Text(e.college ?? '—', overflow: TextOverflow.ellipsis),
                  Text(e.section ?? '—'),
                  StatusChip(e.active ? 'Enrolled' : 'Inactive', tone: e.active ? Tone.good : Tone.neutral),
                ],
                footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Checks the file first (nothing changes), then imports it.
class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog({required this.file});

  final PickedFile file;

  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  bool _fullTerm = false;
  bool _busy = false;
  RosterImportReport? _report;
  String? _problem;

  Future<void> _send({required bool dryRun}) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final json = await ref.read(apiProvider).upload(
        '/admin/roster/import',
        fileField: 'file',
        fileBytes: widget.file.bytes,
        filename: widget.file.name,
        query: {'dryRun': '$dryRun', 'deactivateMissing': '$_fullTerm'},
      );
      final report = RosterImportReport.fromJson(json.obj('report'));
      if (!mounted) return;
      if (dryRun) {
        setState(() {
          _report = report;
          _busy = false;
        });
      } else {
        Navigator.pop(context, true);
        showInfo(context, 'Imported: ${report.created} added, ${report.updated} updated${report.deactivated > 0 ? ', ${report.deactivated} marked inactive' : ''}.');
      }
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
    final r = _report;
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text('Import ${widget.file.name}'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _fullTerm,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _fullTerm = v;
                      _report = null; // the preview depends on it
                    }),
              title: const Text('This is the full roster for a new term'),
              subtitle: const Text('Students missing from the file are marked inactive.'),
            ),
            const SizedBox(height: 8),
            if (r == null)
              const Text('First check the file: nothing changes until you import it.')
            else ...[
              Text('If you import this file:', style: text.titleSmall),
              const SizedBox(height: 6),
              Fact('Lines read', HiveFormat.count(r.rows)),
              Fact('New students', HiveFormat.count(r.created)),
              Fact('Updated', HiveFormat.count(r.updated)),
              Fact('Unchanged', HiveFormat.count(r.unchanged)),
              if (_fullTerm) Fact('Marked inactive', HiveFormat.count(r.deactivated)),
              Fact('Sign-ups re-matched', HiveFormat.count(r.rematched)),
              if (r.errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('${r.errors.length} ${r.errors.length == 1 ? 'line is' : 'lines are'} skipped:', style: text.titleSmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: ListView(shrinkWrap: true, children: [for (final e in r.errors) Text('Line ${e.line}: ${e.message}', style: text.bodySmall)]),
                ),
              ],
            ],
            if (_problem != null) ...[
              const SizedBox(height: 12),
              Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        if (r == null)
          FilledButton(onPressed: _busy ? null : () => _send(dryRun: true), child: _busy ? const _Spinner() : const Text('Check file'))
        else
          FilledButton(
            onPressed: _busy || (r.created + r.updated + r.deactivated == 0) ? null : () => _send(dryRun: false),
            child: _busy ? const _Spinner() : const Text('Import'),
          ),
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}
