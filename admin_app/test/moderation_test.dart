import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// Reviews, pictures and follower counts for the Home feed (FEED_PLAN F-3).

Map<String, dynamic> review(String id, {String learner = 'Ana Reyes', String comment = 'Clear and patient.', int rating = 5, bool hidden = false}) => {
  'id': id,
  'bookingId': 'b-$id',
  'sessionId': 'ses1',
  'tutorId': 't1',
  'learner': {'id': 'u-$id', 'username': learner.toLowerCase().replaceAll(' ', '.'), 'fullName': learner, 'initials': 'AR', 'roles': ['learner'], 'level': 2},
  'rating': rating,
  'comment': comment,
  'helpfulCount': 3,
  'createdAt': '2026-12-05T02:00:00Z',
  'session': {'id': 'ses1', 'title': 'Python basics'},
  'tutor': {'id': 't1', 'fullName': 'Jorge Mirano'},
  'hidden': hidden,
  if (hidden) 'hiddenAt': '2026-12-06T02:00:00Z',
  if (hidden) 'hiddenReason': 'Insults the tutor',
};

Map<String, dynamic> picture(String id, {String session = 'ses1', String title = 'Python basics'}) => {
  'id': id,
  'cardUrl': '/api/v1/files/sessions/AAAAAAAAAAAAAAAAAAAA$id-card.webp',
  'fullUrl': '/api/v1/files/sessions/AAAAAAAAAAAAAAAAAAAA$id-full.webp',
  'width': 1200,
  'height': 900,
  'color': '#336699',
  'addedAt': '2026-12-06T01:00:00Z',
  'session': {'id': session, 'title': title, 'active': true},
  'tutor': {'id': 't1', 'fullName': 'Jorge Mirano'},
};

Map<String, Object?> page(List<Object?> items) => {'items': items, 'page': 1, 'hasMore': false, 'total': items.length};

