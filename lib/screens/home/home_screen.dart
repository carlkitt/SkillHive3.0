import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/live_events.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../profile/missions.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final categories = ref.watch(categoriesProvider);
    final featured = ref.watch(featuredTutorsProvider);
    final missions = me == null ? null : ref.watch(missionsProvider).value;

    return Scaffold(
      floatingActionButton: me == null ? null : MissionBee(claimable: missions?.claimable ?? 0),
      body: SafeArea(
        child: PageBody(
          maxWidth: 900,
          onRefresh: () async {
            ref.invalidate(categoriesProvider);
            ref.invalidate(featuredTutorsProvider);
            if (me != null) ref.invalidate(missionsProvider);
          },
          children: [
            if (me?.isTutor == true) const Padding(padding: EdgeInsets.only(top: 8), child: HiveSwitch(hive: false)),
            HomeHeader(progress: missions?.progress),
            const SizedBox(height: 16),
            _SearchBox(onTap: () => context.push('/search')),
            SectionTitle('Pick a hive', action: 'Search', onAction: () => context.push('/search')),
            AsyncView(
              value: categories,
              onRetry: () => ref.invalidate(categoriesProvider),
              builder: (list) => list.isEmpty
                  ? const EmptyView(icon: Icons.hexagon_outlined, title: 'No categories yet')
                  : Honeycomb(categories: list),
            ),
            const SectionTitle('Featured tutors'),
            AsyncView(
              value: featured,
              onRetry: () => ref.invalidate(featuredTutorsProvider),
              builder: (tutors) => tutors.isEmpty
                  ? Text('Tutors appear here once they open sessions.', style: Theme.of(context).textTheme.bodyMedium)
                  : SizedBox(
                      height: 178,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: tutors.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => TutorTile(tutors[i]),
                      ),
                    ),
            ),
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }
}

/// Learn ↔ Your hive, for tutors (who learn too).
class HiveSwitch extends StatelessWidget {
  const HiveSwitch({super.key, required this.hive});

  final bool hive;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: false, label: Text('Learn'), icon: Icon(Icons.school_rounded)),
          ButtonSegment(value: true, label: Text('Your hive'), icon: Icon(Icons.hive_rounded)),
        ],
        selected: {hive},
        onSelectionChanged: (s) => context.go(s.first ? '/hive' : '/home'),
      ),
    );
  }
}

/// Greeting, level and XP, the Honey balance, the cart and the bell.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key, this.progress});

  final LevelProgress? progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final me = ref.watch(meProvider);
    if (me == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            HiveBrand.logoMark(size: 40),
            const SizedBox(width: 12),
            Expanded(child: Text('Find a tutor from your school', style: theme.textTheme.titleLarge)),
            FilledButton(onPressed: () => ref.read(sessionProvider.notifier).showLogin(), child: const Text('Log in')),
          ],
        ),
      );
    }
    final unread = ref.watch(unreadNotificationsProvider);
    final p = progress;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          InkWell(onTap: () => context.go('/profile'), customBorder: const CircleBorder(), child: PersonAvatar.of(me.person, size: 48)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hi, ${me.person.fullName.split(' ').first}!', style: theme.textTheme.titleLarge, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Row(
                  children: [
                    StatusChip('Level ${p?.level ?? me.person.level}', color: HiveColors.honey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: p?.label ?? '${me.xp} XP',
                        child: LinearProgressIndicator(
                          value: p?.fraction ?? 0,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(3),
                          color: HiveColors.honey,
                          backgroundColor: HiveColors.honeySoft,
                          semanticsLabel: 'Level progress: ${p?.label ?? '${me.xp} XP'}',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ActionChip(
            key: const ValueKey('home-balance'),
            avatar: const HoneyIcon(),
            label: Text(HiveFormat.count(me.wallet.balance)),
            tooltip: 'Honey balance: top up',
            onPressed: () => context.go('/wallet'),
          ),
          IconButton(tooltip: 'HiveCart', onPressed: () => context.push('/cart'), icon: const Icon(Icons.shopping_basket_outlined)),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.push('/notifications'),
            icon: unread > 0 ? Badge.count(count: unread, child: const Icon(Icons.notifications_outlined)) : const Icon(Icons.notifications_outlined),
          ),
        ],
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(HiveTheme.radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(HiveTheme.radius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Search skills, sessions or tutors',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Pick a hive" category picker: hexagons laid out as a honeycomb.
class Honeycomb extends StatelessWidget {
  const Honeycomb({super.key, required this.categories});

  final List<Category> categories;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final cols = maxW >= 700 ? 5 : (maxW >= 420 ? 4 : 3);
        // Odd rows sit half a cell to the right, so a row is cols + ½ cells wide; centred.
        final cell = (maxW / (cols + 0.5)).clamp(0.0, 144.0);
        final w = cell - 4;
        final h = w * 1.1;
        final inset = (maxW - cell * (cols + 0.5)) / 2;
        final rows = <List<Category>>[];
        for (var i = 0; i < categories.length; i += cols) {
          rows.add(categories.sublist(i, (i + cols).clamp(0, categories.length)));
        }
        final height = rows.isEmpty ? 0.0 : h + (rows.length - 1) * h * 0.78;
        return SizedBox(
          height: height,
          child: Stack(
            children: [
              for (var r = 0; r < rows.length; r++)
                for (var c = 0; c < rows[r].length; c++)
                  Positioned(
                    left: inset + c * cell + (r.isOdd ? cell / 2 : 0),
                    top: r * h * 0.78,
                    width: w,
                    height: h,
                    child: _HexCell(category: rows[r][c]),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _HexCell extends StatelessWidget {
  const _HexCell({required this.category});

  final Category category;

  @override
  Widget build(BuildContext context) {
    final color = category.color;
    return Semantics(
      button: true,
      label: category.name,
      child: ClipPath(
        clipper: const HexagonClipper(cornerRadius: 10),
        child: Material(
          color: color.withValues(alpha: 0.16),
          child: InkWell(
            onTap: () => context.push('/category/${category.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(categoryIcon(category.icon), color: color, size: 30),
                  const SizedBox(height: 6),
                  Text(
                    category.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
