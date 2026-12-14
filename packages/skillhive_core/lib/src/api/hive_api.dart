import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'token_store.dart';

/// A file the API sent back (a report or the roster template).
class Download {
  const Download({required this.bytes, required this.filename, required this.contentType, required this.headers});

  final Uint8List bytes;
  final String filename;
  final String contentType;
  final Map<String, String> headers;
}

/// A file arriving chunk by chunk (an app update is too big to hold in memory).
class StreamedDownload {
  const StreamedDownload(this.bytes, this.length);

  final Stream<List<int>> bytes;

  /// Content-Length, or null when the server didn't say.
  final int? length;
}

/// The SkillHive API client shared by both apps.
///
/// It signs requests with the 15-minute access token and renews it with the refresh token
/// shortly before it expires, or once when the server says `token_expired` (one renewal at a
/// time, however many requests are waiting). If renewal is refused the session ends:
/// [sessionEnded] says why and the app returns to its login screen.
class HiveApi {
  HiveApi({
    required String serverUrl,
    required TokenStore tokenStore,
    HttpClientAdapter? adapter,
    Duration connectTimeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : serverUrl = serverUrl.replaceAll(RegExp(r'/+$'), ''),
       _store = tokenStore,
       _clock = clock ?? DateTime.now {
    _dio = Dio(
      BaseOptions(
        baseUrl: '${this.serverUrl}/api/v1',
        connectTimeout: connectTimeout,
        receiveTimeout: const Duration(seconds: 90),
        headers: {'Accept': 'application/json'},
      ),
    );
    if (adapter != null) _dio.httpClientAdapter = adapter;
    _dio.interceptors.add(InterceptorsWrapper(onRequest: _onRequest, onError: _onError));
  }

  /// e.g. `https://server.tailnet.ts.net:8443` (no `/api/v1`).
  final String serverUrl;
  final TokenStore _store;
  final DateTime Function() _clock;
  late final Dio _dio;

  AuthTokens? _tokens;
  Future<String?>? _refreshing;
  final _ended = StreamController<String>.broadcast();

  /// Fires with a reason when the session ends without the user logging out
  /// (refresh refused, account deactivated, signed out elsewhere).
  Stream<String> get sessionEnded => _ended.stream;

  bool get hasSession => _tokens != null;

  /// The current access token, for the socket connection.
  String? get accessToken => _tokens?.accessToken;

  // ------------------------------------------------------------------------------------------
  // Session

  /// Picks up a saved session (no network call). False when there is none or it has expired.
  Future<bool> restore() async {
    final saved = await _store.read();
    if (saved == null || !saved.refreshTokenExpiresAt.isAfter(_clock())) {
      await _store.clear();
      return false;
    }
    _tokens = saved;
    return true;
  }

  /// Signs in and returns the user (`SelfUser`).
  Future<Map<String, dynamic>> login(String username, String password) async {
    final body = await _send('POST', '/auth/login', data: {'username': username, 'password': password}, auth: false);
    await _setTokens(AuthTokens.fromJson(body));
    return (body['user'] as Map).cast<String, dynamic>();
  }

  /// Changes the password; the server signs out other devices and returns fresh tokens.
  Future<Map<String, dynamic>> changePassword(String currentPassword, String newPassword) async {
    final body = await post('/auth/change-password', body: {'currentPassword': currentPassword, 'newPassword': newPassword});
    await _setTokens(AuthTokens.fromJson(body));
    return (body['user'] as Map).cast<String, dynamic>();
  }

  /// Ends the session here and on the server (best effort: offline still signs out locally).
  Future<void> logout() async {
    final tokens = _tokens;
    _tokens = null;
    await _store.clear();
    if (tokens == null) return;
    try {
      await _send('POST', '/auth/logout', data: {'refreshToken': tokens.refreshToken}, auth: false);
    } on ApiException {
      // The refresh token expires on its own.
    }
  }

  /// Renews the access token (one request at a time). Null if there is no session, the server
  /// can't be reached, or the renewal was refused (then the session has ended).
  Future<String?> refreshAccessToken() {
    final tokens = _tokens;
    if (tokens == null) return Future.value(null);
    return _refreshing ??= _refresh(tokens).whenComplete(() => _refreshing = null);
  }

  Future<String?> _refresh(AuthTokens tokens) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refreshToken': tokens.refreshToken},
        options: Options(extra: const {'auth': false}),
      );
      final next = AuthTokens.fromJson(res.data!);
      await _setTokens(next);
      return next.accessToken;
    } on DioException catch (e) {
      if (e.response == null) return null; // offline: keep the session and try again later
      await _endSession(ApiException.fromDio(e).message);
      return null;
    }
  }

  Future<void> _setTokens(AuthTokens tokens) async {
    _tokens = tokens;
    await _store.write(tokens);
  }

  Future<void> _endSession(String reason) async {
    if (_tokens == null) return;
    _tokens = null;
    await _store.clear();
    _ended.add(reason);
  }

  // ------------------------------------------------------------------------------------------
  // Requests

  /// [auth] false: sent without the session's token, and never renews or ends the session
  /// (for background checks on public routes, such as app updates).
  Future<Map<String, dynamic>> get(String path, {Map<String, Object?>? query, bool auth = true}) =>
      _send('GET', path, query: query, auth: auth);

  Future<Map<String, dynamic>> post(String path, {Object? body, Map<String, Object?>? query}) =>
      _send('POST', path, data: body ?? const <String, dynamic>{}, query: query);

  Future<Map<String, dynamic>> patch(String path, {Object? body}) => _send('PATCH', path, data: body ?? const <String, dynamic>{});

  Future<Map<String, dynamic>> put(String path, {Object? body}) => _send('PUT', path, data: body ?? const <String, dynamic>{});

  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  /// Multipart: text [fields] plus one optional file in [fileField]. [onProgress] gets the bytes
  /// sent so far and the total.
  Future<Map<String, dynamic>> upload(
    String path, {
    Map<String, String> fields = const {},
    String? fileField,
    List<int>? fileBytes,
    String? filename,
    Map<String, Object?>? query,
    void Function(int sent, int total)? onProgress,
  }) {
    FormData build() => FormData.fromMap({
      ...fields,
      if (fileField != null && fileBytes != null)
        fileField: MultipartFile.fromBytes(fileBytes, filename: filename ?? 'upload', contentType: _mediaType(filename)),
    });
    // A FormData can be sent once; a retry after a token renewal builds it again.
    return _send('POST', path, data: build(), query: query, rebuild: build, onSendProgress: onProgress);
  }

  /// A file response (CSV, PDF), with its name from Content-Disposition.
  Future<Download> download(String path, {Map<String, Object?>? query}) async {
    try {
      final res = await _dio.get<List<int>>(path, queryParameters: _clean(query), options: Options(responseType: ResponseType.bytes));
      final headers = {for (final e in res.headers.map.entries) e.key.toLowerCase(): e.value.join(', ')};
      return Download(
        bytes: Uint8List.fromList(res.data ?? const []),
        filename: _filenameFrom(headers['content-disposition']) ?? path.split('/').last,
        contentType: headers['content-type'] ?? 'application/octet-stream',
        headers: headers,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// The bytes behind a file URL the API gave out (`/api/v1/files/...`), e.g. an avatar or receipt.
  /// [auth] false for public files (session pictures): sent without the session's token.
  Future<Uint8List> bytes(String url, {bool auth = true}) async {
    try {
      final res = await _dio.get<List<int>>(
        _absolute(url),
        options: Options(responseType: ResponseType.bytes, extra: {'auth': auth}),
      );
      return Uint8List.fromList(res.data ?? const []);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// Streams a public file URL the API gave out (an app update), without the session's token and
  /// without holding the file in memory.
  Future<StreamedDownload> openDownload(String url) async {
    try {
      final res = await _dio.get<ResponseBody>(
        _absolute(url),
        options: Options(responseType: ResponseType.stream, extra: const {'auth': false}),
      );
      return StreamedDownload(res.data!.stream, int.tryParse(res.headers.value(Headers.contentLengthHeader) ?? ''));
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  String _absolute(String url) => url.startsWith('http') ? url : '$serverUrl${url.startsWith('/') ? '' : '/'}$url';

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Object? data,
    Map<String, Object?>? query,
    bool auth = true,
    FormData Function()? rebuild,
    ProgressCallback? onSendProgress,
  }) async {
    try {
      final res = await _dio.request<Object?>(
        path,
        data: data,
        queryParameters: _clean(query),
        options: Options(method: method, extra: {'auth': auth, 'rebuild': ?rebuild}),
        onSendProgress: onSendProgress,
      );
      final body = res.data;
      if (body is Map) return body.cast<String, dynamic>();
      return const {};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  // ------------------------------------------------------------------------------------------
  // Interceptor

  Future<void> _onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (options.extra['auth'] != false && _tokens != null) {
      // Renew a little early so a request never leaves with an expired token.
      if (_tokens!.accessTokenExpiresAt.difference(_clock()) < const Duration(seconds: 30)) await refreshAccessToken();
      final token = _tokens?.accessToken;
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  Future<void> _onError(DioException error, ErrorInterceptorHandler handler) async {
    final options = error.requestOptions;
    final response = error.response;
    if (response?.statusCode != 401 || options.extra['auth'] == false || options.extra['retried'] == true || _tokens == null) {
      return handler.next(error);
    }
    final problem = ApiException.fromDio(error);
    if (problem.code != 'token_expired') {
      // The account was deactivated or signed out everywhere: renewing won't help.
      await _endSession(problem.message);
      return handler.next(error);
    }
    final fresh = await refreshAccessToken();
    if (fresh == null) return handler.next(error);
    options.extra['retried'] = true;
    options.headers['Authorization'] = 'Bearer $fresh';
    final rebuild = options.extra['rebuild'];
    if (rebuild is FormData Function()) options.data = rebuild();
    try {
      handler.resolve(await _dio.fetch<Object?>(options));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  static Map<String, Object?>? _clean(Map<String, Object?>? query) {
    if (query == null) return null;
    return {
      for (final e in query.entries)
        if (e.value != null && e.value != '') e.key: e.value is DateTime ? (e.value! as DateTime).toUtc().toIso8601String() : e.value,
    };
  }

  static String? _filenameFrom(String? disposition) {
    if (disposition == null) return null;
    final star = RegExp(r"filename\*=UTF-8''([^;]+)", caseSensitive: false).firstMatch(disposition);
    if (star != null) return Uri.decodeComponent(star.group(1)!);
    final plain = RegExp(r'filename="?([^";]+)"?', caseSensitive: false).firstMatch(disposition);
    return plain?.group(1);
  }

  static DioMediaType _mediaType(String? filename) {
    final ext = (filename ?? '').split('.').last.toLowerCase();
    return switch (ext) {
      'png' => DioMediaType('image', 'png'),
      'jpg' || 'jpeg' => DioMediaType('image', 'jpeg'),
      'webp' => DioMediaType('image', 'webp'),
      'csv' => DioMediaType('text', 'csv'),
      _ => DioMediaType('application', 'octet-stream'),
    };
  }

  /// Closes the client (tests).
  void close() {
    _dio.close(force: true);
    _ended.close();
  }
}
