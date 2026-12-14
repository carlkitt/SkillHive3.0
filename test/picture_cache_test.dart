import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive/data/picture_cache.dart';
import 'package:skillhive/models/feed.dart';
import 'package:skillhive/widgets/pictures.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'support/fakes.dart';

// The real picture store (lib/data/picture_cache.dart) against the fake server. The feed's widget
// tests use NoPictures instead, which is how a store whose loads never finished went unnoticed:
// every picture stayed its main colour.

/// A name shaped like the server's, so the store saves it.
const name = 'AbCdEfGhIjKlMnOpQrStUv-card.webp';
const url = '/api/v1/files/sessions/$name';
const absolute = 'http://skillhive.test:4000$url';

/// Long enough for a load that works; a load that hangs fails the test instead of stalling it.
const patience = Duration(seconds: 5);

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('skillhive-picture-cache-test-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // A save still finishing; the system's temp folder takes care of it.
    }
  });

  test('a picture loads, and tiles asking for it at once share one download', () async {
    final server = FakeServer({'GET $absolute': (_) => onePixelPng});
    final store = CachedPictureStore(Harness(server).api, directory: dir);

    final both = await Future.wait([store.load(url), store.load(url)]).timeout(patience);

    expect(both[0], onePixelPng);
    expect(both[1], onePixelPng);
    expect(server.requests.where((r) => r.path == absolute), hasLength(1));
  });

  test('a picture already saved comes from the disk, without asking the server', () async {
    await CachedPictureStore(Harness(FakeServer({'GET $absolute': (_) => onePixelPng})).api, directory: dir).load(url).timeout(patience);
    final saved = File('${dir.path}${Platform.pathSeparator}$name');
    for (var i = 0; i < 100 && !saved.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(saved.existsSync(), isTrue);

    final offline = FakeServer({});
    final again = await CachedPictureStore(Harness(offline).api, directory: dir).load(url).timeout(patience);
    expect(again, onePixelPng);
    expect(offline.requests, isEmpty);
  });

  test('a download that fails says so, and the next look asks again', () async {
    var gone = true;
    final server = FakeServer({'GET $absolute': (_) => gone ? apiError(404, 'not_found', 'Gone.') : onePixelPng});
    final store = CachedPictureStore(Harness(server).api, directory: dir);

    await expectLater(store.load(url).timeout(patience), throwsA(isA<ApiException>()));
    gone = false;
    expect(await store.load(url).timeout(patience), onePixelPng);
  });

  testWidgets('a session picture is drawn, not left as its main colour', (tester) async {
    final store = CachedPictureStore(Harness(FakeServer({'GET $absolute': (_) => onePixelPng})).api, directory: dir);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [pictureStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 100,
              child: SessionPictureView(SessionPicture(id: 'p1', cardUrl: url, fullUrl: url, width: 1, height: 1, color: Color(0xFF1A3848))),
            ),
          ),
        ),
      ),
    );

    RawImage raw() => tester.widget<RawImage>(find.byType(RawImage));
    // Disk and decoding run on real time; the widget on the test's clock.
    for (var i = 0; i < 40 && raw().image == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(raw().image, isNotNull);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity, 1);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsNothing);
  });
}
