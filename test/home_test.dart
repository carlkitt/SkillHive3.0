import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/screens/home/home_sections.dart';
import 'package:skillhive/widgets/hive_look.dart';

import 'support/fakes.dart';

/// Home as the Home design draws it: the phone bar with the raised Home and your face on Profile,
/// the missions sheet, the column beside the feed on wide windows, and Learn | Your hive for tutors.
void main() {
  Map<String, dynamic> withMissions() => {
    ...missions(claimable: 1),
    'streak': {
      'days': 3,
      'today': true,
      'week': [true, true, true, false, false, false, false],
    },
    'missions': [
      {
        'id': 'm1',
        'title': 'Log in today',
        'key': 'daily-login',
        'event': 'login',
        'period': 'daily',
        'target': 1,
        'count': 1,
        'rewardPoints': 10,
        'rewardXp': 5,
        'completed': true,
        'claimed': false,
      },
      {
        'id': 'm2',
        'title': 'Book 2 sessions',
        'key': 'weekly-book',
        'event': 'booking_made',
        'period': 'weekly',
        'target': 2,
        'count': 1,
        'rewardPoints': 50,
        'rewardXp': 40,
        'completed': false,
        'claimed': false,
      },
    ],
  };

  Map<String, FakeRoute> tutorRoutes() => {
    ...baseRoutes(tutor: true, balance: 400, cashable: 250),
    'GET /tutor/summary': (_) => {
      'wallet': {'balance': 400, 'cashable': 250, 'cashoutHeld': 0},
      'incomingHoney': 0,
      'nextPayout': null,
      'pendingCashouts': {'count': 0, 'honey': 0},
      'cashout': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06', 'canRequest': true},
    },
    'GET /tutor/slots': (_) => page(const []),
    'GET /tutor/sessions': (_) => {'sessions': <Object>[]},
  };

  testWidgets('phones: the streak and Missions on Home; Missions opens the sheet, and a reward is claimed there', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /missions': (_) => withMissions(),
      'POST /missions/m1/claim': (_) => {'points': 130},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    expect(find.text('3 days'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^3-day streak\. This week: ')), findsOneWidget);
    expect(find.text('1 to claim'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-missions')));
    await settle(tester);
    expect(find.text('Log in today'), findsOneWidget);
    expect(find.text('Book 2 sessions'), findsNothing); // This week's are one tap away
    await tester.tap(find.byKey(const ValueKey('missions-week')));
    await settle(tester);
    expect(find.text('Book 2 sessions'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('missions-today')));
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('claim-m1')));
    await settle(tester);
    expect(server.got('POST', '/missions/m1/claim'), isTrue);
    expect(find.text('Claimed! +10 points, +5 XP.'), findsOneWidget);
  });

  testWidgets('phones: the bar is Bookings, Ranks, Home in the middle, HiveChat and Profile, with your photo', (tester) async {
    const photo = '/api/v1/files/avatars/maria.webp';
    final server = FakeServer({
      ...baseRoutes(),
      'GET /me': (_) => {
        'user': {...me(), 'avatarUrl': photo},
      },
      'GET http://skillhive.test:4000$photo': (_) => onePixelPng,
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    // Left to right, with Home in the middle of the screen. Missions are on Home now.
    final xs = [
      for (final key in ['nav-bookings', 'nav-leaderboard', 'nav-home', 'nav-chat', 'nav-profile'])
        tester.getCenter(find.byKey(ValueKey(key))).dx,
    ];
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1]), reason: 'place $i of the bar');
    }
    expect(xs[2], moreOrLessEquals(tester.view.physicalSize.width / 2, epsilon: 1));
    expect(find.byKey(const ValueKey('nav-missions')), findsNothing);

    // Profile is your photo (not an icon), rimmed in the dark bar's sand until it's the open
    // page, then in propolis on the honey pill.
    final profile = find.byKey(const ValueKey('nav-profile'));
    Iterable<Hex> hexes() => tester.widgetList<Hex>(find.descendant(of: profile, matching: find.byType(Hex)));
    expect(server.got('GET', 'http://skillhive.test:4000$photo'), isTrue);
    expect(hexes().any((hex) => hex.image != null), isTrue);
    expect(find.descendant(of: profile, matching: find.byType(Icon)), findsNothing);
    expect(find.descendant(of: profile, matching: find.text('MS')), findsNothing);
    expect(hexes().first.color, const Color(0xFFC9BBA0));

    await tester.tap(profile);
    await settle(tester);
    expect(find.byTooltip('Settings'), findsOneWidget); // Profile is open
    expect(hexes().first.color, HiveLook.propolis);
  });

  testWidgets('phones: without a photo, Profile in the bar shows your initials', (tester) async {
    final h = Harness(FakeServer(baseRoutes()), signedIn: true);
    await h.pump(tester);

    final profile = find.byKey(const ValueKey('nav-profile'));
    expect(find.descendant(of: profile, matching: find.text('MS')), findsOneWidget);
    expect(find.descendant(of: profile, matching: find.byType(Icon)), findsNothing);
  });

  testWidgets('phones: a guest sees the Profile icon and is asked to log in for it', (tester) async {
    final h = Harness(FakeServer(baseRoutes()));
    await h.pump(tester);
    await tester.tap(find.byKey(const ValueKey('login-guest')));
    await settle(tester);

    final profile = find.byKey(const ValueKey('nav-profile'));
    expect(find.descendant(of: profile, matching: find.byIcon(Icons.person_outline_rounded)), findsOneWidget);
    await tester.tap(profile);
    await settle(tester);
    expect(find.text('Log in to see your profile.'), findsOneWidget);
  });

  testWidgets('wide windows: the streak, missions, Queen bees and Your swarm sit beside the feed', (tester) async {
    final server = FakeServer({...baseRoutes(), 'GET /missions': (_) => withMissions()});
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);

    final aside = find.byKey(const ValueKey('home-aside'));
    Finder inAside(Finder f) => find.descendant(of: aside, matching: f);
    expect(inAside(find.text('3 day streak')), findsOneWidget);
    expect(inAside(find.text('Keep buzzing to reach 7')), findsOneWidget);
    expect(inAside(find.text('Log in today')), findsOneWidget);
    expect(inAside(find.text('1 to claim')), findsOneWidget);
    expect(inAside(find.text('Queen bees')), findsOneWidget);
    expect(inAside(find.text('Jorge Mirano')), findsOneWidget);
    expect(inAside(find.byKey(const ValueKey('queen-follow-t1'))), findsOneWidget);
    expect(inAside(find.text('Your swarm')), findsOneWidget);
    // The honey bar has the streak too.
    expect(find.text('3-day streak'), findsOneWidget);

    // The hives are hexagons; All hives opens every hive.
    await tester.tap(find.bySemanticsLabel('All hives'));
    await settle(tester);
    expect(find.byType(Honeycomb), findsOneWidget);
  });

  testWidgets('tutors switch between Learn and Your hive; Home in the bar opens Your hive', (tester) async {
    final h = Harness(FakeServer(tutorRoutes()), signedIn: true);
    await h.pump(tester);
    expect(find.text('Ready to cash out'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('switch-learn')));
    await settle(tester);
    expect(find.text('Pick a hive'), findsOneWidget);
    expect(find.text('Ready to cash out'), findsNothing);
    // On phones the way back is the welcome card's Your hive, not a switch.
    expect(find.byKey(const ValueKey('switch-hive')), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Your hive'));
    await settle(tester);
    expect(find.text('Ready to cash out'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('switch-learn')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('nav-home')));
    await settle(tester);
    expect(find.text('Ready to cash out'), findsOneWidget);
  });

  testWidgets('wide windows: Learn | Your hive sits beside "Pick a hive"', (tester) async {
    final h = Harness(FakeServer(tutorRoutes()), signedIn: true);
    await h.pump(tester, wide: true);

    await tester.tap(find.byKey(const ValueKey('switch-learn')));
    await settle(tester);
    expect(find.text('Pick a hive'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('switch-hive')));
    await settle(tester);
    expect(find.text('Ready to cash out'), findsOneWidget);
  });
}
