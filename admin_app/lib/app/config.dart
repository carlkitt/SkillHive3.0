/// Build settings (`flutter build windows --dart-define=API_URL=...`).
abstract final class AdminConfig {
  /// The admin listener: Tailscale Serve on the server PC, e.g.
  /// `https://skillhive-server.tail1234.ts.net:4011`. Defaults to a local API for development.
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://127.0.0.1:4001');

  /// Where the session is kept in the Windows credential store.
  static const sessionKey = 'skillhive_admin_session';
}
