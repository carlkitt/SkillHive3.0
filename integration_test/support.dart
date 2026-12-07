// Shared by the end-to-end tests: start the app against the real server, wait for things, and
// play the other person (a tutor or a learner) through the API.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillhive/app/app.dart';
import 'package:skillhive/app/config.dart';
import 'package:skillhive/app/platform.dart';
import 'package:skillhive/app/session.dart';
import 'package:skillhive/app/settings.dart';
import 'package:skillhive_core/skillhive_core.dart';

const password = 'honeybee123';

/// A word no other session has, so search finds just ours.
String uniqueWord(String prefix) => '$prefix${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';

/// The app, signed out, with its session kept in memory (nothing is written to this PC).
Future<HiveApi> startApp(WidgetTester tester, {UrlOpener? openUrl}) async {
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final api = HiveApi(serverUrl: AppConfig.apiUrl, tokenStore: MemoryTokenStore());
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        apiProvider.overrideWithValue(api),
        preferencesProvider.overrideWithValue(preferences),
        if (openUrl != null) urlOpenerProvider.overrideWithValue(openUrl),
      ],
      child: const SkillHiveApp(),
    ),
  );
  return api;
}

/// Every snack bar shown so far (errors flash by in one), for failure messages.
final snacksSeen = <String>{};

String _text(Text t) => t.data ?? t.textSpan?.toPlainText() ?? '';

Future<void> pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    for (final t in tester.widgetList<Text>(find.descendant(of: find.byType(SnackBar), matching: find.byType(Text)))) {
      snacksSeen.add(_text(t));
    }
    if (finder.evaluate().isNotEmpty) return;
  }
  // What the screen shows instead, to tell a wrong page from a slow one.
  final texts = [for (final t in tester.widgetList<Text>(find.byType(Text))) _text(t)];
  throw TestFailure(
    'Timed out waiting for $finder\nOn screen: ${texts.where((t) => t.isNotEmpty).take(40).join(' | ')}\n'
    'Snack bars so far: ${snacksSeen.join(' | ')}',
  );
}

/// Lets the screen catch up (spinners never settle, so no pumpAndSettle).
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> logIn(WidgetTester tester, String username) async {
  await pumpUntil(tester, find.byKey(const ValueKey('login-username')));
  await tester.enterText(find.byKey(const ValueKey('login-username')), username);
  await tester.enterText(find.byKey(const ValueKey('login-password')), password);
  await tapClear(tester, find.byKey(const ValueKey('login-submit')));
}

/// Someone else on the server, through the API.
Future<HiveApi> signIn(String username) async {
  final api = HiveApi(serverUrl: AppConfig.apiUrl, tokenStore: MemoryTokenStore());
  await api.login(username, password);
  return api;
}

Future<String> myId(HiveApi api) async => (await api.get('/me')).obj('user').str('id');

typedef OpenSlot = ({String sessionId, String slotId, String title});

/// The tutor opens a new online session with one slot starting in [inMinutes] (going live opens
/// 15 minutes before the start, so it can go live right away).
Future<OpenSlot> openSlotSoon(HiveApi tutor, {required String categorySlug, required String word, int inMinutes = 10}) async {
  final categories = (await tutor.get('/categories')).objs('categories');
  final category = categories.firstWhere((c) => c.str('slug') == categorySlug);
  final title = 'End-to-end check $word';
  final session = (await tutor.post(
    '/tutor/sessions',
    body: {
      'categoryId': category.str('id'),
      'title': title,
      'description': 'A short check of booking, HiveChat and the live call, run by the integration tests.',
      'skills': ['Testing'],
      'priceHoney': 40,
    },
  )).obj('session');
  final start = DateTime.now().toUtc().add(Duration(minutes: inMinutes));
  final slots = (await tutor.post(
    '/tutor/sessions/${session.str('id')}/slots',
    body: {
      'slots': [
        {'startsAt': start.toIso8601String(), 'endsAt': start.add(const Duration(minutes: 30)).toIso8601String(), 'mode': 'online', 'capacity': 2},
      ],
    },
  )).objs('slots');
  return (sessionId: session.str('id'), slotId: slots.single.str('id'), title: title);
}

/// What tapping Authorize on the (test) GCash page does: the dev server's fake checkout marks
/// the payment paid and redirects back to SkillHive.
Future<void> authorizeTestGcash(Uri checkout) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(checkout.replace(path: '${checkout.path}/authorize'));
    req.followRedirects = false;
    final res = await req.close();
    await res.drain<void>();
    if (res.statusCode != 303) throw StateError('The test checkout said ${res.statusCode}. Start the server with --fake-gcash.');
  } finally {
    client.close();
  }
}

/// Taps like a person would: once the button is enabled (it may wait for something still
/// loading) and no snack bar covers the screen (live events show one for a few seconds at the
/// bottom of the window), scrolled into view if it's cut off.
Future<void> tapClear(WidgetTester tester, Finder finder) async {
  final disabled = find.descendant(
    of: finder,
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton && !w.enabled),
    matchRoot: true,
  );
  final end = DateTime.now().add(const Duration(seconds: 15));
  while ((find.byType(SnackBar).evaluate().isNotEmpty || disabled.evaluate().isNotEmpty) && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (disabled.evaluate().isNotEmpty) throw TestFailure('$finder stayed disabled');
  // Scroll only if it's cut off, and only as far as needed (ensureVisible would move it to the
  // top, scrolling the rest of a lazy list out of the tree).
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  final rect = tester.getRect(finder);
  if (rect.bottom > screen.height || rect.top < 0) {
    await Scrollable.ensureVisible(
      tester.element(finder),
      alignmentPolicy: rect.top < 0 ? ScrollPositionAlignmentPolicy.keepVisibleAtStart : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.tap(finder);
}
