import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillhive/app/app.dart';
import 'package:skillhive/app/live_events.dart';
import 'package:skillhive/app/platform.dart';
import 'package:skillhive/app/session.dart';
import 'package:skillhive/app/settings.dart';
import 'package:skillhive_core/skillhive_core.dart';

/// A request the fake server received, with its body as text.
class SentRequest {
  SentRequest(this.method, this.path, this.query, this.body);

  final String method;
  final String path;
  final Map<String, dynamic> query;
  final String? body;

  Map<String, dynamic> get json => body == null || body!.isEmpty ? const {} : (jsonDecode(body!) as Map).cast<String, dynamic>();
}

typedef FakeRoute = Object? Function(SentRequest request);

/// Answers the public API from a table of "METHOD /path" routes.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.routes);

  final Map<String, FakeRoute> routes;
  final requests = <SentRequest>[];

  SentRequest last(String method, String path) => requests.lastWhere((r) => r.method == method && r.path == path);
  bool got(String method, String path) => requests.any((r) => r.method == method && r.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    String? body;
    if (requestStream != null) {
      final chunks = await requestStream.toList();
      body = utf8.decode(chunks.expand((c) => c).toList(), allowMalformed: true);
    }
    final request = SentRequest(options.method, options.path, options.queryParameters, body);
    requests.add(request);
    final route = routes['${options.method} ${options.path}'];
    final answer = route == null ? (status: 404, body: {'error': {'code': 'not_found', 'message': 'No route ${options.method} ${options.path}'}}) : route(request);
    final (int status, Object? json) = switch (answer) {
      (status: final int s, body: final Object? b) => (s, b),
      _ => (200, answer),
    };
    return ResponseBody.fromString(jsonEncode(json), status, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

({int status, Object? body}) apiError(int status, String code, String message) => (status: status, body: {'error': {'code': code, 'message': message}});

Map<String, dynamic> tokens(String access) => {
  'accessToken': access,
  'accessTokenExpiresAt': DateTime.now().add(const Duration(minutes: 15)).toUtc().toIso8601String(),
  'refreshToken': 'refresh-token-${access.padRight(20, 'x')}',
  'refreshTokenExpiresAt': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
};

/// A live connection the test feeds by hand.
class FakeConnection implements LiveConnection {
  final _events = StreamController<HiveEvent>.broadcast();
  final _connected = ValueNotifier<bool>(true);
  final sent = <(String, Object?)>[];

  void push(String name, Object? data) => _events.add(HiveEvent(name, data));

  @override
  Stream<HiveEvent> get stream => _events.stream;

  @override
  ValueListenable<bool> get connected => _connected;

  @override
  void connect() {}

  @override
  void emit(String event, Object? data) => sent.add((event, data));

  @override
  void dispose() => _events.close();
}

class Harness {
  Harness(this.server, {bool signedIn = false}) : store = MemoryTokenStore(), connection = FakeConnection() {
    if (signedIn) store.write(AuthTokens.fromJson(tokens('signed-in')));
    api = HiveApi(serverUrl: 'http://skillhive.test:4000', tokenStore: store, adapter: server);
  }

  final FakeServer server;
  final MemoryTokenStore store;
  final FakeConnection connection;
  final opened = <Uri>[];
  late final HiveApi api;

  /// [wide]: a Windows-sized window (side rail); otherwise a phone.
  Future<void> pump(WidgetTester tester, {bool wide = false}) async {
    tester.view.physicalSize = wide ? const Size(1400, 900) : const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          apiProvider.overrideWithValue(api),
          preferencesProvider.overrideWithValue(preferences),
          liveConnectionProvider.overrideWithValue(() => connection),
          urlOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: const SkillHiveApp(),
      ),
    );
    await settle(tester);
  }
}

/// pumpAndSettle with a cap: progress indicators never settle.
Future<void> settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// ---------------------------------------------------------------------------------------------
// Fixtures (shaped like the server's views)

String inDays(int days, {int hour = 14}) =>
    DateTime.now().toUtc().add(Duration(days: days)).copyWith(hour: hour - 8, minute: 0, second: 0, millisecond: 0, microsecond: 0).toIso8601String();

Map<String, dynamic> person({String id = 'u1', String name = 'Maria Santos', String username = 'maria.santos', List<String> roles = const ['learner']}) => {
  'id': id,
  'username': username,
  'fullName': name,
  'initials': name.split(' ').map((w) => w[0]).take(2).join(),
  'avatarUrl': null,
  'roles': roles,
  'beeType': roles.contains('tutor') ? 'forager' : 'apprentice',
  'level': 2,
  'equipped': {'border': null, 'badge': null},
  'college': 'CCS',
  'course': 'BSIT',
  'yearLevel': 2,
};

Map<String, dynamic> me({bool tutor = false, int balance = 300, int cashable = 0}) => {
  ...person(
    id: tutor ? 't1' : 'u1',
    name: tutor ? 'Jorge Mirano' : 'Maria Santos',
    username: tutor ? 'jorge.mirano' : 'maria.santos',
    roles: tutor ? const ['learner', 'tutor'] : const ['learner'],
  ),
  'status': 'active',
  'mustChangePassword': false,
  'wallet': {'balance': balance, 'cashable': cashable, 'cashoutHeld': 0},
  'points': 120,
  'pointsEarned': 300,
  'xp': 340,
  'sessionsAttended': 3,
  'referralCode': 'MARIA123',
  if (tutor) 'tutor': {'skills': ['Python'], 'categoryIds': ['c1'], 'ratingCount': 4, 'ratingAvg': 4.5, 'sessionsDone': 12, 'gcash': {'number': '09000000587', 'name': 'Jorge Mirano'}},
};

