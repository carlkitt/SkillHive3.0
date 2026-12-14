import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

/// Reviews show on the Home feed, so admins can hide one with a reason and show it again
/// (FEED_PLAN F7). A hidden review stops counting in the session's and the tutor's ratings.
class ReviewsPage extends ConsumerStatefulWidget {
  const ReviewsPage({super.key});

  @override
  ConsumerState<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends ConsumerState<ReviewsPage> {
  /// 'false' shown, 'true' hidden, null all.
  String? _hidden = 'false';
  int _page = 1;
  String? _selected;

  ReviewQuery get _query => (hidden: _hidden, page: _page);

  void _changed() {
    setState(() => _selected = null);
    ref.invalidate(adminReviewsProvider);
  }

  Future<void> _hide(AdminReview r) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Hide ${r.learnerName}’s review?',
      intro: 'It leaves the app and stops counting in the ratings of ${r.sessionTitle} and ${r.tutorName}. You can show it again later.',
      fields: const [
        TextSpec('reason', 'Reason', required: true, lines: 2, maxLength: 300, hint: 'e.g. Insults the tutor', help: 'Kept in the audit log.'),
      ],
      submit: 'Hide review',
      danger: true,
      onSubmit: (v) => api.post('/admin/reviews/${r.id}/hide', body: v),
    );
    if (values == null) return;
    _changed();
    if (mounted) showInfo(context, 'Review hidden.');
  }

  Future<void> _show(AdminReview r) async {
    final ok = await confirm(
      context,
      title: 'Show this review again?',
      body: '${r.learnerName}’s review comes back on ${r.sessionTitle} and counts in the ratings again.',
      action: 'Show again',
    );
    if (!ok || !mounted) return;
    final api = ref.read(apiProvider);
    if (await runAction(context, () => api.post('/admin/reviews/${r.id}/unhide'), done: 'Review shown again.')) _changed();
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(adminReviewsProvider(_query));
    return PageFrame(
      title: 'Reviews',
      subtitle: 'What learners wrote, newest first. Hide one that breaks the rules; it stops counting in the ratings.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<String?>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'false', label: Text('Shown')),
                ButtonSegment(value: 'true', label: Text('Hidden')),
                ButtonSegment(value: null, label: Text('All')),
              ],
              selected: {_hidden},
              onSelectionChanged: (s) => setState(() {
                _hidden = s.first;
                _page = 1;
                _selected = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: AsyncView(
              value: list,
              onRetry: () => ref.invalidate(adminReviewsProvider(_query)),
              data: (page) {
                final selected = page.items.where((r) => r.id == _selected).firstOrNull;
                return SplitView(
                  list: HiveTable<AdminReview>(
                    columns: const [
                      TableCol('Rating', flex: 2),
                      TableCol('Review', flex: 5),
                      TableCol('Learner', flex: 2),
                      TableCol('Session', flex: 3),
                      TableCol('Written', flex: 2),
                    ],
                    rows: page.items,
                    isSelected: (r) => r.id == _selected,
                    onTap: (r) => setState(() => _selected = r.id),
                    empty: EmptyState(
                      icon: Icons.rate_review_outlined,
                      title: _hidden == 'true' ? 'No hidden reviews' : 'No reviews yet',
                    ),
                    cells: (r) => [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [Stars(r.rating), if (r.hidden) const StatusChip('Hidden', tone: Tone.bad)],
                      ),
                      Text(r.comment.isEmpty ? '(no comment)' : r.comment, key: ValueKey('review-${r.id}'), overflow: TextOverflow.ellipsis, maxLines: 2),
                      Text(r.learnerName, overflow: TextOverflow.ellipsis),
                      TwoLine(r.sessionTitle, r.tutorName),
                      Text(HiveFormat.ago(r.createdAt)),
                    ],
                    footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
                  ),
                  detail: selected == null
                      ? null
                      : DetailPanel(
                          title: selected.learnerName,
                          subtitle: '${selected.rating} of 5 · ${HiveFormat.dateTime(selected.createdAt)}',
                          onClose: () => setState(() => _selected = null),
                          actions: [
                            if (selected.hidden)
                              FilledButton.icon(
                                key: const ValueKey('review-show'),
                                onPressed: () => _show(selected),
                                icon: const Icon(Icons.visibility_outlined),
                                label: const Text('Show again'),
                              )
                            else
                              OutlinedButton.icon(
                                key: const ValueKey('review-hide'),
                                onPressed: () => _hide(selected),
                                icon: const Icon(Icons.visibility_off_outlined),
                                label: const Text('Hide'),
                              ),
                          ],
                          children: [
                            Stars(selected.rating, size: 20),
                            const SizedBox(height: 8),
                            SelectableText(selected.comment.isEmpty ? '(no comment)' : selected.comment),
                            const PanelHeading('Session'),
                            Fact('Session', selected.sessionTitle),
                            Fact('Tutor', selected.tutorName),
                            Fact('Learner', selected.learner == null ? null : '${selected.learner!.fullName} (@${selected.learner!.username})'),
                            Fact('Marked helpful', HiveFormat.count(selected.helpfulCount)),
                            if (selected.hidden) ...[
                              const PanelHeading('Hidden'),
                              Fact('Since', HiveFormat.dateTime(selected.hiddenAt)),
                              Fact('Reason', selected.hiddenReason),
                            ],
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

/// A 1–5 rating as stars, read out as "4 of 5 stars".
class Stars extends StatelessWidget {
  const Stars(this.rating, {super.key, this.size = 16});

  final int rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final empty = Theme.of(context).colorScheme.outlineVariant;
    return Semantics(
      label: '$rating of 5 stars',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 5; i++) Icon(Icons.star_rounded, size: size, color: i <= rating ? HiveColors.honey : empty),
          ],
        ),
      ),
    );
  }
}
