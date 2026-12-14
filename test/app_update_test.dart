import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show Headers, ResponseBody;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/app/app.dart';
import 'package:skillhive/app/router.dart';
import 'package:skillhive/app/updates.dart';
import 'package:skillhive/models/app_update.dart';

import 'support/fakes.dart';

// ---------------------------------------------------------------------------------------------
// A published build: its bytes, and the release the server describes it with.

final buildBytes = Uint8List.fromList(utf8.encode('SkillHive 2.1.0, a build for the tests'));

/// Where the release below says to fetch it, resolved against the test server's address.
const downloadUrl = 'http://skillhive.test:4000/api/v1/updates/r1/file';

Map<String, dynamic> release({String version = '2.1.0', int? build = 3, String platform = 'android', List<Object?>? changes}) => {
  'id': 'r1',
  'platform': platform,
  'version': version,
  'build': build,
  'file': platform == 'android' ? 'SkillHive-$version.apk' : 'SkillHive-Setup-$version.exe',
  'url': '/api/v1/updates/r1/file',
  'sha256': sha256.convert(buildBytes).toString(),
  'size': buildBytes.length,
  'notes': 'Faster HiveChat and a fix for top-ups.',
  'changes':
      changes ??
      [
        {'kind': 'feature', 'area': 'HiveChat', 'summary': 'Photos open full screen.'},
        {'kind': 'feature', 'area': 'Wallet', 'summary': 'Top-up history shows the GCash reference.'},
        {'kind': 'fix', 'area': 'Wallet', 'summary': 'A top-up no longer shows twice.'},
        {'kind': 'change', 'area': null, 'summary': 'Buttons are easier to tap.'},
      ],
  'publishedAt': '2026-12-07T07:00:00.000Z',
};

/// A signed-in app whose server offers [latest] and serves [file] (the real build unless a test
/// hands in other bytes).
Map<String, FakeRoute> updateRoutes({Map<String, dynamic>? latest, Uint8List? file}) => {
  ...baseRoutes(),
  'GET /updates/latest': (_) => {'latest': latest},
  'GET $downloadUrl': (_) => file ?? buildBytes,
};

void goTo(WidgetTester tester, String path) =>
    ProviderScope.containerOf(tester.element(find.byType(SkillHiveApp)), listen: false).read(routerProvider).go(path);

Finder onCard(Finder finder) => find.descendant(of: find.byKey(const ValueKey('update-card')), matching: finder);

