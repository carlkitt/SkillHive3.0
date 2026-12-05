/// Small readers for API JSON, so models stay one line per field and a missing optional field
/// never throws.
typedef Json = Map<String, dynamic>;

extension JsonRead on Json {
  String str(String key, [String fallback = '']) {
    final v = this[key];
    return v is String ? v : (v == null ? fallback : '$v');
  }

  String? optStr(String key) {
    final v = this[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  int integer(String key, [int fallback = 0]) {
    final v = this[key];
    return v is num ? v.toInt() : fallback;
  }

  int? optInt(String key) {
    final v = this[key];
    return v is num ? v.toInt() : null;
  }

  double number(String key, [double fallback = 0]) {
    final v = this[key];
    return v is num ? v.toDouble() : fallback;
  }

  double? optNumber(String key) {
    final v = this[key];
    return v is num ? v.toDouble() : null;
  }

  bool flag(String key, [bool fallback = false]) {
    final v = this[key];
    return v is bool ? v : fallback;
  }

  DateTime? date(String key) {
    final v = this[key];
    return v is String ? DateTime.tryParse(v) : null;
  }

  Json obj(String key) {
    final v = this[key];
    return v is Map ? v.cast<String, dynamic>() : const {};
  }

  Json? optObj(String key) {
    final v = this[key];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  List<Json> objs(String key) {
    final v = this[key];
    return v is List ? [for (final e in v) if (e is Map) e.cast<String, dynamic>()] : const [];
  }

  List<String> strs(String key) {
    final v = this[key];
    return v is List ? [for (final e in v) if (e != null) '$e'] : const [];
  }
}
