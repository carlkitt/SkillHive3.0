import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillhive_core/skillhive_core.dart';

/// Answers requests from a handler, like a tiny server.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.handler);

  final Future<ResponseBody> Function(RequestOptions options, String? body) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    String? body;
    if (requestStream != null) {
      final chunks = await requestStream.toList();
      body = utf8.decode(chunks.expand((c) => c).toList(), allowMalformed: true);
    }
    return handler(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(int status, Object body, {Map<String, List<String>> headers = const {}}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    ...headers,
  },
);

Map<String, dynamic> tokens(String access, {Duration life = const Duration(minutes: 15)}) => {
  'accessToken': access,
  'accessTokenExpiresAt': DateTime.now().add(life).toUtc().toIso8601String(),
  'refreshToken': 'refresh-token-${access.padRight(20, 'x')}',
  'refreshTokenExpiresAt': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
};

void main() {
  test('login stores the session and signs later requests', () async {
    final server = FakeServer((o, body) async {
      if (o.path == '/auth/login') return json(200, {...tokens('a1'), 'user': {'id': 'u1', 'username': 'admin'}});
      return json(200, {'auth': o.headers['Authorization']});
    });
    final store = MemoryTokenStore();
    final api = HiveApi(serverUrl: 'http://server:4001/', tokenStore: store, adapter: server);

    final user = await api.login('admin', 'honeybee123');
    expect(user['username'], 'admin');
    expect((await store.read())!.accessToken, 'a1');
    expect(await api.get('/admin/dashboard'), {'auth': 'Bearer a1'});
    expect(server.requests.first.headers.containsKey('Authorization'), isFalse);
    expect(server.requests.last.uri.toString(), 'http://server:4001/api/v1/admin/dashboard');
  });

  test('an expired token is renewed once for many waiting requests, then each is retried', () async {
    var refreshes = 0;
    final server = FakeServer((o, body) async {
      if (o.path == '/auth/refresh') {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return json(200, tokens('fresh'));
      }
      if (o.headers['Authorization'] == 'Bearer fresh') return json(200, {'ok': true});
      return json(401, {'error': {'code': 'token_expired', 'message': 'Your session has expired.'}});
    });
    final store = MemoryTokenStore()..write(AuthTokens.fromJson(tokens('stale')));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: store, adapter: server);
    expect(await api.restore(), isTrue);

    final results = await Future.wait([for (var i = 0; i < 5; i++) api.get('/admin/users')]);
    expect(results, everyElement({'ok': true}));
    expect(refreshes, 1);
    expect(api.accessToken, 'fresh');
  });

  test('a token about to expire is renewed before the request leaves', () async {
    final server = FakeServer((o, body) async {
      if (o.path == '/auth/refresh') return json(200, tokens('fresh'));
      return json(200, {'auth': o.headers['Authorization']});
    });
    final store = MemoryTokenStore()..write(AuthTokens.fromJson(tokens('old', life: const Duration(seconds: 10))));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: store, adapter: server);
    await api.restore();
    expect(await api.get('/me'), {'auth': 'Bearer fresh'});
  });

  test('a refused renewal ends the session and says why', () async {
    final server = FakeServer((o, body) async {
      if (o.path == '/auth/refresh') return json(401, {'error': {'code': 'unauthorized', 'message': 'Please log in again.'}});
      return json(401, {'error': {'code': 'token_expired', 'message': 'expired'}});
    });
    final store = MemoryTokenStore()..write(AuthTokens.fromJson(tokens('stale')));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: store, adapter: server);
    await api.restore();
    final ended = api.sessionEnded.first;

    await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'token_expired')));
    expect(await ended, 'Please log in again.');
    expect(api.hasSession, isFalse);
    expect(await store.read(), isNull);
  });

  test('a deactivated account (401 unauthorized) ends the session without trying to renew', () async {
    final server = FakeServer((o, body) async => json(401, {'error': {'code': 'unauthorized', 'message': 'Your session has ended.'}}));
    final store = MemoryTokenStore()..write(AuthTokens.fromJson(tokens('t')));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: store, adapter: server);
    await api.restore();
    await expectLater(api.get('/me'), throwsA(isA<ApiException>()));
    expect(server.requests.where((r) => r.path == '/auth/refresh'), isEmpty);
    expect(api.hasSession, isFalse);
  });

  test('errors carry the server code, message and field problems', () async {
    final server = FakeServer((o, body) async => json(400, {
      'error': {
        'code': 'validation_failed',
        'message': 'Some fields are missing or invalid.',
        'details': [
          {'path': 'gcashReference', 'message': 'Enter the GCash reference number.'},
        ],
      },
    }));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: MemoryTokenStore(), adapter: server);
    try {
      await api.post('/admin/cashouts/x/mark-paid', body: {});
      fail('should throw');
    } on ApiException catch (e) {
      expect(e.status, 400);
      expect(e.fieldErrors, {'gcashReference': 'Enter the GCash reference number.'});
      expect(e.displayMessage, 'Enter the GCash reference number. (gcashReference)');
    }
  });

  test('a server that cannot be reached gives a network error', () async {
    final server = FakeServer((o, body) async => throw DioException.connectionError(requestOptions: o, reason: 'refused'));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: MemoryTokenStore(), adapter: server);
    await expectLater(api.get('/health'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', isTrue)));
  });

  test('downloads keep the file name and drop empty query values', () async {
    final server = FakeServer((o, body) async => ResponseBody.fromBytes(
      utf8.encode('a,b\n1,2'),
      200,
      headers: {
        'content-type': ['text/csv; charset=utf-8'],
        'content-disposition': ['attachment; filename="skillhive-topups-2026-11-06-to-2026-12-05.csv"'],
        'x-report-truncated': ['false'],
      },
    ));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: MemoryTokenStore(), adapter: server);
    final file = await api.download('/admin/reports/topups', query: {'format': 'csv', 'from': null, 'to': ''});
    expect(file.filename, 'skillhive-topups-2026-11-06-to-2026-12-05.csv');
    expect(utf8.decode(file.bytes), 'a,b\n1,2');
    expect(file.headers['x-report-truncated'], 'false');
    expect(server.requests.single.uri.query, 'format=csv');
  });

  test('a multipart upload sent after a renewal is built again', () async {
    var attempts = 0;
    final server = FakeServer((o, body) async {
      if (o.path == '/auth/refresh') return json(200, tokens('fresh'));
      attempts++;
      if (o.headers['Authorization'] != 'Bearer fresh') return json(401, {'error': {'code': 'token_expired', 'message': 'x'}});
      expect(body, contains('GC-12345'));
      expect(body, contains('filename="receipt.png"'));
      return json(200, {'cashout': {'status': 'paid'}});
    });
    final store = MemoryTokenStore()..write(AuthTokens.fromJson(tokens('stale')));
    final api = HiveApi(serverUrl: 'http://server', tokenStore: store, adapter: server);
    await api.restore();
    final result = await api.upload(
      '/admin/cashouts/abc/mark-paid',
      fields: {'gcashReference': 'GC-12345'},
      fileField: 'receipt',
      fileBytes: [1, 2, 3],
      filename: 'receipt.png',
    );
    expect(result['cashout'], {'status': 'paid'});
    expect(attempts, 2);
  });

  test('HiveFormat writes pesos, Honey and Manila times', () {
    expect(HiveFormat.pesos(1234.5), '₱1,234.50');
    expect(HiveFormat.honey(1500), '1,500 Honey');
    final utc = DateTime.utc(2026, 12, 5, 17, 30); // 01:30 the next day in Manila
    expect(HiveFormat.dateTime(utc), 'Dec 6, 2026 · 1:30 AM');
    expect(HiveFormat.manilaYmd(utc), '2026-12-06');
    expect(HiveFormat.calendarDay('2026-12-13'), 'Sun, Dec 13');
    expect(HiveFormat.gcash('09000000587'), '0900 000 0587');
    expect(HiveFormat.gcash('+63 900'), '+63 900');
  });
}
