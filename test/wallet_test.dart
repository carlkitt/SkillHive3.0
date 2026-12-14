import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/app/app.dart';
import 'package:skillhive/app/router.dart';
import 'package:skillhive/data/providers.dart';
import 'package:skillhive/screens/home/home_frame.dart';

import 'support/fakes.dart';

/// The Honey wallet as the Honey wallet design draws it: the dark card with the jar (and, for
/// tutors, what is ready to cash out), the GCash top-up that waits for GCash in place, and the
/// recent activity with All · In · Out.
void main() {
  Map<String, dynamic> tx(String id, String type, int amount, int balanceAfter, {String? note, String at = '2026-12-08T07:00:00Z'}) => {
    'id': id,
    'type': type,
    'amount': amount,
    'balanceAfter': balanceAfter,
    'note': ?note,
    'createdAt': at,
  };

  final learnerActivity = [
    tx('x1', 'topup', 190, 340, note: 'GCash top-up ₱200 (TU-20261208-FHBC39)'),
    tx('x2', 'booking_payment', -40, 150, note: 'Java OOP for CS 2', at: '2026-12-07T05:46:00Z'),
    tx('x3', 'opening_balance', 190, 190, at: '2026-12-01T01:00:00Z'),
  ];

  void goTo(WidgetTester tester, String path) =>
      ProviderScope.containerOf(tester.element(find.byType(SkillHiveApp)), listen: false).read(routerProvider).go(path);

  Finder walletList() => find.descendant(of: find.byKey(const ValueKey('wallet-scroll')), matching: find.byType(Scrollable)).first;

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 300, scrollable: walletList());
    await tester.pump();
  }

  bool payEnabled(WidgetTester tester) => tester
      .widget<ButtonStyleButton>(
        find.descendant(of: find.byKey(const ValueKey('topup-pay')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)),
      )
      .enabled;

  String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  testWidgets('phones: the jar card, the packs and another amount, the activity with In and Out', (tester) async {
    final server = FakeServer({
      ...baseRoutes(balance: 340),
      'GET /wallet': (_) => wallet(balance: 340),
      'GET /wallet/transactions': (_) => page(learnerActivity),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('home-balance')));
    await settle(tester);

    // The honey bar: Back and the title; the dark card with the balance.
    expect(find.text('Honey wallet'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Your Honey'), findsOneWidget);
    expect(text(tester, 'wallet-balance'), '340');
    // A learner earns nothing to cash out.
    expect(find.text('Ready to cash out'), findsNothing);
    expect(find.byKey(const ValueKey('wallet-cashout')), findsNothing);

    // The top-up: ₱200 is chosen and marked Popular.
    expect(find.text('Top up with GCash'), findsOneWidget);
    expect(find.text('95 Honey per ₱100'), findsOneWidget);
    expect(find.text('POPULAR'), findsOneWidget);
    expect(find.text('Pay ₱200.00 with GCash'), findsOneWidget);
    expect(text(tester, 'topup-get'), '190 Honey');
    expect(find.text('From ₱100.00 to ₱5,000.00, in steps of ₱20.00'), findsOneWidget);

    // Another amount: too little says what's allowed; a good one is what Pay pays.
    await tester.enterText(find.byKey(const ValueKey('topup-amount')), '30');
    await settle(tester, 5);
    expect(find.text('Enter ₱100 to ₱5,000, in steps of ₱20'), findsOneWidget);
    expect(find.text('Choose an amount'), findsOneWidget);
    expect(payEnabled(tester), isFalse);
    expect(text(tester, 'topup-get'), '0 Honey');

    await tester.enterText(find.byKey(const ValueKey('topup-amount')), '260');
    await settle(tester, 5);
    expect(find.text('Pay ₱260.00 with GCash'), findsOneWidget);
    expect(text(tester, 'topup-get'), '247 Honey');
    expect(payEnabled(tester), isTrue);

    // A pack takes over from the typed amount.
    await tester.tap(find.byKey(const ValueKey('pack-500')));
    await settle(tester, 5);
    expect(find.text('Pay ₱500.00 with GCash'), findsOneWidget);
    expect(find.text('260'), findsNothing);

    // The activity: what came in and went out, each with the balance after it.
    await scrollTo(tester, find.text('Recent activity'));
    await settle(tester, 20);
    expect(text(tester, 'activity-summary'), '+380 in · −40 out');
    await scrollTo(tester, find.text('Balance from SkillHive 1.0'));
    expect(find.text('GCash top-up'), findsOneWidget);
    expect(find.text('Dec 8, 2026 · 3:00 PM'), findsOneWidget);
    expect(find.text('GCash top-up ₱200 (TU-20261208-FHBC39)'), findsOneWidget);
    expect(find.text('+190'), findsNWidgets(2));
    expect(find.text('Bal 340'), findsOneWidget);
    expect(find.text('Booked a session'), findsOneWidget);
    expect(find.text('−40'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-out')));
    await settle(tester, 20);
    expect(find.text('Booked a session'), findsOneWidget);
    expect(find.text('GCash top-up'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('activity-in')));
    await settle(tester, 20);
    expect(find.text('Booked a session'), findsNothing);
    expect(find.text('GCash top-up'), findsOneWidget);

    // Back goes to Profile (its title; the bar says Profile too).
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.descendant(of: find.byType(HoneyPageBar), matching: find.text('Profile')), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets('a top-up still waiting for GCash is picked up again; Choose another amount lets it go', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /wallet': (_) => {
        ...wallet(),
        'pendingTopups': [topup()],
      },
      'GET /wallet/transactions': (_) => page(const []),
      'GET /wallet/topups/TU-20261205-ABC123': (_) => {'topup': topup()},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    goTo(tester, '/wallet');
    await settle(tester);

    expect(find.text('Waiting for GCash…'), findsOneWidget);
    expect(find.byKey(const ValueKey('topup-pay')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('topup-reopen')));
    await settle(tester, 5);
    expect(h.opened.single.toString(), 'https://gcash.test/checkout/pi_1');

    await tester.tap(find.byKey(const ValueKey('topup-restart')));
    await settle(tester, 5);
    expect(find.text('Waiting for GCash…'), findsNothing);
    expect(find.text('Pay ₱200.00 with GCash'), findsOneWidget);

    // Not picked up again when the wallet reloads.
    int loads() => server.requests.where((r) => r.method == 'GET' && r.path == '/wallet').length;
    final before = loads();
    ProviderScope.containerOf(tester.element(find.byType(SkillHiveApp)), listen: false).invalidate(walletProvider);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(loads(), greaterThan(before));
    expect(find.text('Waiting for GCash…'), findsNothing);
  });

  testWidgets('a checkout that times out says so, and Pay comes back', (tester) async {
    var status = 'awaiting_gcash';
    final server = FakeServer({
      ...baseRoutes(),
      'GET /wallet': (_) => wallet(),
      'GET /wallet/transactions': (_) => page(const []),
      'POST /wallet/topups': (_) => (status: 201, body: {'topup': topup()}),
      'GET /wallet/topups/TU-20261205-ABC123': (_) => {'topup': topup(status: status)},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    goTo(tester, '/wallet');
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('topup-pay')));
    await settle(tester);
    expect(find.text('Waiting for GCash…'), findsOneWidget);

    status = 'expired';
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(find.text('That GCash checkout timed out. No money was taken.'), findsOneWidget);
    expect(find.byKey(const ValueKey('topup-pay')), findsOneWidget);
  });

  testWidgets('wide windows: Back to Profile, the jar and top-up beside the activity; a tutor cashes out', (tester) async {
    final server = FakeServer({
      ...baseRoutes(tutor: true, balance: 400, cashable: 250),
      'GET /wallet': (_) => wallet(balance: 400),
      'GET /wallet/transactions': (_) => page([
        tx('x1', 'earning', 60, 400, note: 'Java OOP for CS 2, Mon, Nov 30, 3:00 PM'),
        tx('x2', 'cashout_hold', -150, 340, note: 'Cash-out to GCash, paid 2026-12-13'),
      ]),
      'GET /tutor/summary': (_) => {
        'wallet': {'balance': 400, 'cashable': 250, 'cashoutHeld': 0},
        'incomingHoney': 0,
        'nextPayout': null,
        'pendingCashouts': {'count': 0, 'honey': 0},
        'cashout': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06', 'canRequest': true},
      },
      'GET /tutor/slots': (_) => page(const []),
      'GET /tutor/sessions': (_) => {'sessions': <Object>[]},
      'GET /cashouts/account': (_) => {
        'gcash': {'number': '09000000587', 'name': 'Jorge Mirano'},
        'rules': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06'},
      },
      'GET /cashouts': (_) => page(const []),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);
    goTo(tester, '/wallet');
    await settle(tester);

    expect(find.byTooltip('Back to Profile'), findsOneWidget);
    expect(find.text('Honey wallet'), findsOneWidget);
    expect(text(tester, 'wallet-balance'), '400');
    expect(find.text('Ready to cash out'), findsOneWidget);
    expect(find.text('On the way to GCash'), findsOneWidget);
    expect(find.text('250 Honey'), findsOneWidget);
    expect(find.text('Waiting for GCash to confirm…'), findsNothing);

    // The activity has the column beside the jar and the top-up, from the top.
    final activity = tester.getTopLeft(find.text('Recent activity'));
    final topupTitle = tester.getTopLeft(find.text('Top up with GCash'));
    expect(activity.dx, greaterThan(topupTitle.dx + 300));
    expect(activity.dy, lessThan(topupTitle.dy));
    expect(find.text('Dec 8, 2026 · 3:00 PM · Java OOP for CS 2, Mon, Nov 30, 3:00 PM'), findsOneWidget);
    expect(find.text('Balance 400'), findsOneWidget);
    expect(find.text('−150'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wallet-cashout')));
    await settle(tester);
    expect(find.text('Cash out'), findsOneWidget);
  });

  testWidgets('the GCash return link still opens that top-up on its own page', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /wallet': (_) => wallet(),
      'GET /wallet/transactions': (_) => page(const []),
      'GET /wallet/topups/TU-20261205-ABC123': (_) => {'topup': topup(status: 'honey_added')},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    goTo(tester, '/wallet/topup/TU-20261205-ABC123');
    await settle(tester);

    expect(find.text('Honey added!'), findsOneWidget);
    expect(find.text('+190 Honey'), findsOneWidget);
  });
}
