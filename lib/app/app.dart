import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'live_events.dart';
import 'platform.dart';
import 'router.dart';
import 'settings.dart';
import 'updates.dart';

class SkillHiveApp extends ConsumerStatefulWidget {
  const SkillHiveApp({super.key});

  @override
  ConsumerState<SkillHiveApp> createState() => _SkillHiveAppState();
}

class _SkillHiveAppState extends ConsumerState<SkillHiveApp> {
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    final source = ref.read(linkSourceProvider);
    _links = source.links.listen(_open);
    source.initial().then((uri) {
      if (uri != null) _open(uri);
    });
    // Starts asking the server for a newer SkillHive: now, and every hour while the app is open.
    ref.read(updatesProvider);
  }

  /// skillhive://wallet?topup=... (from the GCash return page) opens that top-up.
  void _open(Uri uri) {
    final route = routeForLink(uri);
    if (route != null && mounted) ref.read(routerProvider).go(route);
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(liveEventsProvider); // the socket follows the session
    return MaterialApp.router(
      title: 'SkillHive',
      debugShowCheckedModeBanner: false,
      theme: HiveTheme.light(),
      darkTheme: HiveTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      scaffoldMessengerKey: messengerKey,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
