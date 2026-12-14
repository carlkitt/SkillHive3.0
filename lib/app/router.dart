import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../screens/auth/auth_screens.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/booking/booked_screen.dart';
import '../screens/booking/bookings_screen.dart';
import '../screens/booking/cart_screen.dart';
import '../screens/booking/session_screen.dart';
import '../screens/chat/chat_screen.dart';
import '../screens/home/catalog_screens.dart';
import '../screens/home/home_screen.dart';
import '../screens/leaderboard_screen.dart';
import '../screens/live/call_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/profile/following_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/profile/settings_screen.dart';
import '../screens/profile/shop_screens.dart';
import '../screens/shell.dart';
import '../screens/tutor/apply_tutor_screen.dart';
import '../screens/tutor/cashout_screen.dart';
import '../screens/tutor/hive_screen.dart';
import '../screens/tutor/session_editor_screens.dart';
import '../screens/wallet/topup_screen.dart';
import '../screens/wallet/wallet_screen.dart';
import 'session.dart';

/// Paths a guest may open (the catalog); everything else needs an account.
bool isPublicPath(String path) =>
    path == '/home' || path == '/search' || path.startsWith('/category/') || path.startsWith('/session/') || path.startsWith('/tutor/');

const _outside = {'/starting', '/login', '/signup', '/signup/status', '/change-password'};

Page<void> _page(GoRouterState state, Widget child) => NoTransitionPage(key: state.pageKey, child: child);

/// Routes follow the session: starting → splash, signed out → login (and sign-up), guest → the
/// catalog, forced password change → that page, signed in → everything.
final routerProvider = Provider<GoRouter>((ref) {
  // Only what routing depends on: a refresh re-runs the redirect and rebuilds the pages, so a
  // wallet or points update must not cause one (it re-created the open call screen).
  (SessionStatus, bool) routing(SessionState s) => (s.status, s.me?.isTutor == true);
  final changes = ValueNotifier<(SessionStatus, bool)>(routing(ref.read(sessionProvider)));
  ref.listen(sessionProvider.select(routing), (_, next) => changes.value = next);

  final router = GoRouter(
    initialLocation: '/home',
    refreshListenable: changes,
    redirect: (context, state) {
      final here = state.matchedLocation;
      final s = ref.read(sessionProvider);
      return switch (s.status) {
        SessionStatus.starting => here == '/starting' ? null : '/starting',
        SessionStatus.signedOut => (here == '/login' || here.startsWith('/signup')) ? null : '/login',
        SessionStatus.guest => (isPublicPath(here) || here.startsWith('/signup')) ? null : '/home',
        SessionStatus.mustChangePassword => here == '/change-password' ? null : '/change-password',
        SessionStatus.signedIn => _outside.contains(here) ? (s.me?.isTutor == true ? '/hive' : '/home') : null,
      };
    },
    routes: [
      GoRoute(path: '/starting', builder: (_, _) => const StartingScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/signup',
        builder: (_, _) => const SignupScreen(),
        routes: [GoRoute(path: 'status', builder: (_, _) => const SignupStatusScreen())],
      ),
      GoRoute(path: '/change-password', builder: (_, _) => const ChangePasswordScreen()),
      GoRoute(path: '/call/:slotId', builder: (_, s) => CallScreen(slotId: s.pathParameters['slotId']!)),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/home', pageBuilder: (_, s) => _page(s, const HomeScreen())),
          GoRoute(
            path: '/hive',
            pageBuilder: (_, s) => _page(s, const HiveScreen()),
            routes: [
              GoRoute(path: 'new-session', builder: (_, _) => const NewSessionScreen()),
              GoRoute(path: 'session/:id/slots', builder: (_, s) => AddSlotsScreen(sessionId: s.pathParameters['id']!)),
              GoRoute(path: 'session/:id/pictures', builder: (_, s) => SessionPicturesScreen(sessionId: s.pathParameters['id']!)),
              GoRoute(path: 'slot/:id', builder: (_, s) => SlotBookingsScreen(slotId: s.pathParameters['id']!)),
              GoRoute(path: 'cashout', builder: (_, _) => const CashoutScreen()),
            ],
          ),
          GoRoute(path: '/category/:id', builder: (_, s) => CategoryScreen(categoryId: s.pathParameters['id']!)),
          GoRoute(path: '/search', builder: (_, s) => SearchScreen(initial: s.uri.queryParameters['q'] ?? '')),
          GoRoute(path: '/session/:id', builder: (_, s) => SessionScreen(sessionId: s.pathParameters['id']!)),
          GoRoute(path: '/tutor/:id', builder: (_, s) => TutorScreen(tutorId: s.pathParameters['id']!)),
          GoRoute(path: '/cart', builder: (_, _) => const CartScreen()),
          GoRoute(path: '/booked/:id', builder: (_, s) => BookedScreen(bookingId: s.pathParameters['id']!)),
          GoRoute(path: '/bookings', pageBuilder: (_, s) => _page(s, const BookingsScreen())),
          GoRoute(
            path: '/wallet',
            builder: (_, _) => const WalletScreen(),
            routes: [GoRoute(path: 'topup/:ref', builder: (_, s) => TopupScreen(reference: s.pathParameters['ref']!))],
          ),
          GoRoute(
            path: '/chat',
            pageBuilder: (_, s) => _page(s, const ChatScreen()),
            routes: [
              GoRoute(path: 'add', builder: (_, _) => const AddFriendScreen()),
              GoRoute(path: ':id', pageBuilder: (_, s) => _page(s, ChatScreen(selectedId: s.pathParameters['id']))),
            ],
          ),
          GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
          GoRoute(path: '/leaderboard', pageBuilder: (_, s) => _page(s, const LeaderboardScreen())),
          GoRoute(
            path: '/profile',
            pageBuilder: (_, s) => _page(s, const ProfileScreen()),
            routes: [GoRoute(path: 'following', builder: (_, _) => const FollowingScreen())],
          ),
          GoRoute(path: '/shop', builder: (_, _) => const ShopScreen()),
          GoRoute(path: '/inventory', builder: (_, _) => const InventoryScreen()),
          GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
          GoRoute(path: '/apply-tutor', builder: (_, _) => const ApplyTutorScreen()),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    changes.dispose();
  });
  return router;
});
