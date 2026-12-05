import 'dart:convert';

import 'package:dio/dio.dart';

/// An error from the SkillHive API (`{ "error": { code, message, details } }`), or a network
/// failure, in a form the apps can show as is: [message] is written for people.
class ApiException implements Exception {
  const ApiException({required this.code, required this.message, this.status, this.details});

  /// The HTTP status, or null when the server wasn't reached.
  final int? status;

  /// A stable code such as `validation_failed`, `token_expired` or `network`.
  final String code;
  final String message;
  final Object? details;

  bool get isNetwork => status == null;

  /// For `validation_failed`: field path → message, e.g. `{"gcashReference": "Enter the GCash reference number."}`.
  Map<String, String> get fieldErrors {
    final list = details;
    if (code != 'validation_failed' || list is! List) return const {};
    return {
      for (final issue in list)
        if (issue is Map && issue['path'] is String && issue['message'] is String) issue['path'] as String: issue['message'] as String,
    };
  }

  /// The message with the first field problem, for a single-line error under a form.
  String get displayMessage {
    final fields = fieldErrors;
    if (fields.isEmpty) return message;
    final first = fields.entries.first;
    return first.key.isEmpty ? first.value : '${first.value} (${first.key})';
  }

  factory ApiException.fromDio(DioException e) {
    final response = e.response;
    if (response == null) {
      final timedOut = e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout;
      return ApiException(
        code: timedOut ? 'timeout' : 'network',
        message: timedOut
            ? 'The SkillHive server is taking too long to answer. Try again in a moment.'
            : "Can't reach the SkillHive server. Check your connection (and Tailscale, for the admin app).",
      );
    }
    var data = response.data;
    if (data is List<int>) {
      try {
        data = jsonDecode(utf8.decode(data));
      } catch (_) {
        data = null;
      }
    } else if (data is String && data.isNotEmpty) {
      try {
        data = jsonDecode(data);
      } catch (_) {}
    }
    final error = data is Map ? data['error'] : null;
    if (error is Map && error['code'] is String) {
      return ApiException(
        status: response.statusCode,
        code: error['code'] as String,
        message: (error['message'] as String?) ?? 'Something went wrong.',
        details: error['details'],
      );
    }
    return ApiException(
      status: response.statusCode,
      code: 'http_${response.statusCode}',
      message: 'The server answered with an error (${response.statusCode}). Please try again.',
    );
  }

  @override
  String toString() => 'ApiException($status $code: $message)';
}
