import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'support/fakes.dart';

/// Bookings as the Bookings design draws it: Upcoming | Past with their counts, the next session
/// on a dark card counting down, the later ones, cancelling on the card, rating past sessions
/// with the stars, and on wide windows the month and the reminder beside the list.
void main() {
  Map<String, dynamic> jorge() => {
    ...person(id: 't1', name: 'Jorge Mirano', username: 'jorge.mirano', roles: const ['learner', 'tutor']),
    'course': 'BSCS',
    'tutor': {'ratingAvg': 4.6, 'ratingCount': 5, 'sessionsDone': 9, 'followerCount': 3, 'skills': <String>[], 'categoryIds': <String>[]},
  };

  /// A booking as the server sends it now: with the session's words, tags, hive and picture.
  Map<String, dynamic> booked(String id, String title, {int days = 2, bool live = false, bool canCancel = true}) => {
    ...booking(),
    'id': id,
    'startsAt': inDays(days),
    'endsAt': inDays(days, hour: 15),
    'slot': {...slot(id: 'slot-$id', days: days, status: live ? 'live' : 'scheduled'), 'sessionId': 'ses-$id'},
    'session': {
      'id': 'ses-$id',
      'title': title,
      'description': 'Loops and lists, hands on.',
      'skills': ['python', 'beginner'],
      'category': {'id': 'c1', 'name': 'Programming', 'color': '#F7A21B', 'icon': 'code'},
      'picture': null,
    },
    'tutor': jorge(),
    'cancel': {'allowed': canCancel, 'deadline': inDays(1)},
  };

  /// A booking from a server that only sends the session's id and title.
  Map<String, dynamic> plain(String id, String title, {int days = 5}) => {
    ...booking(),
    'id': id,
    'startsAt': inDays(days),
    'endsAt': inDays(days, hour: 15),
    'slot': slot(id: 'slot-$id', days: days),
    'session': {'id': 'ses-$id', 'title': title},
  };

  Map<String, dynamic> attended(String id, String title, {int? rated}) => {
    ...booked(id, title, days: -3),
    'status': 'completed',
    'escrow': 'released',
    'slot': {...slot(id: 'slot-$id', days: -3, status: 'completed'), 'sessionId': 'ses-$id'},
    'cancel': {'allowed': false, 'deadline': inDays(-4)},
    'review': rated == null ? null : {'id': 'r-$id', 'rating': rated, 'comment': ''},
    'canReview': rated == null,
  };

  Map<String, FakeRoute> routes({List<Object> upcoming = const [], List<Object> past = const []}) => {
    ...baseRoutes(),
    'GET /bookings': (r) => page(r.query['when'] == 'past' ? past : upcoming),
  };

  Future<void> openBookings(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('nav-bookings')));
    await settle(tester);
  }

  Finder list(String tab) => find.descendant(of: find.byKey(ValueKey('bookings-$tab')), matching: find.byType(Scrollable)).first;

  testWidgets('phones: Upcoming | Past with their counts; the next session on the dark card, then Later on', (tester) async {
    final server = FakeServer(
      routes(
        upcoming: [booked('b1', 'Python basics'), plain('b2', 'Calculus I: Limits')],
        past: [attended('p1', 'UI design basics')],
      ),
    );
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    await openBookings(tester);

    // The switch is on the honey bar, where Home has the search.
    expect(find.bySemanticsLabel('Upcoming, 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Past, 1'), findsOneWidget);
    expect(find.text('Search skills, sessions or tutors'), findsNothing);

    // The next one: Next up, the countdown, the tutor with their rating, when, where, the price.
    expect(find.text('Next up'), findsOneWidget);
    expect(find.text('Booked'), findsOneWidget);
    expect(find.text('Starts in'), findsOneWidget);
    expect(find.text('Python basics'), findsOneWidget);
    expect(find.text('4.6 · BSCS'), findsOneWidget);
    expect(find.text('Loops and lists, hands on.'), findsOneWidget);
    expect(find.text('Programming'), findsOneWidget);
    expect(find.text('85 Honey'), findsOneWidget);
    expect(find.text('2 of 5 seats filled'), findsOneWidget);
    expect(find.text('#python'), findsOneWidget);
    // Joining opens when the tutor goes live, as the server has it.
    expect(find.text('Join opens when Jorge goes live'), findsOneWidget);
    expect(find.byKey(const ValueKey('join-b1')), findsNothing);

    // Add to calendar opens a Google Calendar event with the session in it.
    await tester.tap(find.byKey(const ValueKey('calendar-b1')));
    await settle(tester);
    final event = h.opened.single;
    expect(event.host, 'calendar.google.com');
    expect(event.queryParameters['text'], 'Python basics');
    expect(event.queryParameters['dates'], matches(RegExp(r'^\d{8}T\d{6}Z/\d{8}T\d{6}Z$')));

    // The rest under Later on; a booking without the session's details still shows.
    await tester.scrollUntilVisible(find.text('Calculus I: Limits'), 300, scrollable: list('upcoming'));
    await tester.pump();
    expect(find.text('Later on'), findsOneWidget);
    expect(find.text('Calculus I: Limits'), findsOneWidget);
  });

  testWidgets('phones: cancelling asks on the card first, then gives the Honey back', (tester) async {
    final server = FakeServer({
      ...routes(upcoming: [booked('b1', 'Python basics')]),
      'POST /bookings/b1/cancel': (_) => {'booking': {...booked('b1', 'Python basics'), 'status': 'cancelled'}},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    await openBookings(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('cancel-b1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cancel-b1')));
    await settle(tester);
    expect(find.text('Cancel this booking? You’ll get your 85 Honey back.'), findsOneWidget);

    // Keep it puts the buttons back.
    await tester.tap(find.byKey(const ValueKey('cancel-keep-b1')));
    await settle(tester);
    expect(find.byKey(const ValueKey('cancel-yes-b1')), findsNothing);
    expect(server.got('POST', '/bookings/b1/cancel'), isFalse);

    await tester.tap(find.byKey(const ValueKey('cancel-b1')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('cancel-yes-b1')));
    await settle(tester);
    expect(server.got('POST', '/bookings/b1/cancel'), isTrue);
    expect(find.text('Booking cancelled. 85 Honey is back in your wallet.'), findsOneWidget);
  });

  testWidgets('phones: a live online session has Join session; past ones are rated with the stars', (tester) async {
    final server = FakeServer({
      ...routes(
        upcoming: [booked('b1', 'Python basics', days: 0, live: true, canCancel: false)],
        past: [attended('p1', 'UI design basics'), attended('p2', 'Debugging workshop', rated: 5)],
      ),
      'POST /bookings/p1/review': (_) => {'review': {'id': 'r1', 'rating': 4, 'comment': ''}},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    await openBookings(tester);

    expect(find.text('Live now'), findsOneWidget);
    expect(find.text('Starts in'), findsNothing);
    expect(find.byKey(const ValueKey('cancel-b1')), findsNothing); // too late to cancel
    await tester.ensureVisible(find.byKey(const ValueKey('join-b1')));
    await tester.pump();
    expect(find.byKey(const ValueKey('join-b1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bookings-tab-past')));
    await settle(tester);
    expect(find.text('Rate this session'), findsOneWidget);
    expect(find.text('Done'), findsWidgets);

    // A star opens the review with that many chosen; a comment is optional.
    await tester.tap(find.byKey(const ValueKey('rate-p1-4')));
    await settle(tester);
    expect(find.text('Rate “UI design basics”'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-send')));
    await settle(tester);
    expect(server.last('POST', '/bookings/p1/review').json, {'rating': 4, 'comment': ''});
    expect(find.text('Thanks for rating!'), findsOneWidget);

    // A rated one shows its stars, which can't be changed.
    await tester.scrollUntilVisible(find.text('You rated it 5/5'), 300, scrollable: list('past'));
    await tester.pump();
    expect(find.byKey(const ValueKey('rate-p2-1')), findsNothing);
    expect(find.byKey(const ValueKey('rebook-p2')), findsOneWidget);
  });

  testWidgets('phones: nothing booked yet leads back to the sessions', (tester) async {
    final h = Harness(FakeServer(routes()), signedIn: true);
    await h.pump(tester);
    await openBookings(tester);

    expect(find.text('No upcoming sessions'), findsOneWidget);
    expect(find.bySemanticsLabel('Upcoming, 0'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bookings-tab-past')));
    await settle(tester);
    expect(find.text('No past sessions yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bookings-tab-upcoming')));
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('bookings-browse')));
    await settle(tester);
    expect(find.text('Search skills, sessions or tutors'), findsOneWidget); // Home's honey bar
  });

  testWidgets('wide: the title and the switch, the cards side by side, the month and the reminder beside them', (tester) async {
    final server = FakeServer(
      routes(upcoming: [booked('b1', 'Python basics'), booked('b2', 'Calculus I: Limits', days: 4)], past: [attended('p1', 'UI design basics')]),
    );
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);
    await openBookings(tester);

    expect(find.text('Every session you’ve booked in the hive'), findsOneWidget);
    expect(find.bySemanticsLabel('Upcoming, 2'), findsOneWidget);
    expect(find.text('Add to calendar'), findsNWidgets(2));
    expect(find.text('Cancel booking'), findsOneWidget);

    // The next session's picture is beside its words.
    final cover = tester.getRect(find.bySemanticsLabel('Open Python basics'));
    final title = tester.getRect(find.text('Python basics'));
    expect(cover.right, lessThanOrEqualTo(title.left));
    expect(cover.top, lessThan(title.bottom));

    // The month: the day of the next session in honey, and when the reminder comes.
    expect(find.byKey(const ValueKey('bookings-month')), findsOneWidget);
    final start = HiveFormat.manila(DateTime.parse(inDays(2)));
    final now = HiveFormat.manila(DateTime.now());
    if (start.month != now.month) {
      await tester.tap(find.byTooltip('Next month'));
      await settle(tester);
    }
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    // Each day is read out on its own.
    expect(find.bySemanticsLabel(RegExp('^${months[start.month - 1]} ${start.day}, (today, )?session booked\$')), findsOneWidget);
    expect(tester.getSemantics(find.text('Every session you’ve booked in the hive')).label, 'Every session you’ve booked in the hive');
    expect(find.textContaining('15 minutes', findRichText: true), findsOneWidget);
  });
}
