import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'app/app.dart';
import 'app/config.dart';
import 'app/platform.dart';
import 'app/session.dart';
import 'app/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  final api = HiveApi(serverUrl: AppConfig.apiUrl, tokenStore: SecureTokenStore(AppConfig.sessionKey));
  runApp(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        apiProvider.overrideWithValue(api),
        preferencesProvider.overrideWithValue(preferences),
        linkSourceProvider.overrideWithValue(AppLinkSource()),
      ],
      child: const SkillHiveApp(),
    ),
  );
}
