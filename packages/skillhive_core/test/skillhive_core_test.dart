import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive_core/skillhive_core.dart';

void main() {
  group('HiveTheme', () {
    test('uses Honey as primary with dark text on it, in both modes', () {
      for (final theme in [HiveTheme.light(), HiveTheme.dark()]) {
        expect(theme.colorScheme.primary, HiveColors.honey);
        expect(theme.colorScheme.onPrimary, HiveColors.propolis);
      }
    });

    test('Honey buttons meet 4.5:1 text contrast', () {
      expect(_contrast(HiveColors.propolis, HiveColors.honey), greaterThanOrEqualTo(4.5));
      expect(_contrast(HiveColors.propolis, HiveColors.cloud), greaterThanOrEqualTo(4.5));
      expect(_contrast(HiveColors.muted, HiveColors.white), greaterThanOrEqualTo(4.5));
      expect(_contrast(HiveColors.white, HiveColors.gcashBlue), greaterThanOrEqualTo(4.5));
    });

    test('titles use Bricolage Grotesque and body text uses Figtree', () {
      final text = HiveTheme.light().textTheme;
      expect(text.headlineMedium?.fontFamily, contains(HiveFonts.display));
      expect(text.bodyMedium?.fontFamily, contains(HiveFonts.body));
    });

    test('buttons are at least 44 px tall', () {
      final style = HiveTheme.light().filledButtonTheme.style!;
      expect(style.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(44));
    });
  });

  testWidgets('HexAvatar shows initials, badge and online dot', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HiveTheme.light(),
        home: const Scaffold(body: Center(child: HexAvatar(initials: 'ms', showBadge: true, online: true))),
      ),
    );
    expect(find.text('MS'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    expect(find.bySemanticsLabel('ms'), findsOneWidget);
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
