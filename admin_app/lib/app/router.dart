import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../pages/auth_pages.dart';
import '../pages/shell.dart';
import 'admin_pages.dart';
import 'session.dart';

/// Routes follow the session: starting → splash, signed out → login, forced password change →
/// that page, signed in → the shell with every admin page.
final routerProvider = Provider<GoRouter>((ref) {
  final session = ValueNotifier<SessionState>(ref.read(sessionProvider));
  ref.listen(sessionProvider, (_, next) => session.value = next);

  final router = GoRouter(
    initialLocation: AdminPage.dashboard.path,
    refreshListenable: session,
    redirect: (context, state) {
      final here = state.matchedLocation;
      const outside = {'/starting', '/login', '/change-password'};
      return switch (session.value.status) {
        SessionStatus.starting => here == '/starting' ? null : '/starting',
        SessionStatus.signedOut => here == '/login' ? null : '/login',
        SessionStatus.mustChangePassword => here == '/change-password' ? null : '/change-password',
        SessionStatus.signedIn => outside.contains(here) ? AdminPage.dashboard.path : null,
      };
    },
    routes: [
      GoRoute(path: '/starting', builder: (_, _) => const StartingPage()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/change-password', builder: (_, _) => const ChangePasswordPage()),
      ShellRoute(
        builder: (context, state, child) => AdminShell(location: state.matchedLocation, child: child),
        routes: [
          for (final page in AdminPage.values)
            GoRoute(path: page.path, pageBuilder: (_, _) => NoTransitionPage(key: ValueKey(page), child: page.build())),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    session.dispose();
  });
  return router;
});
