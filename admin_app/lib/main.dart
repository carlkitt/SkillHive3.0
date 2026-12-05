import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'app/admin_app.dart';
import 'app/config.dart';
import 'app/live_events.dart';
import 'app/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final toasts = await WindowsToasts.create();
  final api = HiveApi(serverUrl: AdminConfig.apiUrl, tokenStore: SecureTokenStore(AdminConfig.sessionKey));
  runApp(
    ProviderScope(
      // A failed load shows its error with "Try again" instead of retrying on its own.
      retry: (_, _) => null,
      overrides: [apiProvider.overrideWithValue(api), desktopToastsProvider.overrideWithValue(toasts)],
      child: const AdminApp(),
    ),
  );
}
