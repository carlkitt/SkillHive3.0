import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/providers.dart';
import '../widgets/common.dart';

class _Place {
  const _Place(this.label, this.icon, this.selectedIcon, this.path, {this.public = false});
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String path;
  final bool public;
}

const _places = [
  _Place('Home', Icons.hexagon_outlined, Icons.hexagon_rounded, '/home', public: true),
  _Place('Bookings', Icons.event_note_outlined, Icons.event_note_rounded, '/bookings'),
  _Place('HiveChat', Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, '/chat'),
  _Place('Leaderboard', Icons.emoji_events_outlined, Icons.emoji_events_rounded, '/leaderboard'),
  _Place('Profile', Icons.person_outline_rounded, Icons.person_rounded, '/profile'),
];

/// Which of the five places a path belongs to.
int placeFor(String location) {
  if (location.startsWith('/bookings') || location.startsWith('/booked')) return 1;
  if (location.startsWith('/chat')) return 2;
  if (location.startsWith('/leaderboard')) return 3;
  for (final p in ['/profile', '/shop', '/inventory', '/settings', '/apply-tutor', '/wallet', '/notifications']) {
    if (location.startsWith(p)) return 4;
  }
  return 0;
}

/// The five places: a bottom bar on phones, a side rail (with the Honey balance and Top up) on
/// windows 840 px and wider.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  void _go(BuildContext context, WidgetRef ref, int index) {
    final place = _places[index];
    if (!place.public && !requireAccount(context, ref, 'Log in to see your ${place.label.toLowerCase()}.')) return;
    final me = ref.read(meProvider);
    // A tutor's Home opens on "Your hive".
    context.go(index == 0 && me?.isTutor == true ? '/hive' : place.path);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = placeFor(location);
    final unreadChats = ref.watch(meProvider) == null
        ? 0
        : (ref.watch(conversationsProvider).value ?? const []).fold<int>(0, (sum, c) => sum + c.unread);

    Widget icon(_Place p, {bool selected = false}) {
      final i = Icon(selected ? p.selectedIcon : p.icon);
      return p.path == '/chat' && unreadChats > 0 ? Badge.count(count: unreadChats, child: i) : i;
    }

    if (!isWide(context)) {
      return Scaffold(
        body: child,
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => _go(context, ref, i),
          destinations: [
            for (final p in _places)
              NavigationDestination(key: ValueKey('nav-${p.path.substring(1)}'), icon: icon(p), selectedIcon: icon(p, selected: true), label: p.label),
          ],
        ),
      );
    }

    final extended = MediaQuery.sizeOf(context).width >= 1200;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: extended,
            minExtendedWidth: 220,
            selectedIndex: index,
            onDestinationSelected: (i) => _go(context, ref, i),
            labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: extended ? HiveBrand.logoFull(width: 150) : HiveBrand.logoMark(size: 40),
            ),
            trailingAtBottom: true,
            trailing: const Padding(padding: EdgeInsets.only(bottom: 20), child: _RailWallet()),
            destinations: [
              for (final p in _places)
                NavigationRailDestination(
                  // The rail shows one of the two, so both carry the key (tests tap it either way).
                  icon: KeyedSubtree(key: ValueKey('nav-${p.path.substring(1)}'), child: icon(p)),
                  selectedIcon: KeyedSubtree(key: ValueKey('nav-${p.path.substring(1)}'), child: icon(p, selected: true)),
                  label: Text(p.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// The Honey balance and Top up at the foot of the rail.
class _RailWallet extends ConsumerWidget {
  const _RailWallet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null) {
      return FilledButton(onPressed: () => ref.read(sessionProvider.notifier).showLogin(), child: const Text('Log in'));
    }
    return Container(
      width: 120,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: HiveColors.honeySoft, borderRadius: BorderRadius.circular(14)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Honey', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: HiveColors.propolis)),
          const SizedBox(height: 2),
          HoneyAmount(me.wallet.balance, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: HiveColors.propolis)),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 36)),
              onPressed: () => context.go('/wallet'),
              child: const Text('Top up'),
            ),
          ),
        ],
      ),
    );
  }
}
