import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'router.dart';

class AdminApp extends ConsumerWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'SkillHive Admin',
      debugShowCheckedModeBanner: false,
      theme: HiveTheme.light(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
