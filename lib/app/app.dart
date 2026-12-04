import 'package:flutter/material.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'setup_check_screen.dart';

class SkillHiveApp extends StatelessWidget {
  const SkillHiveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SkillHive',
      debugShowCheckedModeBanner: false,
      theme: HiveTheme.light(),
      darkTheme: HiveTheme.dark(),
      themeMode: ThemeMode.system,
      // Phase 0 placeholder; the router and real screens arrive in Phase 10.
      home: const SetupCheckScreen(),
    );
  }
}
