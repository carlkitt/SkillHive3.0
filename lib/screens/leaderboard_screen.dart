import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/providers.dart';
import '../models/models.dart';
import '../widgets/common.dart';

/// The Hive (this month) and the Hall of Fame (all time), for students or tutors, by college,
/// with your own rank pinned at the bottom.
class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  String _board = 'hive';
  String _role = 'learner';
  String _sort = 'points';
  String? _college;

  String _valueLabel(num v) => switch (_sort) {
    'sessions' => '${HiveFormat.count(v)} sessions',
    'rating' => '${v.toStringAsFixed(2)} ★',
    _ => '${HiveFormat.count(v)} pts',
  };

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(leaderboardProvider((_board, _role, _sort, _college)));
    final me = ref.watch(meProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Leaderboard')),
      bottomNavigationBar: board.value == null || me == null || board.value!.meInBoard
          ? null
          : SafeArea(
              child: Container(
                color: HiveColors.honeySoft,
                child: ListTile(
                  leading: Text(board.value!.meRank == null ? '—' : '#${board.value!.meRank}', style: theme.textTheme.titleMedium?.copyWith(color: HiveColors.propolis)),
                  title: const Text('You', style: TextStyle(color: HiveColors.propolis, fontWeight: FontWeight.w700)),
                  trailing: Text(_valueLabel(board.value!.meValue), style: const TextStyle(color: HiveColors.propolis)),
                ),
              ),
            ),
      body: PageBody(
        onRefresh: () async => ref.invalidate(leaderboardProvider),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'hive', label: Text('The Hive'), icon: Icon(Icons.calendar_month_rounded)),
              ButtonSegment(value: 'hall', label: Text('Hall of Fame'), icon: Icon(Icons.workspace_premium_rounded)),
            ],
            selected: {_board},
            onSelectionChanged: (s) => setState(() => _board = s.first),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('Students'),
                selected: _role == 'learner',
                onSelected: (_) => setState(() {
                  _role = 'learner';
                  _sort = 'points';
                }),
              ),
              ChoiceChip(
                label: const Text('Tutors'),
                selected: _role == 'tutor',
                onSelected: (_) => setState(() {
                  _role = 'tutor';
                  _sort = 'sessions';
                }),
              ),
              if (_role == 'tutor') ...[
                const SizedBox(width: 8),
                for (final s in const {'sessions': 'Most sessions', 'rating': 'Top rated', 'points': 'Points'}.entries)
                  ChoiceChip(label: Text(s.value), selected: _sort == s.key, onSelected: (_) => setState(() => _sort = s.key)),
              ],
            ],
          ),
          if ((board.value?.colleges ?? const []).isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(label: const Text('All colleges'), selected: _college == null, onSelected: (_) => setState(() => _college = null)),
                  ),
                  for (final c in board.value!.colleges)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(label: Text(c), selected: _college == c, onSelected: (_) => setState(() => _college = c)),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          AsyncView(
            value: board,
            onRetry: () => ref.invalidate(leaderboardProvider),
            builder: (b) => b.entries.isEmpty
                ? const EmptyView(icon: Icons.emoji_events_outlined, title: 'No one here yet', body: 'Book, teach and finish missions to climb.')
                : Card(
                    margin: EdgeInsets.zero,
                    child: Column(children: [for (final e in b.entries) _Row(entry: e, me: e.person.id == me?.id, value: _valueLabel(e.value))]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.me, required this.value});

  final LeaderboardEntry entry;
  final bool me;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final medal = switch (entry.rank) {
      1 => const Color(0xFFE8B10B),
      2 => const Color(0xFFA7A9AC),
      3 => const Color(0xFFC77B30),
      _ => null,
    };
    return Container(
      color: me ? HiveColors.honeySoft : null,
      child: ListTile(
        leading: SizedBox(
          width: 84,
          child: Row(
            children: [
              SizedBox(
                width: 32,
                child: medal == null
                    ? Text('${entry.rank}', textAlign: TextAlign.center, style: theme.textTheme.titleSmall?.copyWith(color: me ? HiveColors.propolis : null))
                    : Icon(Icons.emoji_events_rounded, color: medal, semanticLabel: 'Rank ${entry.rank}'),
              ),
              const SizedBox(width: 8),
              PersonAvatar.of(entry.person, size: 40),
            ],
          ),
        ),
        title: Text(me ? '${entry.person.fullName} (you)' : entry.person.fullName, style: TextStyle(color: me ? HiveColors.propolis : null)),
        subtitle: Text(
          [if (entry.person.user.college != null) entry.person.user.college!, 'Level ${entry.person.level}'].join(' · '),
          style: TextStyle(color: me ? HiveColors.propolis : null),
        ),
        trailing: Text(value, style: theme.textTheme.titleSmall?.copyWith(color: me ? HiveColors.propolis : null)),
      ),
    );
  }
}
