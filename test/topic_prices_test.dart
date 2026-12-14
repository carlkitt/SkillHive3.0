import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/app/app.dart';
import 'package:skillhive/app/router.dart';

import 'support/fakes.dart';

/// Each topic of a session (one open time) has its own title, what it covers and its own price:
/// the session page lists them and books the one picked; the tutor sets each topic's price.
void main() {
  void goTo(WidgetTester tester, String path) =>
      ProviderScope.containerOf(tester.element(find.byType(SkillHiveApp)), listen: false).read(routerProvider).go(path);

  Future<Finder> reach(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    return f;
  }

  Map<String, dynamic> topic(String id, String title, int price, {int days = 2, String? description}) => {
    ...slot(id: id, days: days),
    'topic': title,
    'description': ?description,
    'priceHoney': price,
  };

  final topics = [
    topic('s1', 'Lists and for loops', 40, description: 'Looping over lists, step by step.'),
    topic('s2', 'Functions', 70, days: 3, description: 'Parameters, return values and scope.'),
  ];

  Map<String, FakeRoute> sessionRoutes({List<Object?> bookings = const []}) => {
    ...baseRoutes(),
    'GET /sessions/ses1': (_) => {
      'session': {
        ...sessionCard(),
        'priceHoney': 40, // the cheapest topic
        'description': 'Loops, functions and your first program.',
        'tutor': person(id: 't1', name: 'Jorge Mirano', roles: const ['learner', 'tutor']),
      },
    },
    'GET /sessions/ses1/slots': (_) => {'slots': topics},
    'GET /sessions/ses1/reviews': (_) => page(const []),
    'GET /bookings': (_) => page(bookings),
    'GET /bookings/quote': (r) {
      final picked = topics.firstWhere((t) => t['id'] == r.query['slotId']);
      final price = picked['priceHoney'] as int;
      return {...quote(), 'slot': picked, 'priceHoney': price, 'paidHoney': price, 'balanceAfter': 300 - price};
    },
  };

  testWidgets('each topic shows its own price, and Catch the Skill! books the one picked', (tester) async {
    final server = FakeServer(sessionRoutes());
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    goTo(tester, '/session/ses1');
    await settle(tester);

    expect(find.text('Lists and for loops'), findsOneWidget);
    expect(find.text('Looping over lists, step by step.'), findsOneWidget);
    expect(find.text('Functions'), findsOneWidget);
    expect(find.text('Parameters, return values and scope.'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('slot-s1')), matching: find.text('40')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('slot-s2')), matching: find.text('70')), findsOneWidget);
    // The first topic is chosen: its price, and your Honey before and after.
    expect(find.textContaining('Lists and for loops ·'), findsOneWidget);
    expect(find.text('300 → 260'), findsOneWidget);

    await tester.tap(await reach(tester, find.byKey(const ValueKey('slot-s2'))));
    await settle(tester);
    expect(find.textContaining('Functions ·'), findsOneWidget);
    expect(find.text('300 → 230'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('session-book')));
    await settle(tester);
    expect(server.last('GET', '/bookings/quote').query['slotId'], 's2');
    expect(find.text('Pay 70 Honey'), findsOneWidget);
  });

  testWidgets('wide windows: the booking panel beside the page follows the topic picked', (tester) async {
    final server = FakeServer(sessionRoutes());
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);
    goTo(tester, '/session/ses1');
    await settle(tester);

    expect(find.text('Topic price'), findsOneWidget);
    expect(find.text('Selected topic'), findsOneWidget);
    expect(find.text('300 → 260'), findsOneWidget);

    await tester.tap(await reach(tester, find.byKey(const ValueKey('slot-s2'))));
    await settle(tester);
    expect(find.text('300 → 230'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('session-book')));
    await settle(tester);
    expect(server.last('GET', '/bookings/quote').query['slotId'], 's2');
  });

  testWidgets('a topic you booked says You’re in!, and you can cancel it there', (tester) async {
    final server = FakeServer({
      ...sessionRoutes(bookings: [booking()]), // booked: s1
      'POST /bookings/b1/cancel': (_) => {'booking': {...booking(), 'status': 'cancelled'}},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    goTo(tester, '/session/ses1');
    await settle(tester);

    // The topic not booked yet is chosen first; the booked one says so.
    expect(find.textContaining('Functions ·'), findsOneWidget);
    expect(find.text('Booked'), findsOneWidget);

    await tester.tap(await reach(tester, find.byKey(const ValueKey('slot-s1'))));
    await settle(tester);
    expect(find.text('You’re in!'), findsOneWidget);
    expect(find.byKey(const ValueKey('session-bookings')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('session-cancel')));
    await settle(tester);
    await tester.tap(find.text('Cancel booking'));
    await settle(tester);
    expect(server.got('POST', '/bookings/b1/cancel'), isTrue);
  });

  testWidgets('the tutor sets a title, what it covers and a price for each topic', (tester) async {
    final server = FakeServer({
      ...baseRoutes(tutor: true),
      'GET /tutor/summary': (_) => {
        'wallet': {'balance': 300, 'cashable': 0, 'cashoutHeld': 0},
        'incomingHoney': 0,
        'nextPayout': null,
        'pendingCashouts': {'count': 0, 'honey': 0},
        'cashout': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06', 'canRequest': false},
        'followerCount': 0,
      },
      'GET /tutor/slots': (_) => page(const []),
      'GET /tutor/sessions': (_) => {'sessions': <Object>[]},
      'GET /tutor/limits': (_) => {
        'slot': {'minMinutes': 15, 'maxMinutes': 240, 'maxDaysAhead': 90, 'maxPerRequest': 10},
        'seats': {'online': {'maxSeats': 5}, 'faceToFace': {'maxSeats': 10}},
      },
      'POST /tutor/sessions/new1/slots': (_) => (status: 201, body: {'slots': topics}),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    goTo(tester, '/hive/session/new1/slots');
    await settle(tester);
    expect(find.text('Step 2 of 2 · Topics (Manila time)'), findsOneWidget);

    await tester.enterText(await reach(tester, find.byKey(const ValueKey('topic-title-0'))), 'Lists and for loops');
    await tester.enterText(await reach(tester, find.byKey(const ValueKey('topic-description-0'))), 'Looping over lists, step by step.');

    // No price yet: nothing is sent.
    await tester.tap(await reach(tester, find.byKey(const ValueKey('slots-save'))));
    await settle(tester);
    expect(find.text('Topic 1: Set a price for this topic.'), findsOneWidget);
    expect(server.got('POST', '/tutor/sessions/new1/slots'), isFalse);

    await tester.enterText(await reach(tester, find.byKey(const ValueKey('topic-price-0'))), '40');
    await tester.tap(await reach(tester, find.byKey(const ValueKey('slots-add'))));
    await settle(tester);
    // The next topic starts at the last one's price; this one costs more.
    await reach(tester, find.byKey(const ValueKey('topic-price-1')));
    expect(find.descendant(of: find.byKey(const ValueKey('topic-price-1')), matching: find.text('40')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('topic-price-1')), '70');
    await tester.enterText(await reach(tester, find.byKey(const ValueKey('topic-title-1'))), 'Functions');

    await tester.tap(await reach(tester, find.byKey(const ValueKey('slots-save'))));
    await settle(tester);
    final sent = (server.last('POST', '/tutor/sessions/new1/slots').json['slots'] as List).cast<Map<String, dynamic>>();
    expect(sent, hasLength(2));
    expect(sent[0]['topic'], 'Lists and for loops');
    expect(sent[0]['description'], 'Looping over lists, step by step.');
    expect(sent[0]['priceHoney'], 40);
    expect(sent[1]['topic'], 'Functions');
    expect(sent[1].containsKey('description'), isFalse);
    expect(sent[1]['priceHoney'], 70);
  });
}
