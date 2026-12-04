import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive_admin/app/admin_app.dart';

void main() {
  testWidgets('the admin shell lists all 13 pages and switches between them', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: AdminApp()));

    for (final page in AdminPage.values) {
      expect(find.text(page.label), findsWidgets);
    }
    expect(AdminPage.values, hasLength(13));

    await tester.tap(find.text('Cash-outs'));
    await tester.pumpAndSettle();
    expect(find.text('Cash-outs'), findsNWidgets(2)); // sidebar item + page title
  });
}
