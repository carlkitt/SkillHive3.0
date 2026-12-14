import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/app/platform.dart';
import 'package:skillhive/data/picture_cache.dart';
import 'package:skillhive/models/feed.dart';
import 'package:skillhive/screens/notifications_screen.dart';
import 'package:skillhive/widgets/pictures.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'support/fakes.dart';

/// The feed on Home, reactions, follows and session pictures (docs/FEED_PLAN.md §7).
void main() {
  Finder homeScroll() => find.descendant(of: find.byKey(const ValueKey('home-scroll')), matching: find.byType(Scrollable)).first;
  Finder inCard(String id, Finder f) => find.descendant(of: find.byKey(ValueKey('feed-card-$id')), matching: f);

  /// Scrolls Home until [finder] is on screen. The last jump is laid out on the next frame.
  Future<void> scrollTo(WidgetTester tester, Finder finder, double delta, {int maxScrolls = 50}) async {
    await tester.scrollUntilVisible(finder, delta, scrollable: homeScroll(), maxScrolls: maxScrolls);
    await tester.pump();
  }

  testWidgets('the feed shows posts and loads the next page at the end', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /feed': (r) => r.query['cursor'] == null
          ? feedPage([for (var i = 1; i <= 10; i++) feedItem(id: 'p$i', title: 'Session $i')], next: 'c1')
          : feedPage([feedItem(id: 'p11', title: 'Session 11'), feedItem(id: 'p12', title: 'Session 12')]),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    // Under the welcome card, the hives and the Queen bees.
    await scrollTo(tester, find.text('Session 1'), 300);
    expect(find.text('Session 1'), findsOneWidget);
    await scrollTo(tester, find.text('You’re all caught up with the hive'), 600, maxScrolls: 80);
    await settle(tester);

    final pages = server.requests.where((r) => r.method == 'GET' && r.path == '/feed').toList();
    expect(pages.first.query['tab'], 'all');
    expect(pages.any((r) => r.query['cursor'] == 'c1'), isTrue);
    expect(find.text('Session 12', skipOffstage: false), findsOneWidget);
  });

  testWidgets('the reaction picker changes the card at once, and a refusal changes it back', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /feed': (_) => feedPage([feedItem(reacted: reactions(counts: {'like': 2}))]),
      'PUT /sessions/p1/reaction': (r) => {'reactions': reactions(counts: {'like': 2, r.json['kind'] as String: 1}, mine: r.json['kind'] as String)},
      'DELETE /sessions/p1/reaction': (_) => apiError(500, 'server_error', 'The hive is busy. Try again.'),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);
    await scrollTo(tester, find.byKey(const ValueKey('react-p1')), 300);

    await tester.longPress(find.byKey(const ValueKey('react-p1')));
    await tester.pump();
    expect(find.byKey(const ValueKey('reaction-picker')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reaction-pick-love')));
    await tester.pump(); // before the server answers
    expect(inCard('p1', find.text('Love')), findsOneWidget);
    await settle(tester);
    expect(server.last('PUT', '/sessions/p1/reaction').json['kind'], 'love');
    expect(inCard('p1', find.text('Love')), findsOneWidget);
    expect(inCard('p1', find.text('3')), findsOneWidget); // 2 likes + 1 love

    // A tap on your reaction takes it away; the server refuses, so it comes back.
    await tester.tap(find.byKey(const ValueKey('react-p1')));
    await tester.pump();
    expect(inCard('p1', find.text('Like')), findsOneWidget);
    await settle(tester);
    expect(inCard('p1', find.text('Love')), findsOneWidget);
    expect(find.text('The hive is busy. Try again.'), findsOneWidget);
  });

  testWidgets('a guest who taps Like is asked to log in', (tester) async {
    final server = FakeServer({...baseRoutes(), 'GET /feed': (_) => feedPage([feedItem(following: null)])});
    final h = Harness(server);
    await h.pump(tester);
    await tester.tap(find.byKey(const ValueKey('login-guest')));
    await settle(tester);

    await scrollTo(tester, find.byKey(const ValueKey('react-p1')), 300);
    await tester.tap(find.byKey(const ValueKey('react-p1')));
    await settle(tester);
    expect(find.text('Log in to continue'), findsOneWidget);
    expect(server.got('PUT', '/sessions/p1/reaction'), isFalse);
  });

  testWidgets('Follow changes every card from that tutor', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /feed': (_) => feedPage([
        feedItem(id: 'p1', title: 'Python basics'),
        feedItem(id: 'p2', title: 'Java basics'),
        feedItem(id: 'p3', title: 'Calculus', tutorId: 't2', tutorName: 'Ana Reyes'),
      ]),
      'PUT /tutors/t1/follow': (_) => {'follow': {'tutorId': 't1', 'following': true, 'notify': true, 'followerCount': 4}},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    await scrollTo(tester, find.byKey(const ValueKey('feed-card-p1')), 300);
    await tester.tap(inCard('p1', find.text('Follow')));
    await settle(tester);
    expect(server.got('PUT', '/tutors/t1/follow'), isTrue);
    // Phones say it short, on a green chip.
    expect(inCard('p1', find.text('Swarm')), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey('feed-card-p3')), 300);
    expect(inCard('p2', find.text('Swarm')), findsOneWidget);
    expect(inCard('p3', find.text('Follow')), findsOneWidget);
  });

  testWidgets('pictures: each count has its layout, with +1 on the fifth of six', (tester) async {
    for (var n = 0; n <= 6; n++) {
      int? opened;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pictureStoreProvider.overrideWithValue(NoPictures())],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                child: PictureGrid(pictures: [for (var i = 0; i < n; i++) SessionPicture.fromJson(picture(i))], onOpen: (i) => opened = i),
              ),
            ),
          ),
        ),
      );
      final tiles = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('picture-tile-'));
      expect(tiles, findsNWidgets(n > 5 ? 5 : n), reason: '$n pictures');
      expect(find.text('+1'), n == 6 ? findsOneWidget : findsNothing, reason: '$n pictures');
      if (n > 0) {
        await tester.tap(find.byKey(ValueKey('picture-tile-${n - 1 > 4 ? 4 : n - 1}')));
        expect(opened, n - 1 > 4 ? 4 : n - 1);
      }
    }
  });

  testWidgets('a post shows its first picture; it opens them all full screen, arrow keys step through, Esc closes', (tester) async {
    final server = FakeServer({...baseRoutes(), 'GET /feed': (_) => feedPage([feedItem(pictures: 4)])});
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);

    final cover = find.byKey(const ValueKey('feed-cover-p1'));
    await scrollTo(tester, cover, 300);
    expect(inCard('p1', find.byType(SessionPictureView)), findsOneWidget);
    expect(inCard('p1', find.text('4')), findsOneWidget); // how many pictures
    await tester.tap(cover);
    await settle(tester);
    expect(find.text('1 / 4'), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
    }
    expect(find.text('4 / 4'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // the last one stays
    await settle(tester);
    expect(find.text('4 / 4'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(tester);
    expect(find.text('3 / 4'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byKey(const ValueKey('viewer-position')), findsNothing);
  });

  testWidgets('Following with no follows suggests tutors to follow; a guest is asked to log in', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /feed': (r) => r.query['tab'] == 'following' ? feedPage(const []) : feedPage([feedItem()]),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    // The switch sticks to the top once the feed is scrolled to.
    await scrollTo(tester, find.byKey(const ValueKey('feed-card-p1')), 300);
    await tester.tap(find.byKey(const ValueKey('feed-tab-following')));
    await settle(tester);
    await scrollTo(tester, find.text('Follow tutors to see their sessions here'), 300);
    expect(find.byKey(const ValueKey('follow-t1')), findsOneWidget);
    expect(server.requests.any((r) => r.path == '/feed' && r.query['tab'] == 'following'), isTrue);
  });

  testWidgets('the editor uploads pictures after the session is created, offers Retry, then goes on', (tester) async {
    var uploads = 0;
    final server = FakeServer({
      ...baseRoutes(tutor: true),
      'GET /tutor/summary': (_) => {
        'wallet': {'balance': 300, 'cashable': 0, 'cashoutHeld': 0},
        'incomingHoney': 0,
        'nextPayout': null,
        'pendingCashouts': {'count': 0, 'honey': 0},
        'cashout': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06', 'canRequest': false},
        'followerCount': 12,
      },
      'GET /tutor/slots': (_) => page(const []),
      'GET /tutor/sessions': (_) => {'sessions': <Object>[]},
      'GET /tutor/limits': (_) => {
        'slot': {'minMinutes': 15, 'maxMinutes': 240, 'maxDaysAhead': 90, 'maxPerRequest': 10},
        'seats': {'online': {'maxSeats': 5}, 'faceToFace': {'maxSeats': 10}},
      },
      'POST /tutor/sessions': (_) => (status: 201, body: {'session': {'id': 'new1', 'title': 'Python basics'}}),
      'POST /tutor/sessions/new1/images': (_) {
        uploads++;
        // The second picture fails the first time.
        if (uploads == 2) return apiError(500, 'server_error', 'Upload failed.');
        return (status: 201, body: {'image': picture(uploads), 'images': <Object>[]});
      },
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);

    await tester.tap(find.byKey(const ValueKey('hive-new-session')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('session-category')));
    await settle(tester);
    await tester.tap(find.text('Programming').last);
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('session-title')), 'Python basics');
    await tester.enterText(find.byKey(const ValueKey('session-description')), 'Loops, functions and your first program.');
    await tester.enterText(find.widgetWithText(TextField, 'Skills'), 'Python');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    // Brings a part of the form on screen (the jump is laid out on the next frame).
    Future<Finder> reach(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      return f;
    }

    h.photos.picks.add([PickedImage('a.png', onePixelPng), PickedImage('b.png', onePixelPng)]);
    await tester.tap(await reach(find.byKey(const ValueKey('picture-add'))));
    await settle(tester);
    expect(find.text('COVER'), findsOneWidget);
    expect(server.got('POST', '/tutor/sessions/new1/images'), isFalse); // not before the session exists

    await tester.tap(await reach(find.byKey(const ValueKey('session-save'), skipOffstage: false)));
    await settle(tester);
    final order = [for (final r in server.requests) if (r.method == 'POST') r.path];
    expect(order.indexOf('/tutor/sessions'), lessThan(order.indexOf('/tutor/sessions/new1/images')));
    expect(uploads, 2);
    expect(find.text('Some pictures didn’t upload. Tap Retry on them, or go on and add them later from Your hive.'), findsOneWidget);
    await reach(find.byKey(const ValueKey('session-save'), skipOffstage: false));
    expect(find.text('Go on to topics'), findsOneWidget);

    await tester.tap(await reach(find.text('Retry')));
    await settle(tester);
    expect(uploads, 3);
    expect(find.text('Retry'), findsNothing);

    await tester.tap(await reach(find.byKey(const ValueKey('session-save'), skipOffstage: false)));
    await settle(tester);
    expect(find.text('Step 2 of 2 · Topics (Manila time)'), findsOneWidget);
    expect(find.byKey(const ValueKey('slots-followers')), findsOneWidget);
  });

  test('a tutor.posted notification opens the session; the other new ones go to Your hive', () {
    NotificationItem n(String type, Map<String, dynamic> data) =>
        NotificationItem(id: 'n1', type: type, title: '', body: '', data: data, read: false, createdAt: null);
    expect(routeForNotification(n('tutor.posted', {'sessionId': 'ses9', 'tutorId': 't1'})), '/session/ses9');
    expect(routeForNotification(n('tutor.followed', {'followerId': 'u1'})), '/hive');
    expect(routeForNotification(n('session.image_removed', {'sessionId': 'ses9'})), '/hive/session/ses9/pictures');
  });
}
