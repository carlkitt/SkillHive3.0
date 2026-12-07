import 'package:flutter/foundation.dart';

/// Build settings (`flutter build apk --dart-define=API_URL=https://...`).
abstract final class AppConfig {
  static const _apiUrl = String.fromEnvironment('API_URL');

  /// The public API: the Tailscale Funnel address in a real build. Without API_URL a debug build
  /// talks to a dev server on this PC (the Android emulator reaches it at 10.0.2.2).
  static String get apiUrl {
    if (_apiUrl.isNotEmpty) return _apiUrl;
    return defaultTargetPlatform == TargetPlatform.android ? 'http://10.0.2.2:4000' : 'http://127.0.0.1:4000';
  }

  /// Where the session is kept (Android Keystore / Windows credential store).
  static const sessionKey = 'skillhive_session';

  /// Phones get a bottom bar; wider windows a side rail and two panes.
  static const wideLayout = 840.0;
}
