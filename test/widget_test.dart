import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/widgets/hive_glow.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('a learner signs in and lands on Home with their Honey and the honeycomb', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'POST /auth/login': (r) => r.json['password'] == 'honeybee123'
          ? {...tokens('a1'), 'user': me()}
          : apiError(401, 'invalid_credentials', 'Wrong username or password.'),
    });
    final h = Harness(server);
    await h.pump(tester);

    await tester.enterText(find.byKey(const ValueKey('login-username')), 'maria.santos');
    await tester.enterText(find.byKey(const ValueKey('login-password')), 'wrong');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await settle(tester);
    expect(find.text('Wrong username or password.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('login-password')), 'honeybee123');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await settle(tester);

    expect(find.text('Welcome back to the hive, Maria'), findsOneWidget);
    expect(find.text('300'), findsOneWidget); // the Honey balance chip
    expect(find.text('Programming'), findsOneWidget);
    expect(find.text('Jorge Mirano'), findsOneWidget);
    expect(tester.widget<HexLevelBadge>(find.byType(HexLevelBadge)).level, 2);
  });

  testWidgets('a guest can browse, and is asked to log in for anything personal', (tester) async {
    final server = FakeServer(baseRoutes());
    final h = Harness(server);
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('login-guest')));
    await settle(tester);
    expect(find.text('Find a tutor from your school'), findsOneWidget);
    expect(find.text('Programming'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-bookings')));
    await settle(tester);
    expect(find.text('Log in to continue'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('require-login')));
    await settle(tester);
    expect(find.byKey(const ValueKey('login-username')), findsOneWidget);
  });

  testWidgets('checkout: Catch the Skill! → Pay 85 Honey → You’re booked!', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /categories/c1/sessions': (_) => {
        'category': {'id': 'c1', 'name': 'Programming', 'icon': 'code', 'color': '#F7A21B'},
        ...page([sessionCard()]),
      },
      'GET /sessions/ses1': (_) => {
        'session': {...sessionCard(), 'description': 'Loops, functions and your first program.', 'tutor': person(id: 't1', name: 'Jorge Mirano', roles: const ['learner', 'tutor'])},
      },
      'GET /sessions/ses1/slots': (_) => {'slots': [slot()]},
      'GET /sessions/ses1/reviews': (_) => {...page(const []), 'ratingAvg': 4.5, 'ratingCount': 4},
      'GET /bookings/quote': (_) => quote(),
      'POST /bookings': (_) => (status: 201, body: {'booking': booking(), 'wallet': {'balance': 215, 'cashable': 0, 'cashoutHeld': 0}}),
      'GET /bookings/b1': (_) => {'booking': booking()},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    await tester.tap(find.text('Programming'));
    await settle(tester);
    await tester.tap(find.text('Python basics'));
    await settle(tester);

    expect(find.text('3 seats left'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('session-book')));
    await settle(tester);

    expect(find.text('Pay 85 Honey'), findsOneWidget);
    expect(find.text('215 Honey'), findsOneWidget); // balance after
    await tester.tap(find.byKey(const ValueKey('checkout-pay')));
    await settle(tester);

    final sent = server.last('POST', '/bookings').json;
    expect(sent['slotId'], 's1');
    expect(sent['expectedPaidHoney'], 85);
    expect(find.text('You’re booked!'), findsOneWidget);
  });

  testWidgets('HiveCart pays only what can be booked, all at once', (tester) async {
    Map<String, dynamic> item(String id, {Map<String, dynamic>? problem}) => {
      'id': id,
      'slot': slot(id: 's-$id'),
      'session': {'id': 'ses1', 'title': 'Python basics'},
      'tutor': person(id: 't1', name: 'Jorge Mirano', roles: const ['learner', 'tutor']),
      'voucher': null,
      'priceHoney': 85,
      'discountHoney': 0,
      'paidHoney': 85,
      'problem': problem,
    };
    final server = FakeServer({
      ...baseRoutes(),
      'GET /cart': (_) => {
        'cart': {
          'items': [item('ci1'), item('ci2', problem: {'code': 'slot_full', 'message': 'This time is full.'})],
          'payableTotalHoney': 85,
          'balance': 300,
          'shortBy': 0,
        },
      },
      'POST /cart/checkout': (_) => {'bookings': [booking()], 'wallet': {'balance': 215, 'cashable': 0, 'cashoutHeld': 0}},
      'GET /bookings/b1': (_) => {'booking': booking()},
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester);

    await tester.tap(find.byTooltip('HiveCart'));
    await settle(tester);
    expect(find.text('Total (1 of 2)'), findsOneWidget);
    expect(find.text('This time is full. It’s left out of the total.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cart-pay')));
    await settle(tester);

    final sent = server.last('POST', '/cart/checkout').json;
    expect(sent['itemIds'], ['ci1']);
    expect(sent['expectedTotalHoney'], 85);
    expect(find.text('You’re booked!'), findsOneWidget);
  });

  testWidgets('top-up: pick ₱200 → GCash opens → Honey added when GCash confirms', (tester) async {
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

    await tester.tap(find.byKey(const ValueKey('home-balance')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('pack-200')));
    await settle(tester, 5);
    expect(find.text('Pay ₱200.00 with GCash'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('topup-pay')));
    await settle(tester);

    expect(server.last('POST', '/wallet/topups').json['pesos'], 200);
    expect(h.opened.single.toString(), 'https://gcash.test/checkout/pi_1');
    // The wallet waits for GCash itself, asking every few seconds.
    expect(find.text('Waiting for GCash…'), findsOneWidget);
    expect(find.byKey(const ValueKey('topup-pay')), findsNothing);

    // The next check (4 s after Pay) finds it paid; the news shows for 2.6 s.
    status = 'honey_added';
    server.routes['GET /me'] = (_) => {'user': me(balance: 490)};
    await tester.pump(const Duration(seconds: 3));
    await settle(tester, 5);
    expect(find.text('+190 Honey added'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('wallet-balance'))).data, '490');

    // Then Pay again.
    await settle(tester, 60);
    expect(find.byKey(const ValueKey('topup-pay')), findsOneWidget);
  });

  testWidgets('chat: sending carries a clientId; a message from the socket appears', (tester) async {
    final server = FakeServer({
      ...baseRoutes(),
      'GET /conversations': (_) => {
        'conversations': [
          {'id': 'cv1', 'type': 'direct', 'with': person(id: 't1', name: 'Jorge Mirano'), 'title': 'Jorge Mirano', 'online': true, 'unread': 0, 'lastMessage': null},
        ],
      },
      'GET /conversations/cv1/messages': (_) => {'items': <Object>[], 'hasMore': false},
      'POST /conversations/cv1/read': (_) => {'unread': 0, 'readAt': DateTime.now().toUtc().toIso8601String()},
      'POST /conversations/cv1/messages': (r) => (
        status: 201,
        body: {
          'message': {
            'id': 'm1',
            'conversationId': 'cv1',
            'senderId': 'u1',
            'fromSupport': false,
            'kind': 'text',
            'body': r.json['body'],
            'clientId': r.json['clientId'],
            'readBy': <String>[],
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          },
        },
      ),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);

    await tester.tap(find.byKey(const ValueKey('nav-chat')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('conversation-cv1')));
    await settle(tester);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Hi! Is Saturday OK?');
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await settle(tester);
    final sent = server.last('POST', '/conversations/cv1/messages').json;
    expect(sent['body'], 'Hi! Is Saturday OK?');
    expect((sent['clientId'] as String).isNotEmpty, isTrue);
    expect(find.text('Hi! Is Saturday OK?'), findsOneWidget);

    h.connection.push('typing', {'conversationId': 'cv1', 'userId': 't1'});
    await settle(tester, 3);
    expect(find.text('typing…'), findsOneWidget);

    h.connection.push('message:new', {
      'conversationId': 'cv1',
      'message': {
        'id': 'm2',
        'conversationId': 'cv1',
        'senderId': 't1',
        'fromSupport': false,
        'kind': 'text',
        'body': 'Saturday works!',
        'clientId': 'x',
        'readBy': <String>[],
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      },
    });
    await settle(tester);
    expect(find.text('Saturday works!'), findsOneWidget);
  });

  testWidgets('a tutor lands on Your hive and cashes out the maximum', (tester) async {
    final server = FakeServer({
      ...baseRoutes(tutor: true, balance: 400, cashable: 250),
      'GET /tutor/summary': (_) => {
        'wallet': {'balance': 400, 'cashable': 250, 'cashoutHeld': 0},
        'incomingHoney': 85,
        'nextPayout': null,
        'pendingCashouts': {'count': 0, 'honey': 0},
        'cashout': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06', 'canRequest': true},
      },
      'GET /tutor/slots': (_) => page([
        {...slot(), 'bookedCount': 2, 'session': {'id': 'ses1', 'title': 'Python basics', 'priceHoney': 85}},
      ]),
      'GET /tutor/sessions': (_) => {'sessions': <Object>[]},
      'GET /cashouts/account': (_) => {
        'gcash': {'number': '09000000587', 'name': 'Jorge Mirano'},
        'rules': {'minHoney': 100, 'pesosPerHoney': 1, 'saturdayCutoff': '23:59', 'payoutDateIfRequestedNow': '2026-12-06'},
      },
      'GET /cashouts': (_) => page(const []),
      'POST /cashouts': (r) => (
        status: 201,
        body: {
          'cashout': {
            'id': 'co1',
            'honey': r.json['honey'],
            'pesos': r.json['honey'],
            'gcash': {'number': '09000000587', 'name': 'Jorge Mirano'},
            'payoutDate': '2026-12-06',
            'status': 'requested',
            'hasReceipt': false,
            'receiptUrl': null,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          },
        },
      ),
    });
    final h = Harness(server, signedIn: true);
    await h.pump(tester, wide: true);

    expect(find.text('Ready to cash out'), findsOneWidget);
    expect(find.byKey(const ValueKey('hive-go-live')), findsOneWidget);
    expect(find.text('2/5 booked'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('hive-cashout')));
    await settle(tester);
    expect(find.text('0900 000 0587'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cashout-max')));
    await settle(tester, 5);
    expect(find.text('You get ₱250.00 in GCash'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cashout-submit')));
    await settle(tester);
    expect(server.last('POST', '/cashouts').json['honey'], 250);
  });
}
