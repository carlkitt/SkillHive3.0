import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/admin_pages.dart';
import '../app/live_events.dart';
import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';

/// The signed-in frame: sidebar with red counts, top bar, the page, and live pop-ups.
class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveEventsProvider); // connects the admin socket while the shell is shown
    final dashboard = ref.watch(dashboardProvider).value;
    final current = AdminPage.forPath(location) ?? AdminPage.dashboard;

    return Scaffold(
      body: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Sidebar(current: current, dashboard: dashboard),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TopBar(connected: live.connected),
                    Expanded(child: child),
                  ],
                ),
              ),
            ],
          ),
          const Positioned(top: 64, right: 20, child: _AlertStack()),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.current, required this.dashboard});

  final AdminPage current;
  final Dashboard? dashboard;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      width: 248,
      color: HiveColors.propolis,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                HiveBrand.logoMark(size: 32),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SkillHive', overflow: TextOverflow.ellipsis, style: text.titleLarge?.copyWith(color: HiveColors.white)),
                      Text('Admin', style: text.labelSmall?.copyWith(color: HiveColors.pollen)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: ListView(
              children: [
                for (final page in AdminPage.values)
                  _SidebarItem(
                    page: page,
                    selected: page == current,
                    badge: page.badge(dashboard),
                    live: page == AdminPage.sessions ? (dashboard?.liveSessions ?? 0) : 0,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({required this.page, required this.selected, required this.badge, required this.live});

  final AdminPage page;
  final bool selected;
  final int badge;
  final int live;

  @override
  Widget build(BuildContext context) {
    final color = selected ? HiveColors.white : HiveColors.cloud.withValues(alpha: 0.78);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        selected: selected,
        button: true,
        label: '${page.label}${badge > 0 ? ', $badge waiting' : ''}${live > 0 ? ', $live live' : ''}',
        excludeSemantics: true,
        child: Material(
          color: selected ? HiveColors.honey.withValues(alpha: 0.18) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: selected ? const BorderSide(color: HiveColors.honey) : BorderSide.none,
          ),
          child: InkWell(
            key: ValueKey('nav-${page.name}'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => context.go(page.path),
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(page.icon, size: 18, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(page.label, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color)),
                  ),
                  if (live > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: HiveColors.leaf, borderRadius: BorderRadius.circular(999)),
                      child: Text('$live live', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: HiveColors.white)),
                    ),
                  CountBadge(badge, key: ValueKey('badge-${page.name}')),
                  const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.connected});

  final ValueListenable<bool> connected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final user = ref.watch(sessionProvider).user;
    final unread = ref.watch(notificationsProvider(1)).value?.unread ?? 0;

    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(color: scheme.surface, border: Border(bottom: BorderSide(color: scheme.outline))),
      child: Row(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: connected,
            builder: (context, up, _) => Tooltip(
              message: up ? 'New requests appear as they arrive.' : 'Trying to reconnect; lists still refresh every minute.',
              child: Row(
                children: [
                  Icon(Icons.circle, size: 10, color: up ? HiveColors.leaf : HiveColors.ember),
                  const SizedBox(width: 6),
                  Text(up ? 'Live' : 'Reconnecting…', style: text.labelMedium),
                ],
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: unread > 0 ? '$unread unread notifications' : 'Notifications',
            onPressed: () => context.go(AdminPage.notifications.path),
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_none)),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Account',
            onSelected: (v) async {
              if (v == 'logout') await ref.read(sessionProvider.notifier).logout();
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'logout', child: Text('Log out'))],
            child: Row(
              children: [
                HexAvatar(initials: user?.profile.initials ?? 'A', size: 30, borderColor: null),
                const SizedBox(width: 8),
                Text(user?.fullName ?? 'Admin', style: text.labelLarge),
                const Icon(Icons.expand_more),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Live pop-ups in the top-right corner; each opens its page and closes by itself.
class _AlertStack extends ConsumerWidget {
  const _AlertStack();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(alertsProvider);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final a in alerts)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Material(
                key: ValueKey('alert-${a.id}'),
                elevation: 6,
                borderRadius: BorderRadius.circular(14),
                color: a.urgent ? HiveColors.honeySoft : Theme.of(context).colorScheme.surface,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    ref.read(alertsProvider.notifier).dismiss(a.id);
                    context.go(a.route);
                  },
                  child: Container(
                    width: 340,
                    padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: a.urgent ? HiveColors.honey : Theme.of(context).colorScheme.outline),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(a.urgent ? Icons.payments_outlined : Icons.notifications_active_outlined, color: a.urgent ? HiveColors.propolis : HiveColors.lavender),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.title, style: text.titleSmall),
                              const SizedBox(height: 2),
                              Text(a.body, style: text.bodyMedium),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Dismiss',
                          iconSize: 18,
                          onPressed: () => ref.read(alertsProvider.notifier).dismiss(a.id),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