void main() {
  testWidgets('hiding a review sends the reason, and it leaves the list; Show again brings it back', (tester) async {
    final hidden = <String>{};
    final routes = baseRoutes()
      ..addAll({
        'GET /admin/reviews': (r) {
          final all = [
            review('r1', learner: 'Ana Reyes', comment: 'Worst tutor ever, total idiot.', rating: 1, hidden: hidden.contains('r1')),
            review('r2', learner: 'Leo Cruz', comment: 'Clear and patient.', hidden: hidden.contains('r2')),
          ];
          final want = r.query['hidden'];
          return page([for (final x in all) if (want == null || '${x['hidden']}' == want) x]);
        },
        'POST /admin/reviews/r1/hide': (r) {
          if ((r.json['reason'] as String? ?? '').length < 3) return apiError(400, 'validation_failed', 'Check the form.');
          hidden.add('r1');
          return {'review': review('r1', hidden: true)};
        },
        'POST /admin/reviews/r1/unhide': (_) {
          hidden.remove('r1');
          return {'review': review('r1')};
        },
      });
    final h = Harness(FakeServer(routes), signedIn: true);
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('nav-reviews')));
    await tester.pumpAndSettle();
    expect(h.server.last('GET', '/admin/reviews').query['hidden'], 'false'); // shown ones first
    expect(find.byKey(const ValueKey('review-r1')), findsOneWidget);
    expect(find.byKey(const ValueKey('review-r2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('review-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('review-hide')));
    await tester.pumpAndSettle();
    expect(find.text('Hide Ana Reyes’s review?'), findsOneWidget);

    await tester.tap(find.text('Hide review'));
    await tester.pumpAndSettle();
    expect(find.text('Required.'), findsOneWidget); // a reason first
    expect(h.server.requests.where((r) => r.path == '/admin/reviews/r1/hide'), isEmpty);

    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField)), 'Insults the tutor');
    await tester.tap(find.text('Hide review'));
    await tester.pumpAndSettle();
    expect(h.server.last('POST', '/admin/reviews/r1/hide').json, {'reason': 'Insults the tutor'});
    expect(find.text('Review hidden.'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-r1')), findsNothing);
    expect(find.byKey(const ValueKey('review-r2')), findsOneWidget);

    // The Hidden list has it, with the reason; Show again puts it back.
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first)).hideCurrentSnackBar();
    await tester.tap(find.text('Hidden').first);
    await tester.pumpAndSettle();
    expect(h.server.last('GET', '/admin/reviews').query['hidden'], 'true');
    await tester.tap(find.byKey(const ValueKey('review-r1')));
    await tester.pumpAndSettle();
    expect(find.text('Insults the tutor'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-show')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Show again')));
    await tester.pumpAndSettle();
    expect(h.server.requests.any((r) => r.method == 'POST' && r.path == '/admin/reviews/r1/unhide'), isTrue);
    expect(find.text('Review shown again.'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-r1')), findsNothing);
  });

  testWidgets('removing a picture sends the reason, and it leaves the grid', (tester) async {
    final removed = <String>{};
    final routes = baseRoutes()
      ..addAll({
        'GET /admin/session-images': (_) => page([
          for (final p in [picture('img1'), picture('img2', session: 'ses2', title: 'Calculus I')])
            if (!removed.contains(p['id'])) p,
        ]),
        'POST /admin/sessions/ses2/images/img2/remove': (r) {
          removed.add('img2');
          return {'images': <Object>[]};
        },
      });
    final h = Harness(FakeServer(routes), signedIn: true);
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('nav-pictures')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picture-img1')), findsOneWidget);
    expect(find.text('Calculus I'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('picture-remove-img2')));
    await tester.pumpAndSettle();
    expect(find.text('Remove this picture?'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField)), 'Shows a student ID card');
    await tester.tap(find.text('Remove picture'));
    await tester.pumpAndSettle();

    expect(h.server.last('POST', '/admin/sessions/ses2/images/img2/remove').json, {'reason': 'Shows a student ID card'});
    expect(find.text('Picture removed. Jorge Mirano was told.'), findsOneWidget);
    expect(find.byKey(const ValueKey('picture-img2')), findsNothing);
    expect(find.byKey(const ValueKey('picture-img1')), findsOneWidget);
  });

  testWidgets('a picture opens large, and can be removed from there', (tester) async {
    final routes = baseRoutes()
      ..addAll({
        'GET /admin/session-images': (_) => page([picture('img1')]),
        'POST /admin/sessions/ses1/images/img1/remove': (_) => {'images': <Object>[]},
      });
    final h = Harness(FakeServer(routes), signedIn: true);
    await h.pump(tester);
    await tester.tap(find.byKey(const ValueKey('nav-pictures')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('picture-open-img1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jorge Mirano · added'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this picture?'), findsOneWidget);
  });

  testWidgets('a tutor’s details show their followers', (tester) async {
    final tutor = {
      ...adminUser,
      'id': 't1',
      'username': 'jorge.mirano',
      'fullName': 'Jorge Mirano',
      'roles': ['learner', 'tutor'],
      'tutor': {'skills': ['Python'], 'categoryIds': <String>[], 'ratingCount': 4, 'ratingAvg': 4.5, 'sessionsDone': 12, 'followerCount': 1234},
    };
    final routes = baseRoutes()
      ..addAll({
        'GET /admin/users': (_) => {...page([tutor]), 'total': 1},
        'GET /admin/users/t1': (_) => {
          'user': {...tutor, 'stats': {'bookings': 0, 'upcomingBookings': 0, 'upcomingSlots': 2, 'pendingCashouts': 0}},
        },
        'GET /admin/users/t1/transactions': (_) => page(const []),
      });
    final h = Harness(FakeServer(routes), signedIn: true);
    await h.pump(tester);
    await tester.tap(find.byKey(const ValueKey('nav-users')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jorge Mirano').first);
    await tester.pumpAndSettle();

    final panel = find.ancestor(of: find.text('TEACHING'), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Followers'), 150, scrollable: panel);
    await tester.pumpAndSettle();
    expect(find.text('Followers'), findsOneWidget);
    expect(find.text('1,234'), findsOneWidget);
  });
}
