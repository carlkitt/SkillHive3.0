import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive_admin/app/admin_pages.dart';
import 'package:skillhive_admin/app/files.dart';

import 'support/fakes.dart';

Finder badge(AdminPage page, String count) => find.descendant(of: find.byKey(ValueKey('badge-${page.name}')), matching: find.text(count));

void main() {
  testWidgets('signing in opens the dashboard with red counts in the sidebar', (tester) async {
    final h = Harness(FakeServer(baseRoutes()));
    await h.pump(tester);

    expect(find.text('Sign in with your admin account.'), findsOneWidget);
    // The server's address is private: it never appears on screen.
    expect(find.textContaining('admin.test'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('login-username')), 'admin');
    await tester.enterText(find.byKey(const ValueKey('login-password')), 'wrong');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Wrong username or password.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('login-password')), 'honeybee123');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Needs attention'), findsOneWidget);
    for (final page in AdminPage.values) {
      expect(find.byKey(ValueKey('nav-${page.name}')), findsOneWidget);
    }
    expect(badge(AdminPage.registrations, '3'), findsOneWidget);
    expect(badge(AdminPage.tutorApplications, '1'), findsOneWidget);
    expect(badge(AdminPage.cashOuts, '1'), findsOneWidget);
    expect(badge(AdminPage.supportInbox, '2'), findsOneWidget);
    expect(find.text('Cash-outs to pay'), findsOneWidget);
    expect(h.store.read(), completion(isNotNull));
  });

  testWidgets('a student account cannot sign in to the admin app', (tester) async {
    final routes = baseRoutes()
      ..addAll({
        'POST /auth/login': (_) => {
          ...tokens('learner'),
          'user': {...adminUser, 'username': 'ana.lopez', 'roles': ['learner']},
        },
      });
    final h = Harness(FakeServer(routes));
    await h.pump(tester);

    await tester.enterText(find.byKey(const ValueKey('login-username')), 'ana.lopez');
    await tester.enterText(find.byKey(const ValueKey('login-password')), 'honeybee123');
    await tester.tap(find.byKey(const ValueKey('login-submit')));
    await tester.pumpAndSettle();

    expect(find.text('This account is not an admin account.'), findsOneWidget);
    expect(await h.store.read(), isNull);
  });

  testWidgets('a new cash-out request pops up in the app and as a Windows toast, and opens Cash-outs', (tester) async {
    final routes = baseRoutes()
      ..addAll({
        'GET /admin/cashouts': (_) => {'items': [cashout()], 'page': 1, 'hasMore': false, 'total': 1},
        'GET /admin/cashouts/summary': (_) => dashboard['cashouts'],
      });
    final h = Harness(FakeServer(routes), signedIn: true);
    await h.pump(tester);
    expect(find.text('Needs attention'), findsOneWidget);

    h.connection.emit('cashout:new', {'cashout': cashout()});
    await tester.pumpAndSettle();

    expect(find.text('New cash-out request'), findsOneWidget);
    expect(find.text('Maria Santos asked for ₱250.00 (500 Honey), paid Sun, Dec 6.'), findsOneWidget);
    expect(h.toasts.shown, [('New cash-out request', 'Maria Santos asked for ₱250.00 (500 Honey), paid Sun, Dec 6.')]);
    // The red counts were re-read.
    expect(h.server.requests.where((r) => r.path == '/admin/dashboard').length, greaterThanOrEqualTo(2));

    await tester.tap(find.text('New cash-out request'));
    await tester.pumpAndSettle();
    expect(find.text('Requests are paid by GCash on Sundays. Mark each one paid with its GCash reference.'), findsOneWidget);
    expect(find.text('New cash-out request'), findsNothing);
    expect(find.text('0900 000 0142'), findsOneWidget);
  });

  testWidgets('marking a cash-out paid sends the GCash reference and receipt as one form', (tester) async {
    var paid = false;
    final routes = baseRoutes()
      ..addAll({
        'GET /admin/cashouts': (_) => {'items': [cashout(status: paid ? 'paid' : 'requested')], 'page': 1, 'hasMore': false, 'total': 1},
        'GET /admin/cashouts/summary': (_) => dashboard['cashouts'],
        'GET /admin/cashouts/c1': (_) => {'cashout': cashout(status: paid ? 'paid' : 'requested')},
        'POST /admin/cashouts/c1/mark-paid': (r) {
          if (!(r.body ?? '').contains('GC-123456')) return apiError(400, 'validation_failed', 'Check the form.');
          paid = true;
          return {'cashout': cashout(status: 'paid')};
        },
      });
    final h = Harness(FakeServer(routes), signedIn: true);
    h.files.next = PickedFile('receipt.png', Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]));
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('nav-cashOuts')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0900 000 0142'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('cashout-mark-paid')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('markpaid-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Enter the GCash reference number.'), findsOneWidget); // checked before sending

    await tester.enterText(find.byKey(const ValueKey('markpaid-reference')), 'GC-123456');
    await tester.tap(find.byKey(const ValueKey('markpaid-receipt')));
    await tester.pumpAndSettle();
    expect(find.text('receipt.png'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('markpaid-submit')));
    await tester.pumpAndSettle();

    final sent = h.server.last('POST', '/admin/cashouts/c1/mark-paid');
    expect(sent.contentType, startsWith('multipart/form-data'));
    expect(sent.body, contains('name="gcashReference"'));
    expect(sent.body, contains('GC-123456'));
    expect(sent.body, contains('name="receipt"; filename="receipt.png"'));
    expect(find.text('Marked paid. Maria Santos was notified.'), findsOneWidget);
    expect(find.text('GC-123456'), findsOneWidget); // the detail now shows the paid view
    expect(find.byKey(const ValueKey('cashout-mark-paid')), findsNothing);
  });
}
