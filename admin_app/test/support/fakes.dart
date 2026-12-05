import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive_admin/app/admin_app.dart';
import 'package:skillhive_admin/app/files.dart';
import 'package:skillhive_admin/app/live_events.dart';
import 'package:skillhive_admin/app/session.dart';
import 'package:skillhive_core/skillhive_core.dart';

/// A request the fake server received, with its body as text (multipart included).
class SentRequest {
  SentRequest(this.method, this.path, this.query, this.contentType, this.body);

  final String method;
  final String path;
  final Map<String, dynamic> query;
  final String? contentType;
  final String? body;

  Map<String, dynamic> get json => body == null || body!.isEmpty ? const {} : (jsonDecode(body!) as Map).cast<String, dynamic>();
}

typedef FakeRoute = Object? Function(SentRequest request);

/// Answers the admin API from a table of "METHOD /path" routes, like a tiny server.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.routes);

  final Map<String, FakeRoute> routes;
  final requests = <SentRequest>[];

  SentRequest last(String method, String path) => requests.lastWhere((r) => r.method == method && r.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    String? body;
    if (requestStream != null) {
      final chunks = await requestStream.toList();
      body = utf8.decode(chunks.expand((c) => c).toList(), allowMalformed: true);
    }
    final request = SentRequest(options.method, options.path, options.queryParameters, options.contentType ?? options.headers['content-type']?.toString(), body);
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

/// An error answer: `return apiError(401, 'invalid_credentials', '...')`.
({int status, Object? body}) apiError(int status, String code, String message) => (status: status, body: {'error': {'code': code, 'message': message}});

Map<String, dynamic> tokens(String access) => {
  'accessToken': access,
  'accessTokenExpiresAt': DateTime.now().add(const Duration(minutes: 15)).toUtc().toIso8601String(),
  'refreshToken': 'refresh-token-${access.padRight(20, 'x')}',
  'refreshTokenExpiresAt': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
};

class FakeToasts implements DesktopToasts {
  final shown = <(String, String)>[];

  @override
  Future<void> show(String title, String body, {void Function()? onClick}) async => shown.add((title, body));
}

class FakeFiles implements AdminFiles {
  PickedFile? next;
  final saved = <String>[];

  @override
  Future<PickedFile?> pick({required List<String> extensions, String? dialogTitle}) async => next;

  @override
  Future<String?> save({required String filename, required Uint8List bytes, String? mimeType, String? dialogTitle}) async {
    saved.add(filename);
    return 'C:/Users/admin/Downloads/$filename';
  }
}

/// A live connection the test feeds by hand.
class FakeConnection implements LiveConnection {
  final _events = StreamController<HiveEvent>.broadcast();
  final _connected = ValueNotifier<bool>(true);

  void emit(String name, Object? data) => _events.add(HiveEvent(name, data));

  @override
  Stream<HiveEvent> get stream => _events.stream;

  @override
  ValueListenable<bool> get connected => _connected;

  @override
  void connect() {}

  @override
  void dispose() {
    _events.close();
  }
}

class Harness {
  Harness(this.server, {bool signedIn = false})
    : store = MemoryTokenStore(),
      toasts = FakeToasts(),
      files = FakeFiles(),
      connection = FakeConnection() {
    if (signedIn) store.write(AuthTokens.fromJson(tokens('signed-in')));
    api = HiveApi(serverUrl: 'http://admin.test:4001', tokenStore: store, adapter: server);
  }

  final FakeServer server;
  final MemoryTokenStore store;
  final FakeToasts toasts;
  final FakeFiles files;
  final FakeConnection connection;
  late final HiveApi api;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          apiProvider.overrideWithValue(api),
          desktopToastsProvider.overrideWithValue(toasts),
          filesProvider.overrideWithValue(files),
          liveConnectionProvider.overrideWithValue(() => connection),
        ],
        child: const AdminApp(),
      ),
    );
    await tester.pumpAndSettle();
  }
}

// ---------------------------------------------------------------------------------------------
// Fixtures shaped like the admin API's answers

const adminUser = {
  'id': 'a1',
  'username': 'admin',
  'fullName': 'Hive Admin',
  'initials': 'HA',
  'roles': ['admin'],
  'level': 1,
  'status': 'active',
  'wallet': {'balance': 0, 'cashable': 0, 'cashoutHeld': 0},
  'points': 0,
  'xp': 0,
  'mustChangePassword': false,
};

const dashboard = {
  'generatedAt': '2026-12-06T01:00:00Z',
  'attention': {
    'pendingRegistrations': 3,
    'strongMatches': 1,
    'pendingTutorApplications': 1,
    'cashoutsDue': 1,
    'cashoutsOverdue': 0,
    'unreadSupport': 2,
  },
  'cashouts': {
    'today': '2026-12-06',
    'due': {'count': 1, 'honey': 500, 'pesos': 250},
    'overdue': {'count': 0, 'honey': 0, 'pesos': 0},
    'byPayoutDate': [
      {'payoutDate': '2026-12-06', 'count': 1, 'honey': 500, 'pesos': 250},
    ],
  },
  'topups': {'awaiting': 0},
  'live': {'sessions': 0},
  'users': {'active': 10, 'tutors': 4, 'learnersOnly': 6, 'deactivated': 0, 'newThisWeek': 2},
  'today': {'date': '2026-12-06', 'newUsers': 1, 'bookings': 2, 'completedSessions': 0, 'topups': 0, 'topupPesos': 0},
};

Map<String, dynamic> cashout({String status = 'requested'}) => {
  'id': 'c1',
  'honey': 500,
  'pesos': 250,
  'gcash': {'number': '09000000142', 'name': 'Maria Santos'},
  'payoutDate': '2026-12-06',
  'status': status,
  'tutor': {'id': 't1', 'username': 'maria.santos', 'fullName': 'Maria Santos'},
  'due': status == 'requested',
  'overdue': false,
  'hasReceipt': status == 'paid',
  'receiptUrl': null,
  'gcashReference': status == 'paid' ? 'GC-123456' : null,
  'createdAt': '2026-12-05T02:00:00Z',
};

/// The routes every signed-in screen needs.
Map<String, FakeRoute> baseRoutes() => {
  'GET /me': (_) => {'user': adminUser},
  'POST /auth/login': (r) => r.json['password'] == 'honeybee123' ? {...tokens('fresh'), 'user': adminUser} : apiError(401, 'invalid_credentials', 'Wrong username or password.'),
  'POST /auth/logout': (_) => {'ok': true},
  'GET /admin/dashboard': (_) => dashboard,
  'GET /notifications': (_) => {'items': [], 'page': 1, 'hasMore': false, 'unreadCount': 2},
};
