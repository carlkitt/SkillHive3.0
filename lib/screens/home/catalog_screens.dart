import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/follow_button.dart';

const _sorts = {
  'recommended': 'Recommended',
  'soonest': 'Soonest',
  'rating': 'Top rated',
  'price_low': 'Lowest price',
  'price_high': 'Highest price',
  'newest': 'Newest',
};

/// One category's sessions, with sorting.
class CategoryScreen extends ConsumerStatefulWidget {
  const CategoryScreen({super.key, required this.categoryId});

  final String categoryId;

  @override
  ConsumerState<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends ConsumerState<CategoryScreen> {
  String _sort = 'recommended';

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(categorySessionsProvider((widget.categoryId, _sort)));
    return Scaffold(
      appBar: AppBar(title: Text(page.value?.category.name ?? 'Sessions')),
      body: AsyncView(
        value: page,
        onRetry: () => ref.invalidate(categorySessionsProvider),
        builder: (p) => PageBody(
          onRefresh: () async => ref.invalidate(categorySessionsProvider),
          children: [
            if (p.category.description != null)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(p.category.description!, style: Theme.of(context).textTheme.bodyMedium)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final e in _sorts.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(e.value), selected: _sort == e.key, onSelected: (_) => setState(() => _sort = e.key)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (p.sessions.items.isEmpty)
              const EmptyView(icon: Icons.hive_outlined, title: 'No sessions here yet', body: 'Tutors add new sessions every week.')
            else
              for (final s in p.sessions.items) SessionTile(s),
          ],
        ),
      ),
    );
  }
}

/// Search skills, sessions and tutors.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initial = ''});

  final String initial;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final _controller = TextEditingController(text: widget.initial);
  late String _query = widget.initial;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => setState(() => _query = text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final result = _query.length < 2 ? null : ref.watch(searchProvider(_query));
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          key: const ValueKey('search-field'),
          controller: _controller,
          autofocus: true,
          onChanged: _changed,
          onSubmitted: (t) => setState(() => _query = t.trim()),
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Search skills, sessions or tutors', border: InputBorder.none, filled: false),
        ),
      ),
      body: result == null
          ? const EmptyView(icon: Icons.search_rounded, title: 'What do you want to learn?', body: 'Try “Python”, “calculus” or a tutor’s name.')
          : AsyncView(
              value: result,
              onRetry: () => ref.invalidate(searchProvider(_query)),
              builder: (r) {
                if (r.sessions.isEmpty && r.tutors.isEmpty) {
                  return EmptyView(icon: Icons.search_off_rounded, title: 'Nothing found for “$_query”', body: 'Try a shorter or different word.');
                }
                return PageBody(
                  children: [
                    if (r.tutors.isNotEmpty) ...[
                      const SectionTitle('Tutors'),
                      SizedBox(
                        height: 178,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: r.tutors.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, i) => TutorTile(r.tutors[i]),
                        ),
                      ),
                    ],
                    if (r.sessions.isNotEmpty) ...[const SectionTitle('Sessions'), for (final s in r.sessions) SessionTile(s)],
                  ],
                );
              },
            ),
    );
  }
}

/// A tutor's public profile and sessions.
class TutorScreen extends ConsumerWidget {
  const TutorScreen({super.key, required this.tutorId});

  final String tutorId;

  Future<void> _message(BuildContext context, WidgetRef ref) async {
    if (!requireAccount(context, ref, 'Log in to message tutors.')) return;
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': tutorId});
      if (context.mounted) context.push('/chat/${res.obj('conversation').str('id')}');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(tutorProfileProvider(tutorId));
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tutor')),
      body: AsyncView(
        value: profile,
        onRetry: () => ref.invalidate(tutorProfileProvider(tutorId)),
        builder: (p) {
          final t = p.tutor;
          final stats = t.tutor;
          final theme = Theme.of(context);
          return PageBody(
            children: [
              Row(
                children: [
                  PersonAvatar.of(t, size: 80),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.fullName, style: theme.textTheme.headlineSmall),
                        if (t.schoolLine.isNotEmpty) Text(t.schoolLine, style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            StatusChip(t.beeType == 'forager' ? 'Forager Bee' : 'Apprentice Bee', color: HiveColors.honey),
                            StatusChip('Level ${t.level}', color: HiveColors.lavender),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (stats?.headline != null) ...[const SizedBox(height: 16), Text(stats!.headline!, style: theme.textTheme.titleMedium)],
              if (t.user.bio != null) ...[const SizedBox(height: 8), Text(t.user.bio!)],
              const SizedBox(height: 16),
              Row(
                children: [
                  _Stat(label: 'Rating', value: stats?.ratingAvg == null ? 'New' : stats!.ratingAvg!.toStringAsFixed(1)),
                  _Stat(label: 'Reviews', value: HiveFormat.count(stats?.ratingCount ?? 0)),
                  _Stat(label: 'Sessions done', value: HiveFormat.count(stats?.sessionsDone ?? 0)),
                  _Stat(label: 'Followers', value: HiveFormat.count(stats?.followerCount ?? 0)),
                ],
              ),
              if (stats != null && stats.skills.isNotEmpty) ...[
                const SizedBox(height: 16),
                Wrap(spacing: 6, runSpacing: 6, children: [for (final s in stats.skills) Chip(label: Text(s))]),
              ],
              if (me?.id != t.id) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FollowButton(tutorId: t.id, tutorName: t.fullName, following: p.following),
                    OutlinedButton.icon(
                      onPressed: () => _message(context, ref),
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      label: const Text('Start the Buzz'),
                    ),
                  ],
                ),
              ],
              const SectionTitle('Sessions'),
              if (p.sessions.isEmpty)
                const EmptyView(icon: Icons.hive_outlined, title: 'No open sessions')
              else
                for (final s in p.sessions) SessionTile(s),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: Theme.of(context).textTheme.titleLarge),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