String textOf(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  group('AppVersion', () {
    test('reads pubspec versions, with the build after the plus or on its own', () {
      expect(AppVersion.tryParse('2.0.1'), const AppVersion(2, 0, 1));
      expect(AppVersion.tryParse('2.0.1+3'), const AppVersion(2, 0, 1, build: 3));
      expect(AppVersion.tryParse('2.0.1', build: '7'), const AppVersion(2, 0, 1, build: 7));
      expect(AppVersion.tryParse('2.0.1', build: ''), const AppVersion(2, 0, 1));
      for (final unreadable in [null, '', '2.0', 'v2.0.1', '2.0.1-beta', '2.0.1.4']) {
        expect(AppVersion.tryParse(unreadable), isNull, reason: '$unreadable');
      }
    });

    test('compares numbers as numbers, and builds only when both sides know theirs', () {
      AppVersion v(String text) => AppVersion.tryParse(text)!;
      expect(v('2.0.1').isNewerThan(v('2.0.0')), isTrue);
      expect(v('2.1.0').isNewerThan(v('2.0.9')), isTrue);
      expect(v('10.0.0').isNewerThan(v('9.9.9')), isTrue);
      expect(v('2.0.0+2').isNewerThan(v('2.0.0+1')), isTrue);
      expect(v('2.0.0+1').isNewerThan(v('2.0.0+2')), isFalse);
      expect(v('2.0.0+9').isNewerThan(v('2.0.0')), isFalse);
      expect(v('2.0.0').isNewerThan(v('2.0.0+9')), isFalse);
      expect(v('2.0.0').isNewerThan(v('2.0.0')), isFalse);
    });

    test('is said by its three numbers, and with its build only beside a build of the same version', () {
      const installed = AppVersion(2, 0, 0, build: 1);
      const rebuilt = AppVersion(2, 0, 0, build: 2);
      const next = AppVersion(2, 1, 0, build: 3);
      expect(next.label, '2.1.0');
      expect(next.toString(), '2.1.0+3');
      expect(next.labelBeside(installed), '2.1.0');
      expect(rebuilt.labelBeside(installed), '2.0.0+2');
      expect(rebuilt.labelBeside(null), '2.0.0');
    });
  });

  group('AppUpdate', () {
    test('reads the release the server publishes', () {
      final update = AppUpdate.fromJson(release());
      expect(update.version, const AppVersion(2, 1, 0, build: 3));
      expect(update.file, 'SkillHive-2.1.0.apk');
      expect(update.url, '/api/v1/updates/r1/file');
      expect(update.size, buildBytes.length);
      expect(update.notes, 'Faster HiveChat and a fix for top-ups.');
      expect(update.publishedAt, isNotNull);
      expect(update.changes.map((c) => c.kind), [
        UpdateChangeKind.feature,
        UpdateChangeKind.feature,
        UpdateChangeKind.fix,
        UpdateChangeKind.change,
      ]);
      expect(update.changes.first.area, 'HiveChat');
      expect(update.changes.last.area, isNull);
      expect(update.changeSummary, '2 new, 1 change, 1 fix');
    });

    test('keeps a line of a kind it has never heard of, drops empty ones, and lower-cases the checksum', () {
      final update = AppUpdate.fromJson({
        ...release(
          changes: [
            {'kind': 'something-newer', 'summary': 'A kind from a newer server.'},
            {'kind': 'fix', 'summary': '   '},
            'not a line',
          ],
        ),
        'sha256': sha256.convert(buildBytes).toString().toUpperCase(),
      });
      expect(update.changes.single.kind, UpdateChangeKind.change);
      expect(update.changes.single.summary, 'A kind from a newer server.');
      expect(update.sha256, sha256.convert(buildBytes).toString());
    });

    test("refuses a release it can't act on", () {
      for (final broken in <Map<String, dynamic>>[
        {...release(), 'version': 'latest'},
        {...release(), 'sha256': 'abc123'},
        {...release(), 'url': ''},
        {...release(), 'file': '../../Startup/SkillHive.exe'},
        {...release(), 'file': r'C:\Windows\SkillHive.exe'},
      ]) {
        expect(() => AppUpdate.fromJson(broken), throwsFormatException, reason: '$broken');
      }
    });
  });

  group('Updater', () {
    Updater updater(FakeServer server, FakeUpdateHost host) => Updater(api: Harness(server, updateHost: host).api, host: host);

    test("asks for this platform's newest build, and offers it only when it is newer", () async {
      Map<String, dynamic>? latest = release();
      final server = FakeServer({'GET /updates/latest': (_) => {'latest': latest}});
      final u = updater(server, FakeUpdateHost(platform: 'android'));

      final offered = await u.check(const AppVersion(2, 0, 0, build: 1));
      expect(offered?.version, const AppVersion(2, 1, 0, build: 3));
      expect(server.last('GET', '/updates/latest').query, {'platform': 'android'});

      expect(await u.check(const AppVersion(2, 1, 0, build: 3)), isNull);
      expect(await u.check(const AppVersion(2, 2, 0)), isNull);
      latest = null;
      expect(await u.check(const AppVersion(2, 0, 0, build: 1)), isNull);
    });

    test("doesn't ask at all where the app can't update itself", () async {
      final server = FakeServer({'GET /updates/latest': (_) => {'latest': release()}});
      expect(await updater(server, FakeUpdateHost()).check(const AppVersion(2, 0, 0)), isNull);
      expect(server.requests, isEmpty);
    });

    test('downloads the build, checks it, and says where it is', () async {
      final server = FakeServer({'GET $downloadUrl': (_) => buildBytes});
      final host = FakeUpdateHost(platform: 'android');
      final progress = <double>[];
      final path = await updater(server, host).download(AppUpdate.fromJson(release()), onProgress: progress.add);
      expect(path, '/downloads/SkillHive-2.1.0.apk');
      expect(host.files[path], buildBytes);
      expect(progress.last, 1);
    });

    test("throws away a download that doesn't match what was published", () async {
      final server = FakeServer({'GET $downloadUrl': (_) => Uint8List.fromList(utf8.encode('something else entirely'))});
      final host = FakeUpdateHost(platform: 'android');
      await expectLater(
        updater(server, host).download(AppUpdate.fromJson(release())),
        throwsA(isA<UpdateException>().having((e) => e.message, 'message', contains("didn't match"))),
      );
      expect(host.files, isEmpty);
    });

    test('says in a sentence, and without the address, when the file is gone', () async {
      final server = FakeServer({'GET $downloadUrl': (_) => apiError(404, 'not_found', 'That update is no longer offered.')});
      await expectLater(
        updater(server, FakeUpdateHost(platform: 'android')).download(AppUpdate.fromJson(release())),
        throwsA(
          isA<UpdateException>().having((e) => e.message, 'message', "The update couldn't be downloaded. Check your connection and try again."),
        ),
      );
    });
  });

  group('in the app', () {
    testWidgets('an Android phone is offered a newer SkillHive; Later folds the card away and Settings still offers it', (tester) async {
      final server = FakeServer(updateRoutes(latest: release()));
      final h = Harness(server, signedIn: true, updateHost: FakeUpdateHost(platform: 'android'));
      await h.pump(tester);

      expect(server.last('GET', '/updates/latest').query, {'platform': 'android'});
      expect(find.byKey(const ValueKey('update-card')), findsOneWidget);
      expect(onCard(find.text('A new SkillHive is ready')), findsOneWidget);
      expect(onCard(find.text('Version 2.1.0 · you have 2.0.0')), findsOneWidget);
      expect(onCard(find.text('Faster HiveChat and a fix for top-ups.')), findsOneWidget);
      expect(onCard(find.text('Photos open full screen.')), findsOneWidget);
      expect(onCard(find.text('NEW')), findsNWidgets(2));
      expect(onCard(find.text('FIXED')), findsOneWidget);
      // The card lists three; the fourth waits in What's new.
      expect(find.text('Buttons are easier to tap.'), findsNothing);
      expect(onCard(find.text('and 1 more')), findsOneWidget);
      expect(onCard(find.text('Android will ask you to confirm the install.')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-whats-new')));
      await settle(tester);
      expect(find.text("What's new in 2.1.0"), findsOneWidget);
      expect(find.text('Buttons are easier to tap.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('update-later')));
      await settle(tester);
      expect(find.byKey(const ValueKey('update-card')), findsNothing);

      goTo(tester, '/settings');
      await settle(tester);
      expect(textOf(tester, 'about-version'), 'SkillHive 2.0.0');
      expect(textOf(tester, 'about-status'), 'Version 2.1.0 is ready to install.');
      expect(find.text('Install 2.1.0'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-card')), findsNothing);
    });

    testWidgets("Install now downloads the build, checks it, and hands it to Android's installer", (tester) async {
      final host = FakeUpdateHost(platform: 'android');
      final server = FakeServer(updateRoutes(latest: release()));
      final h = Harness(server, signedIn: true, updateHost: host);
      await h.pump(tester);

      await tester.tap(find.byKey(const ValueKey('update-install')));
      await settle(tester);

      expect(server.got('GET', downloadUrl), isTrue);
      expect(host.files['/downloads/SkillHive-2.1.0.apk'], buildBytes);
      expect(host.installed, ['/downloads/SkillHive-2.1.0.apk']);
      expect(onCard(find.text("Confirm the install in Android's installer. Closed it? Press Install now again.")), findsOneWidget);
      expect(onCard(find.text('Install now')), findsOneWidget);
    });

    testWidgets("a download that doesn't match what was published is thrown away, and the card says so", (tester) async {
      final host = FakeUpdateHost(platform: 'android');
      final server = FakeServer(updateRoutes(latest: release(), file: Uint8List.fromList(utf8.encode('not the published build'))));
      final h = Harness(server, signedIn: true, updateHost: host);
      await h.pump(tester);

      await tester.tap(find.byKey(const ValueKey('update-install')));
      await settle(tester);

      expect(host.installed, isEmpty);
      expect(host.files, isEmpty);
      expect(textOf(tester, 'update-error'), "The download didn't match the update SkillHive published, so it wasn't installed. Try again.");
      expect(onCard(find.text('Install now')), findsOneWidget);
    });

    testWidgets('a download that stops arriving ends with a sentence, not a bar stuck halfway', (tester) async {
      final host = FakeUpdateHost(platform: 'android');
      final body = StreamController<Uint8List>(); // half the build, then nothing
      addTearDown(body.close);
      final server = FakeServer({
        ...updateRoutes(latest: release()),
        'GET $downloadUrl': (_) {
          body.add(Uint8List.sublistView(buildBytes, 0, 10));
          return ResponseBody(body.stream, 200, headers: {Headers.contentLengthHeader: ['${buildBytes.length}']});
        },
      });
      final h = Harness(server, signedIn: true, updateHost: host);
      await h.pump(tester);

      await tester.tap(find.byKey(const ValueKey('update-install')));
      await settle(tester);
      expect(onCard(find.text('Downloading the update… 26%')), findsOneWidget);

      // The API client's receive timeout (90 s between chunks) ends it.
      await tester.pump(const Duration(seconds: 91));
      await settle(tester);
      expect(textOf(tester, 'update-error'), 'The download stopped before it finished. Try again.');
      expect(host.files, isEmpty);
      expect(host.installed, isEmpty);
      expect(onCard(find.text('Install now')), findsOneWidget);
    });

    testWidgets("on Windows, Settings checks by hand, says when it couldn't, and never shows the server's address", (tester) async {
      Map<String, dynamic>? latest;
      var down = false;
      final server = FakeServer({
        ...baseRoutes(),
        'GET /updates/latest': (_) => down ? apiError(503, 'unavailable', 'Try again later.') : {'latest': latest},
      });
      final h = Harness(server, signedIn: true, updateHost: FakeUpdateHost(platform: 'windows'));
      await h.pump(tester, wide: true);
      expect(server.last('GET', '/updates/latest').query, {'platform': 'windows'});
      expect(find.byKey(const ValueKey('update-card')), findsNothing);

      goTo(tester, '/settings');
      await settle(tester);
      expect(textOf(tester, 'about-version'), 'SkillHive 2.0.0');
      expect(textOf(tester, 'about-status'), 'You have the latest version.');

      down = true;
      await tester.tap(find.byKey(const ValueKey('about-check')));
      await settle(tester);
      expect(find.text("Couldn't check for updates. Check your connection and try again."), findsOneWidget);

      down = false;
      latest = release(platform: 'windows');
      await tester.tap(find.byKey(const ValueKey('about-check')));
      await settle(tester);
      expect(textOf(tester, 'about-status'), 'Version 2.1.0 is ready to install.');
      expect(find.text('Install 2.1.0'), findsOneWidget);
      expect(onCard(find.text('Installing closes SkillHive for a moment and opens it again on the new version.')), findsOneWidget);

      // The server's address is private: nothing on the screen names it.
      expect(find.textContaining('skillhive.test'), findsNothing);
      expect(find.textContaining(':4000'), findsNothing);
      expect(find.textContaining('/api/'), findsNothing);
    });

    testWidgets("nothing is asked or offered where the app can't update itself", (tester) async {
      final server = FakeServer(updateRoutes(latest: release()));
      final h = Harness(server, signedIn: true); // no platform: iOS, say
      await h.pump(tester);
      expect(server.got('GET', '/updates/latest'), isFalse);
      expect(find.byKey(const ValueKey('update-card')), findsNothing);

      goTo(tester, '/settings');
      await settle(tester);
      expect(textOf(tester, 'about-version'), 'SkillHive 2.0.0');
      expect(find.byKey(const ValueKey('about-status')), findsNothing);
      expect(find.byKey(const ValueKey('about-check')), findsNothing);
    });

    testWidgets('the build already installed is not offered again', (tester) async {
      final server = FakeServer(updateRoutes(latest: release(version: '2.0.0', build: 1)));
      final h = Harness(server, signedIn: true, updateHost: FakeUpdateHost(platform: 'android'));
      await h.pump(tester);
      expect(server.got('GET', '/updates/latest'), isTrue);
      expect(find.byKey(const ValueKey('update-card')), findsNothing);
    });

    testWidgets('a newer build of the same version is told apart by its build number', (tester) async {
      final server = FakeServer(updateRoutes(latest: release(version: '2.0.0', build: 2)));
      final h = Harness(server, signedIn: true, updateHost: FakeUpdateHost(platform: 'android'));
      await h.pump(tester);
      expect(onCard(find.text('Version 2.0.0+2 · you have 2.0.0+1')), findsOneWidget);
    });
  });
}
