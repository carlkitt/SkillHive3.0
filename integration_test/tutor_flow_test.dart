// The Phase 10 exit check, tutor side, end to end against a real server:
//   a tutor goes live from "Your hive", ends the session (and is paid for the booking), then
//   cashes out to GCash. Miguel (a learner) is played through the API: he books the slot.
//
// Start the throwaway server first (see learner_flow_test.dart):
//   cd backend
//   npm run dev:memory -- --fake-gcash --livekit --host-name 127.0.0.1 --port 4100 --admin-port 4101
// then, in the repository root:
//   flutter test integration_test/tutor_flow_test.dart -d windows --dart-define=API_URL=http://127.0.0.1:4100
// Restart the server before running it again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  WidgetController.hitTestWarningShouldBeFatal = true; // a tap that would miss fails the test

  testWidgets('a tutor goes live, ends the session and cashes out', (tester) async {
    final jorge = await signIn('jorge.mirano');
    final open = await openSlotSoon(jorge, categorySlug: 'programming', word: uniqueWord('Teach'));
    final miguel = await signIn('miguel.bautista');
    final quote = await miguel.get('/bookings/quote', query: {'slotId': open.slotId});
    final booking = (await miguel.post('/bookings', body: {'slotId': open.slotId, 'expectedPaidHoney': quote.integer('paidHoney')})).obj('booking');

    final api = await startApp(tester);
    await logIn(tester, 'jorge.mirano');

    // Your hive shows the slot as next up, booked by Miguel.
    await pumpUntil(tester, find.byKey(const ValueKey('hive-go-live')));
    expect(find.text(open.title), findsWidgets);
    expect(find.text('1/2 booked'), findsOneWidget);
    final cashableBefore = (await api.get('/tutor/summary')).obj('wallet').integer('cashable');

    // Go live: the call opens with the tutor's controls (screen share on Windows).
    await tapClear(tester, find.byKey(const ValueKey('hive-go-live')));
    await pumpUntil(tester, find.byKey(const ValueKey('call-end')), timeout: const Duration(seconds: 60));
    expect(find.byKey(const ValueKey('call-share')), findsOneWidget);
    final live = (await miguel.get('/bookings/${booking.str('id')}')).obj('booking');
    expect(live.obj('slot').str('status'), 'live');

    // End: the booking completes and its Honey is Jorge's to cash out.
    await tapClear(tester, find.byKey(const ValueKey('call-end')));
    await pumpUntil(tester, find.text('End session'));
    await tapClear(tester, find.text('End session'));
    await pumpUntil(tester, find.byKey(const ValueKey('call-close')));
    expect((await miguel.get('/bookings/${booking.str('id')}')).obj('booking').str('status'), 'completed');
    final cashable = (await api.get('/tutor/summary')).obj('wallet').integer('cashable');
    expect(cashable, greaterThan(cashableBefore));

    // Cash out everything to his GCash.
    await tapClear(tester, find.byKey(const ValueKey('call-close')));
    await pumpUntil(tester, find.byKey(const ValueKey('hive-cashout')));
    await tapClear(tester, find.byKey(const ValueKey('hive-cashout')));
    await pumpUntil(tester, find.text('0900 000 0587'));
    await tapClear(tester, find.byKey(const ValueKey('cashout-max')));
    await pumpUntil(tester, find.text('You get ₱$cashable.00 in GCash'));
    await tapClear(tester, find.byKey(const ValueKey('cashout-submit')));
    await pumpUntil(tester, find.textContaining('Requested!'));
    final latest = (await api.get('/cashouts')).objs('items').first;
    expect(latest.integer('honey'), cashable);
    expect(latest.str('status'), 'requested');
    expect((await api.get('/tutor/summary')).obj('wallet').integer('cashable'), 0);
  });
}
