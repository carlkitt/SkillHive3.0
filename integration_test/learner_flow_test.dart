// The Phase 10 exit check, learner side, end to end against a real server:
//   a learner tops up with GCash, books a session, chats with the tutor, and joins the live call.
// Liza (the tutor) is played through the API: she opens the slot, replies, and goes live.
//
// Start the throwaway server first (in-memory database, demo data, test GCash checkout, the
// LiveKit project from backend/.env):
//   cd backend
//   npm run dev:memory -- --fake-gcash --livekit --host-name 127.0.0.1 --port 4100 --admin-port 4101
// then, in the repository root:
//   flutter test integration_test/learner_flow_test.dart -d windows --dart-define=API_URL=http://127.0.0.1:4100
// (one test file per run). Restart the server before running it again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  WidgetController.hitTestWarningShouldBeFatal = true; // a tap that would miss fails the test

  testWidgets('a learner tops up, books, chats with the tutor and joins the live call', (tester) async {
    final liza = await signIn('liza.moreno');
    final word = uniqueWord('Learn');
    final open = await openSlotSoon(liza, categorySlug: 'mathematics', word: word);

    final opened = <Uri>[];
    final api = await startApp(
      tester,
      openUrl: (uri) async {
        opened.add(uri);
        await authorizeTestGcash(uri); // Ana pays in GCash.
        return true;
      },
    );
    await logIn(tester, 'ana.lopez');
    await pumpUntil(tester, find.text('Welcome back to the hive, Ana'));
    int balance(Map<String, dynamic> me) => me.obj('user').obj('wallet').integer('balance');
    final before = balance(await api.get('/me'));

    // Top up ₱200: GCash opens, Ana authorizes, and the app sees the Honey arrive.
    await tapClear(tester, find.byKey(const ValueKey('home-balance')));
    await pumpUntil(tester, find.byKey(const ValueKey('pack-200')));
    await tapClear(tester, find.byKey(const ValueKey('pack-200')));
    await pumpUntil(tester, find.text('Pay ₱200.00 with GCash'));
    await tapClear(tester, find.byKey(const ValueKey('topup-pay')));
    await pumpUntil(tester, find.text('Honey added!'));
    expect(opened.single.path, startsWith('/checkout/'));
    final afterTopup = balance(await api.get('/me'));
    expect(afterTopup, greaterThan(before));

    // Find Liza's new session by search and book the open time.
    await tapClear(tester, find.byKey(const ValueKey('nav-home')));
    await pumpUntil(tester, find.text('Search skills, sessions or tutors'));
    await tapClear(tester, find.text('Search skills, sessions or tutors'));
    await pumpUntil(tester, find.byKey(const ValueKey('search-field')));
    await tester.enterText(find.byKey(const ValueKey('search-field')), word);
    await pumpUntil(tester, find.text(open.title));
    await tapClear(tester, find.text(open.title));
    await pumpUntil(tester, find.byKey(ValueKey('slot-${open.slotId}')));
    expect(find.text('2 seats left'), findsWidgets); // the badge, the topic and (wide) the booking panel
    await tapClear(tester, find.byKey(const ValueKey('session-book')));
    await pumpUntil(tester, find.byKey(const ValueKey('checkout-pay')));
    await tapClear(tester, find.byKey(const ValueKey('checkout-pay')));
    await pumpUntil(tester, find.text('You’re booked!'));
    expect(balance(await api.get('/me')), afterTopup - 40);
    final booking = (await api.get('/bookings', query: {'when': 'upcoming', 'limit': 50}))
        .objs('items')
        .firstWhere((b) => b.obj('slot').str('id') == open.slotId);
    final bookingKey = ValueKey('booking-${booking.str('id')}');

    // Message Liza from My Bookings; her reply arrives live.
    await tapClear(tester, find.text('See my bookings'));
    await pumpUntil(tester, find.byKey(bookingKey));
    await tapClear(tester, find.descendant(of: find.byKey(bookingKey), matching: find.text('Message')));
    await pumpUntil(tester, find.byKey(const ValueKey('chat-input')));
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Hi Liza! See you in the call.');
    await tapClear(tester, find.byKey(const ValueKey('chat-send')));
    await pumpUntil(tester, find.text('Hi Liza! See you in the call.'));

    final chat = (await liza.post('/conversations', body: {'type': 'direct', 'userId': await myId(api)})).obj('conversation');
    final inbox = (await liza.get('/conversations/${chat.str('id')}/messages')).objs('items');
    expect(inbox.any((m) => m.optStr('body') == 'Hi Liza! See you in the call.'), isTrue);
    await liza.post('/conversations/${chat.str('id')}/messages', body: {'clientId': 'e2e-${DateTime.now().microsecondsSinceEpoch}', 'body': 'See you there!'});
    await pumpUntil(tester, find.text('See you there!'));

    // Liza goes live: Join appears on the booking and opens the video call.
    await liza.post('/slots/${open.slotId}/live/start');
    await tapClear(tester, find.byKey(const ValueKey('nav-bookings')));
    final join = find.byKey(ValueKey('join-${booking.str('id')}'));
    await pumpUntil(tester, join);
    await tapClear(tester, join);
    await pumpUntil(tester, find.byKey(const ValueKey('call-leave')), timeout: const Duration(seconds: 60));
    expect(find.byKey(const ValueKey('call-hand')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-end')), findsNothing, reason: 'only the tutor can end the session');
    await tapClear(tester, find.byKey(const ValueKey('call-hand')));
    await pumpFor(tester, const Duration(seconds: 1));

    // Ana leaves; Liza ends the session and the booking is done.
    await tapClear(tester, find.byKey(const ValueKey('call-leave')));
    await pumpUntil(tester, find.byKey(bookingKey));
    await liza.post('/slots/${open.slotId}/live/end');
    final done = (await api.get('/bookings/${booking.str('id')}')).obj('booking');
    expect(done.str('status'), 'completed');
  });
}
