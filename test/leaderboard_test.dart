import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/app/app.dart';
import 'package:skillhive/app/router.dart';
import 'package:skillhive/models/models.dart';

import 'support/fakes.dart';

/// The leaderboard as the Leaderboard design draws it: the podium and the ranked rows of this
/// month's Hive, Students or Tutors by college, the season countdown, you pinned at the bottom,
/// and the Hall of Fame of past seasons' champions.
void main() {
  void goTo(WidgetTester tester, String path) =>
      ProviderScope.containerOf(tester.element(find.byType(SkillHiveApp)), listen: false).read(routerProvider).go(path);

  // This month on the Manila clock, as the server sends it.
  final now = DateTime.now().toUtc().add(const Duration(hours: 8));
  final from = DateTime.utc(now.year, now.month, 1).subtract(const Duration(hours: 8));
  final to = DateTime.utc(now.year, now.month + 1, 1).subtract(const Duration(hours: 8));
  final monthName = Season.monthNames[now.month - 1];

  Map<String, dynamic> entry(int rank, String id, String name, num value, {List<String> roles = const ['learner']}) => {
    'rank': rank,
    'user': person(id: id, name: name, username: name.toLowerCase().replaceAll(' ', '.'), roles: roles),
    'value': value,
  };

  Map<String, dynamic> board(SentRequest r, {List<Object> entries = const [], Map<String, Object?> me = const {'rank': null, 'value': 0, 'inBoard': true}}) => {
    'board': 'hive',
    'role': r.query['role'] ?? 'learner',
    'sort': r.query['sort'] ?? 'points',
    'college': r.query['college'],
    'period': {'from': from.toIso8601String(), 'to': to.toIso8601String()},
    'entries': entries,
    'me': me,
    'colleges': ['College of Arts and Sciences', 'College of Business and Accountancy'],
  };

  final students = [
    entry(1, 's1', 'Ana Lopez', 600),
    entry(2, 's2', 'Jessa Cruz', 450),
    entry(3, 's3', 'Miguel Bautista', 300),
    entry(4, 'u1', 'Maria Santos', 200),
    entry(5, 's5', 'Daniel Gomez', 150),
  ];
  final tutors = [
    entry(1, 't1', 'Jorge Mirano', 4.9, roles: const ['learner', 'tutor']),
    entry(2, 't2', 'Rico Tan', 4.7, roles: const ['learner', 'tutor']),
  ];

  testWidgets('phones: the podium, your row and your bar; Tutors by rating; a college; the Hall of Fame', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /leaderboard': (r) => r.query['role'] == 'tutor'
          ? board(r, entries: tutors, me: const {'rank': null, 'value': 0, 'inBoard': false})
          : r.query['college'] == null
          ? board(r, entries: students, me: const {'rank': 4, 'value': 200, 'inBoard': true})
          : board(r),
      'GET /leaderboard/seasons': (_) => {
        'seasons': [
          {
            'month': '2026-11',
            'from': '2026-10-31T16:00:00.000Z',
            'to': '2026-11-30T16:00:00.000Z',
            'student': {'user': person(id: 's1', name: 'Ana Lopez'), 'value': 820},
            'tutor': {'user': person(id: 't1', name: 'Jorge Mirano', roles: const ['learner', 'tutor']), 'value': 14},
          },
          {'month': '2026-10', 'from': '2026-09-30T16:00:00.000Z', 'to': '2026-10-31T16:00:00.000Z', 'student': null, 'tutor': {'user': person(id: 't2', name: 'Rico Tan'), 'value': 1}},
        ],
      },
    });
    await Harness(server, signedIn: true).pump(tester);
    goTo(tester, '/leaderboard');
    await settle(tester, 50);

    // This month's Students, by points.
    expect(server.last('GET', '/leaderboard').query, containsPair('role', 'learner'));
    expect(server.last('GET', '/leaderboard').query, containsPair('sort', 'points'));
    expect(find.text('Leaderboard'), findsOneWidget);
    expect(find.textContaining(RegExp(r'(days?|hours?|an hour) left$')), findsOneWidget);
    // The top three by first name on the podium, then the rows; you are marked.
    for (final name in ['Ana', 'Jessa', 'Miguel']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('600 pts'), findsOneWidget);
    expect(find.text('Maria Santos (you)'), findsOneWidget);
    expect(find.text('Daniel Gomez'), findsOneWidget);
    // Your bar: rank, score, and what it takes to pass Miguel.
    final you = find.byKey(const ValueKey('leaderboard-you'));
    expect(find.descendant(of: you, matching: find.text('#4')), findsOneWidget);
    expect(find.descendant(of: you, matching: find.text('Earn 101 pts to pass Miguel')), findsOneWidget);

    // Tutors open on Most sessions; Top rated asks the server again.
    await tester.tap(find.byKey(const ValueKey('leaderboard-role-tutor')));
    await settle(tester, 40);
    expect(server.last('GET', '/leaderboard').query, containsPair('sort', 'sessions'));
    await tester.tap(find.byKey(const ValueKey('leaderboard-sort-rating')));
    await settle(tester, 40);
    expect(server.last('GET', '/leaderboard').query, allOf(containsPair('role', 'tutor'), containsPair('sort', 'rating')));
    expect(find.text('Jorge'), findsOneWidget);
    expect(find.text('4.9'), findsOneWidget);
    // Two tutors: the third place is open. A Student isn't on the Tutors board: no bar.
    expect(find.text('Open spot'), findsOneWidget);
    expect(you, findsNothing);

    // Back to Students, of one college: nobody yet.
    await tester.tap(find.byKey(const ValueKey('leaderboard-role-learner')));
    await settle(tester, 20);
    const cba = ValueKey('leaderboard-college-College of Business and Accountancy');
    await tester.ensureVisible(find.byKey(cba));
    await settle(tester, 10);
    await tester.tap(find.byKey(cba));
    await settle(tester, 40);
    expect(server.last('GET', '/leaderboard').query, containsPair('college', 'College of Business and Accountancy'));
    expect(find.text('No bees from this college on the board yet.'), findsOneWidget);
    expect(find.text('Be the first on this board'), findsOneWidget);

    // The Hall of Fame: each season's top Student and top Tutor.
    await tester.tap(find.byKey(const ValueKey('leaderboard-hall')));
    await settle(tester, 40);
    expect(server.got('GET', '/leaderboard/seasons'), isTrue);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Ana Lopez'), findsOneWidget);
    expect(find.text('820 pts'), findsOneWidget);
    expect(find.text('14 sessions'), findsOneWidget);
    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('No champion'), findsOneWidget);
    expect(find.text('1 session'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('windows: the season countdown, an empty board and an empty Hall of Fame', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /leaderboard': (r) => board(r),
      'GET /leaderboard/seasons': (_) => {'seasons': <Object>[]},
    });
    await Harness(server, signedIn: true).pump(tester, wide: true);
    goTo(tester, '/leaderboard');
    await settle(tester, 50);

    expect(find.textContaining('$monthName season ends in'), findsOneWidget);
    expect(find.text('No bees on this board yet.'), findsOneWidget);
    expect(find.text('Do a mission'), findsOneWidget);
    expect(find.textContaining('not ranked yet'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('leaderboard-hall')));
    await settle(tester, 40);
    expect(find.text('Champions of past seasons, preserved in honey.'), findsOneWidget);
    expect(find.text('No champions yet.'), findsOneWidget);
    expect(find.text('The first are crowned when the $monthName season ends.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a server from before the Hall of Fame says it opens with an update', (tester) async {
    final server = FakeServer({...baseRoutes(), 'GET /leaderboard': (r) => board(r)});
    await Harness(server, signedIn: true).pump(tester, wide: true);
    goTo(tester, '/leaderboard');
    await settle(tester, 30);
    await tester.tap(find.byKey(const ValueKey('leaderboard-hall')));
    await settle(tester, 30);
    expect(find.text('The Hall of Fame isn’t open yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
