import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/app/app.dart';

void main() {
  testWidgets('the set-up check screen renders the brand and building blocks', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SkillHiveApp()));

    expect(find.text('SkillHive'), findsOneWidget);
    expect(find.text('Pay 85 Honey'), findsOneWidget);
    expect(find.text('Pay ₱500.00 with GCash'), findsOneWidget);
    expect(find.text('MS'), findsOneWidget);
  });
}