Map<String, dynamic> slot({String id = 's1', int seatsLeft = 3, String status = 'scheduled', int days = 2}) => {
  'id': id,
  'sessionId': 'ses1',
  'startsAt': inDays(days),
  'endsAt': inDays(days, hour: 15),
  'mode': 'online',
  'capacity': 5,
  'seatsLeft': seatsLeft,
  'full': seatsLeft == 0,
  'status': status,
};

Map<String, dynamic> tutorCard() => {'id': 't1', 'fullName': 'Jorge Mirano', 'initials': 'JM', 'avatarUrl': null, 'beeType': 'forager', 'course': 'BSCS', 'ratingAvg': 4.5, 'ratingCount': 4, 'sessionsDone': 12};

Map<String, dynamic> sessionCard() => {
  'id': 'ses1',
  'title': 'Python basics',
  'priceHoney': 85,
  'skills': ['Python'],
  'category': {'id': 'c1', 'name': 'Programming', 'color': '#F7A21B', 'icon': 'code'},
  'ratingAvg': 4.5,
  'ratingCount': 4,
  'completedCount': 9,
  'tutor': tutorCard(),
  'nextSlot': slot(),
};

Map<String, dynamic> quote({int balance = 300}) => {
  'slot': slot(),
  'session': {'id': 'ses1', 'title': 'Python basics'},
  'priceHoney': 85,
  'voucher': null,
  'discountHoney': 0,
  'paidHoney': 85,
  'balance': balance,
  'balanceAfter': balance - 85,
  'shortBy': balance >= 85 ? 0 : 85 - balance,
  'canBook': balance >= 85,
  'problem': null,
  'vouchers': <Object>[],
  'cancelDeadline': inDays(1),
};

Map<String, dynamic> booking() => {
  'id': 'b1',
  'status': 'confirmed',
  'escrow': 'held',
  'priceHoney': 85,
  'discountHoney': 0,
  'paidHoney': 85,
  'startsAt': inDays(2),
  'endsAt': inDays(2, hour: 15),
  'slot': slot(),
  'session': {'id': 'ses1', 'title': 'Python basics'},
  'tutor': person(id: 't1', name: 'Jorge Mirano', username: 'jorge.mirano', roles: const ['learner', 'tutor']),
  'cancel': {'allowed': true, 'deadline': inDays(1)},
  'review': null,
  'canReview': false,
  'createdAt': DateTime.now().toUtc().toIso8601String(),
};

Map<String, dynamic> missions({int claimable = 0}) => {
  'progress': {'level': 2, 'xp': 340, 'levelXp': 200, 'nextLevelXp': 600, 'maxLevel': 10, 'points': 120},
  'claimable': claimable,
  'missions': <Object>[],
};

Map<String, dynamic> wallet({int balance = 300}) => {
  'wallet': {'balance': balance, 'cashable': 0, 'cashoutHeld': 0},
  'topups': {
    'available': true,
    'honeyPer100Pesos': 95,
    'minPesos': 100,
    'maxPesos': 5000,
    'stepPesos': 20,
    'packs': [
      {'pesos': 100, 'honey': 95},
      {'pesos': 200, 'honey': 190},
      {'pesos': 500, 'honey': 475},
      {'pesos': 1000, 'honey': 950},
    ],
  },
  'pendingTopups': <Object>[],
};

Map<String, dynamic> topup({String status = 'awaiting_gcash'}) => {
  'reference': 'TU-20261205-ABC123',
  'pesos': 200,
  'honey': 190,
  'status': status,
  if (status == 'awaiting_gcash') 'checkoutUrl': 'https://gcash.test/checkout/pi_1',
  'expiresAt': DateTime.now().add(const Duration(minutes: 30)).toUtc().toIso8601String(),
  'createdAt': DateTime.now().toUtc().toIso8601String(),
};

Map<String, Object?> page(List<Object?> items) => {'items': items, 'page': 1, 'hasMore': false};

/// What every signed-in screen asks for in the background.
Map<String, FakeRoute> baseRoutes({bool tutor = false, int balance = 300, int cashable = 0}) => {
  'GET /me': (_) => {'user': me(tutor: tutor, balance: balance, cashable: cashable)},
  'GET /notifications': (_) => {...page(const []), 'unreadCount': 2},
  'GET /missions': (_) => missions(),
  'GET /categories': (_) => {
    'categories': [
      {'id': 'c1', 'slug': 'programming', 'name': 'Programming', 'icon': 'code', 'color': '#F7A21B'},
      {'id': 'c2', 'slug': 'mathematics', 'name': 'Mathematics', 'icon': 'calculate', 'color': '#6E5BD8'},
    ],
  },
  'GET /featured-tutors': (_) => {'source': 'auto', 'tutors': [tutorCard()]},
  'GET /conversations': (_) => {'conversations': <Object>[]},
  'GET /cart': (_) => {'cart': {'items': <Object>[], 'payableTotalHoney': 0, 'balance': balance, 'shortBy': 0}},
};
