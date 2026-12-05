// The Phase 9 exit check, end to end against a real server:
//   a tutor asks for a cash-out on Saturday → the admin app pops it up (and shows a Windows
//   toast) → on Sunday the admin marks it paid → the tutor is notified.
//
// Start the throwaway server first (in-memory database, demo data, clock on Saturday):
//   cd backend
//   npm run dev:memory -- --saturday --port 4100 --admin-port 4101 --control-port 4199
// then:
//   cd admin_app
//   flutter test integration_test -d windows --dart-define=API_URL=http://127.0.0.1:4101

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skillhive_admin/app/admin_app.dart';
import 'package:skillhive_admin/app/config.dart';
import 'package:skillhive_admin/app/live_events.dart';
import 'package:skillhive_admin/app/session.dart';
import 'package:skillhive_core/skillhive_core.dart';

const publicUrl = String.fromEnvironment('PUBLIC_API_URL', defaultValue: 'http://127.0.0.1:4100');
const clockUrl = String.fromEnvironment('CLOCK_URL', defaultValue: 'http://127.0.0.1:4199/clock');
const password = 'honeybee123';

/// Shows real Windows toasts and remembers them, so the test can check one was raised.
class RecordingToasts implements DesktopToasts {
  RecordingToasts(this.inner);

  final DesktopToasts inner;
  final shown = <String>[];

  @override
  Future<void> show(String title, String body, {void Function()? onClick}) {
    shown.add(title);
    return inner.show(title, body, onClick: onClick);
  }
}

Future<void> pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Future<Map<String, dynamic>> clock([Map<String, Object?>? move]) async {
  final client = HttpClient();
  try {
    final req = move == null ? await client.getUrl(Uri.parse(clockUrl)) : await client.postUrl(Uri.parse(clockUrl));
    if (move != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(move));
    }
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw StateError('Clock control said ${res.statusCode}: $body');
    return (jsonDecode(body) as Map).cast<String, dynamic>();
  } finally {
    client.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Sunday walk-through: tutor requests, admin is told, marks it paid, tutor is notified', (tester) async {
    final toasts = RecordingToasts(await WindowsToasts.create());
    final adminApi = HiveApi(serverUrl: AdminConfig.apiUrl, tokenStore: MemoryTokenStore());
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [apiProvider.overrideWithValue(adminApi), desktopToastsProvider.overrideWithValue(toasts)],
        child: const AdminApp(),
      ),
    );

    // The admin signs in and the live connection comes up.
    await pumpUntil(tester, find.byKey(const ValueKey('login-username')));
    await tester.enterText(find.byKey(const ValueKey('login-username')), 'admin');
    await tester.enterText(find.byKey(const ValueKey('login-password')), password);
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await pumpUntil(tester, find.text('Needs attention'));
    await pumpUntil(tester, find.text('Live'));

    // Saturday: Jorge asks for 100 Honey from the student app's side of the server.
    final tutor = HiveApi(serverUrl: publicUrl, tokenStore: MemoryTokenStore());
    await tutor.login('jorge.mirano', password);
    final request = (await tutor.post('/cashouts', body: {'honey': 100})).obj('cashout');
    final payoutDate = request.str('payoutDate');
    expect(request.str('status'), 'requested');

    // The admin app pops it up at once, with a Windows toast.
    await pumpUntil(tester, find.text('New cash-out request'));
    expect(find.textContaining('Jorge Mirano asked for'), findsOneWidget);
    expect(toasts.shown, contains('New cash-out request'));

    // Sunday 09:00 Manila on the server: the request is now due.
    final serverNow = DateTime.parse((await clock())['now'] as String);
    final sunday = DateTime.parse('${payoutDate}T09:00:00+08:00');
    await clock({'advanceMinutes': sunday.difference(serverNow).inMinutes + 1});

    await tester.tap(find.byKey(const ValueKey('nav-cashOuts')));
    await pumpUntil(tester, find.text('0900 000 0587'));
    await tester.tap(find.text('0900 000 0587'));
    await pumpUntil(tester, find.byKey(const ValueKey('cashout-mark-paid')));
    await tester.tap(find.byKey(const ValueKey('cashout-mark-paid')));
    await pumpUntil(tester, find.byKey(const ValueKey('markpaid-reference')));
    await tester.enterText(find.byKey(const ValueKey('markpaid-reference')), 'GC-SUNDAY-0001');
    await tester.tap(find.byKey(const ValueKey('markpaid-submit')));
    await pumpUntil(tester, find.text('Marked paid. Jorge Mirano was notified.'));

    // Jorge sees the payout in his notifications and his cash-out list.
    final notes = (await tutor.get('/notifications')).objs('items');
    expect(notes.any((n) => n.str('type') == 'cashout.paid'), isTrue, reason: 'Jorge was told the cash-out was sent');
    final mine = (await tutor.get('/cashouts')).objs('items').firstWhere((c) => c.str('id') == request.str('id'));
    expect(mine.str('status'), 'paid');
    expect(mine.str('gcashReference'), 'GC-SUNDAY-0001');
  });
}
