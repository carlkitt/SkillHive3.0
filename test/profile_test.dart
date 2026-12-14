import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// Profile as the Profile design draws it: the dark card, the level card with the honey bar, the
/// places (rows and two tiles on phones, a grid of tiles on wide windows), the referral ticket,
/// and the missions panel (last on phones, beside the page on wide windows).
void main() {
  Map<String, dynamic> mission(String id, String title, String event, String period, {int target = 1, int count = 0, int points = 10, int xp = 5, bool claimed = false}) => {
    'id': id,
    'title': title,
    'key': '$period-$event',
    'event': event,
    'period': period,
    'target': target,
    'count': count,
    'rewardPoints': points,
    'rewardXp': xp,
    'completed': count >= target,
    'claimed': claimed,
  };

  Map<String, dynamic> profileMissions({bool claimed = false}) => {
    ...missions(claimable: claimed ? 0 : 1),
    'progress': {'level': 2, 'xp': claimed ? 345 : 340, 'levelXp': 200, 'nextLevelXp': 600, 'maxLevel': 10, 'points': claimed ? 130 : 120},
    'missions': [
      mission('m1', 'Log in today', 'login', 'daily', count: 1, claimed: claimed),
      mission('m2', 'Refer a friend', 'friend_referred', 'weekly', points: 30, xp: 20),
      mission('m3', 'Book 2 sessions', 'booking_made', 'weekly', target: 2, count: 1, points: 50, xp: 40),
    ],
  };

  Map<String, FakeRoute> tutorRoutes() => {
    ...baseRoutes(tutor: true, balance: 400, cashable: 250),
    'GET /missions': (_) => profileMissions(),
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

  Finder profileList() => find.descendant(of: find.byKey(const ValueKey('profile-scroll')), matching: find.byType(Scrollable)).first;

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 300, scrollable: profileList());
    await tester.pump();
  }

  testWidgets('phones: the dark card, the level, the places, the referral ticket and the missions', (tester) async {
    var claimed = false;
    final server = FakeServer({
      // Not 300: that's a mark under the honey bar.
      ...baseRoutes(balance: 250),
      'GET /missions': (_) => profileMissions(claimed: claimed),
      'POST /missions/m1/claim': (_) {
        claimed = true;
        return {'points': 130};
      },
    });
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    await tester.tap(find.byTooltip('Profile'));
    await settle(tester);

    // The honey bar: Back, the title, your Honey and Settings.
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);

    // The dark card and the level card.
    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('@maria.santos · BSIT · 2nd year'), findsOneWidget);
    expect(find.text('Apprentice Bee'), findsOneWidget);
    expect(find.text('Tutor'), findsNothing);
    expect(find.text('Level 2 · Apprentice Bee'), findsOneWidget);
    expect(find.text('340 / 600'), findsOneWidget);
    expect(find.text('260 XP until Level 3'), findsOneWidget);
    for (final mark in ['Lv 2', '300', '400', '500', 'Lv 3']) {
      expect(find.text(mark), findsOneWidget, reason: mark);
    }
    expect(find.text('Attended'), findsOneWidget);
    expect(find.text('Taught'), findsNothing); // learners only teach once they're tutors

    // The wallet and Become a tutor side by side, the other places as rows.
    await scrollTo(tester, find.text('Become a tutor'));
    expect(find.text('Honey wallet'), findsOneWidget);
    expect(find.text('Teach what you know and earn Honey'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey('profile-inventory')));
    for (final place in ['My bookings', 'Following', 'Shop', 'Inventory']) {
      expect(find.text(place), findsOneWidget, reason: place);
    }

    // The ticket: this week's Refer a friend says what a referral brings; Copy turns into a tick.
    await scrollTo(tester, find.text('MARIA123'));
    expect(find.text('Refer a friend this week: +30 pts'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('profile-copy-code')));
    await tester.pump();
    expect(copied, ['MARIA123']);
    expect(find.byKey(const ValueKey('profile-code-copied')), findsOneWidget);
    await settle(tester, 45);
    expect(find.byKey(const ValueKey('profile-copy-code')), findsOneWidget);

    // The missions: the counts on Today | This week, and Claim.
    await scrollTo(tester, find.byKey(const ValueKey('claim-m1')));
    expect(find.text('1 to claim'), findsOneWidget);
    expect(find.text('Today · 1'), findsOneWidget);
    expect(find.text('This week · 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('claim-m1')));
    await settle(tester);
    expect(server.got('POST', '/missions/m1/claim'), isTrue);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('1 to claim'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phones: Back goes Home, and Settings opens', (tester) async {
    final h = Harness(FakeServer(baseRoutes()), signedIn: true);
    await h.pump(tester);
    await tester.tap(find.byTooltip('Profile'));
    await settle(tester);

    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    expect(find.text('Level 2 · Apprentice Bee'), findsNothing);

    await tester.pageBack();
    await settle(tester);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('Welcome back to the hive, Maria'), findsOneWidget);
  });

  testWidgets('wide windows: every place as a tile, Settings on the card, the missions beside the page', (tester) async {
    final server = FakeServer(tutorRoutes());
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);

    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await settle(tester);

    expect(find.text('Jorge Mirano'), findsOneWidget);
    expect(find.text('Forager Bee'), findsOneWidget);
    expect(find.text('Tutor'), findsOneWidget);
    expect(find.text('Level 2 · Forager Bee'), findsOneWidget);
    expect(find.text('340 / 600 XP'), findsOneWidget);
    expect(find.text('Sessions attended'), findsOneWidget);
    expect(find.text('Sessions taught'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget); // on the card; the honey bar has none

    for (final line in [
      'Upcoming and past sessions',
      'Tutors you follow, and their notifications',
      'Borders, badges and vouchers for points',
      'Items you own and have equipped',
      'Sessions, slots, earnings and cash-outs',
    ]) {
      expect(find.text(line), findsOneWidget, reason: line);
    }

    final aside = find.byKey(const ValueKey('profile-aside'));
    expect(find.descendant(of: aside, matching: find.text('Missions')), findsOneWidget);
    expect(find.descendant(of: aside, matching: find.text('Today · 1')), findsOneWidget);
    expect(
      find.descendant(of: aside, matching: find.text('Finish them for points and XP. Points buy borders, badges and vouchers in the shop.')),
      findsOneWidget,
    );

    await scrollTo(tester, find.text('Copy code'));
    expect(find.text('A friend who signs up with it this week brings you +30 points'), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('profile-hive')));
    await tester.tap(find.byKey(const ValueKey('profile-hive')));
    await settle(tester);
    expect(find.byKey(const ValueKey('hive-new-session')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide windows too narrow for a side column: the missions come after the page', (tester) async {
    final server = FakeServer({...baseRoutes(), 'GET /missions': (_) => profileMissions()});
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);
    tester.view.physicalSize = const Size(900, 800);
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await settle(tester);

    expect(find.byKey(const ValueKey('profile-aside')), findsNothing);
    await scrollTo(tester, find.text('Become a tutor'));
    await scrollTo(tester, find.byKey(const ValueKey('claim-m1')));
    expect(find.text('This week · 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
