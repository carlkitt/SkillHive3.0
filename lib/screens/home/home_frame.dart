import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/live_events.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_3d.dart';
import '../../widgets/hive_look.dart';
import '../profile/missions.dart';

/// Home and Your hive sit under the honey bar of the Home design: search, the streak and level,
/// Honey, the cart, the bell and you, with honey dripping from its edge over the page.
class HomeFrame extends StatelessWidget {
  const HomeFrame({super.key, required this.body, this.floatingActionButton, this.phoneHeader, this.phoneSearch});

  /// The page under the bar. Start it [topGap] down so the drips hang over empty page first.
  final Widget body;
  final Widget? floatingActionButton;

  /// On phones, in place of the logo and the search: a page's own [HoneyPageBar].
  final Widget? phoneHeader;

  /// On phones, in place of the search under the logo: a page's own switch (Bookings).
  final Widget? phoneSearch;

  /// Space between the bar and the first card.
  static double topGap(BuildContext context) => isWide(context) ? 34 : 18;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final phone = !isWide(context);
    return Scaffold(
      backgroundColor: look.page,
      floatingActionButton: floatingActionButton,
      body: Column(
        children: [
          Entrance(child: phone ? phoneHeader ?? _PhoneHeader(under: phoneSearch) : const _TopBar()),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: MediaQuery.removePadding(context: context, removeTop: true, child: body)),
                Positioned(left: 0, right: 0, top: 0, height: phone ? 150 : 180, child: HoneyDrips(wide: !phone)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The bars

/// Windows 840 px and wider: one 68 px honey bar beside the sidebar, a bee flying across it
/// behind the search, your streak and level, Honey, the bell and you.
class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Container(
      height: 68,
      color: HiveLook.honey,
      child: Stack(
        children: [
          const Positioned.fill(child: BarBee()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: LayoutBuilder(
              builder: (context, box) {
                // The search and the middle share what the buttons leave; the search stops at 420.
                final buttons = me == null ? 110.0 : 250.0;
                final search = (160 + (box.maxWidth - buttons - 160 - 40) / 2).clamp(160.0, 420.0);
                return Row(
                  children: [
                    SizedBox(width: search, child: const _SearchField(height: 40, fontSize: 13, iconSize: 19)),
                    const SizedBox(width: 20),
                    const Expanded(child: SizedBox(height: 68, child: _BarDecorations())),
                    const SizedBox(width: 20),
                    if (me == null)
                      const _LogInButton()
                    else ...[
                      const HoneyBalance(height: 36),
                      const SizedBox(width: 8),
                      const _BellButton(ping: false),
                      const SizedBox(width: 8),
                      MeHexButton(me: me, width: 36),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Phones: the logo and the buttons, the search (or [under]) below them; the status bar sits on
/// the honey.
class _PhoneHeader extends ConsumerWidget {
  const _PhoneHeader({this.under});

  final Widget? under;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final top = MediaQuery.paddingOf(context).top;
    // Below 400 px the buttons need the wordmark's room.
    final roomy = me == null || MediaQuery.sizeOf(context).width >= 400;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: ColoredBox(
        color: HiveLook.honey,
        child: Stack(
          children: [
            Positioned(left: 0, right: 0, top: top - 10, height: 110, child: const BarBee(phone: true)),
            Padding(
              padding: EdgeInsets.fromLTRB(16, top + 10, 12, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      // The buttons first; the wordmark shrinks into what is left.
                      Expanded(
                        child: Row(
                          children: [
                            Hex(width: 34, height: 39, color: HiveLook.propolis, child: HiveBrand.logoMark(size: 28)),
                            if (roomy) ...[
                              const SizedBox(width: 8),
                              const Flexible(
                                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: HiveWordmark(size: 19)),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (me == null)
                        const _LogInButton()
                      else ...[
                        const HoneyBalance(height: 34),
                        const _CartButton(),
                        const _BellButton(ping: true),
                        const SizedBox(width: 2),
                        MeHexButton(me: me, width: 34),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Padding(padding: const EdgeInsets.only(right: 4), child: under ?? const _SearchField(height: 44, fontSize: 14, iconSize: 20)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A phone page under the honey (Profile): Back, the page's title, then its own buttons.
class HoneyPageBar extends StatelessWidget {
  const HoneyPageBar({super.key, required this.title, required this.onBack, this.actions = const [], this.subtitle});

  final String title;
  final VoidCallback onBack;
  final List<Widget> actions;

  /// A small line under the title ("Programming · with Maria").
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Container(
        color: HiveLook.honey,
        padding: EdgeInsets.fromLTRB(12, top + 6, 12, 10),
        child: Row(
          children: [
            HoneyBarButton(tooltip: 'Back', icon: Icons.arrow_back_rounded, onPressed: onBack),
            const SizedBox(width: 6),
            Expanded(
              child: subtitle == null
                  ? Semantics(
                      header: true,
                      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveTitle(20, color: HiveLook.propolis)),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveTitle(18, color: HiveLook.propolis, height: 1.15)),
                        ),
                        Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF6B4A12))),
                      ],
                    ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// A 40 px square on the honey bar: a faint propolis tint (Back) or solid propolis (Settings).
class HoneyBarButton extends StatelessWidget {
  const HoneyBarButton({super.key, required this.tooltip, required this.icon, required this.onPressed, this.solid = false});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: solid ? HiveLook.propolis : HiveLook.propolis.withValues(alpha: 0.1),
        foregroundColor: solid ? HiveLook.honeyBright : HiveLook.propolis,
        fixedSize: const Size(40, 40),
        minimumSize: const Size(40, 40),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// What's on the bars

class _SearchField extends StatelessWidget {
  const _SearchField({required this.height, required this.fontSize, required this.iconSize});

  final double height;
  final double fontSize;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder();
    return Semantics(
      button: true,
      label: 'Search skills, sessions or tutors',
      onTap: () => context.push('/search'),
      excludeSemantics: true,
      child: Material(
        color: HiveLook.honeyCream,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () => context.push('/search'),
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: iconSize, color: HiveLook.honeyCreamText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Search skills, sessions or tutors',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: fontSize, color: HiveLook.honeyCreamText),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The middle of the wide bar: a few hexagons, and your streak and level.
class _BarDecorations extends ConsumerWidget {
  const _BarDecorations();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final overview = me == null ? null : ref.watch(missionsProvider).value;
    return LayoutBuilder(
      builder: (context, box) => ClipRect(
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Positioned.fill(child: ExcludeSemantics(child: CustomPaint(painter: _BarHexesPainter()))),
            if (me != null)
              Entrance(
                delay: const Duration(milliseconds: 300),
                child: _StreakLevelChip(me: me, overview: overview, short: box.maxWidth < 250),
              ),
          ],
        ),
      ),
    );
  }
}

class _BarHexesPainter extends CustomPainter {
  const _BarHexesPainter();

  /// (share of the width, then px, top, width, height, cream rather than propolis, opacity).
  static const _hexes = [
    (0.08, 0.0, 8.0, 22.0, 25.0, false, 0.10),
    (0.08, 12.0, 29.0, 22.0, 25.0, false, 0.15),
    (0.72, 0.0, 6.0, 18.0, 21.0, true, 0.35),
    (0.72, 10.0, 24.0, 26.0, 30.0, false, 0.13),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final dy = (size.height - 68) / 2;
    for (final h in _hexes) {
      final color = (h.$6 ? HiveLook.honeyCream : HiveLook.propolis).withValues(alpha: h.$7);
      canvas.drawPath(hexagonPath(Size(h.$4, h.$5)).shift(Offset(size.width * h.$1 + h.$2, h.$3 + dy)), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_BarHexesPainter old) => false;
}

/// "🔥 4-day streak | Lv 7 ▰▰▱": opens the missions.
class _StreakLevelChip extends StatelessWidget {
  const _StreakLevelChip({required this.me, required this.overview, required this.short});

  final Me me;
  final MissionsOverview? overview;

  /// Too narrow for the streak's words.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final p = overview?.progress;
    final streak = overview?.streak;
    final level = p?.level ?? me.person.level;
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HiveLook.propolis);
    final spoken = [if (streak != null) '${streak.days}-day streak', 'level $level', if (p != null) p.label].join(', ');
    return Semantics(
      button: true,
      label: 'Missions: $spoken',
      onTap: () => showMissionsSheet(context),
      excludeSemantics: true,
      child: Tooltip(
        message: 'Missions',
        child: Material(
          color: HiveLook.propolis.withValues(alpha: 0.1),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => showMissionsSheet(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 5, 14, 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Hex(
                    width: 26,
                    height: 30,
                    color: HiveLook.propolis,
                    child: Icon(streak == null ? Icons.flag_rounded : Icons.local_fire_department_rounded, size: 16, color: HiveLook.honeyBright),
                  ),
                  const SizedBox(width: 10),
                  if (streak != null && !short) ...[
                    Text('${streak.days}-day streak', style: style),
                    const SizedBox(width: 10),
                    Container(width: 1, height: 16, color: HiveLook.propolis.withValues(alpha: 0.25)),
                    const SizedBox(width: 10),
                  ],
                  Text('Lv $level', style: style),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 64,
                    child: StripedBar(
                      value: p?.fraction ?? 0,
                      height: 7,
                      track: HiveLook.honeyCream.withValues(alpha: 0.6),
                      stripeA: HiveLook.propolis,
                      stripeB: const Color(0xFF5A4224),
                      stripe: 5,
                    ),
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

/// Honey on hand; a tap opens the wallet to top up.
class HoneyBalance extends ConsumerWidget {
  const HoneyBalance({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balance = ref.watch(meProvider.select((m) => m?.wallet.balance)) ?? 0;
    final big = height > 34;
    return Semantics(
      button: true,
      label: 'Honey balance ${HiveFormat.count(balance)}. Top up',
      onTap: () => context.go('/wallet'),
      excludeSemantics: true,
      child: Tooltip(
        message: 'Honey balance: top up',
        child: Material(
          key: const ValueKey('home-balance'),
          color: HiveLook.propolis,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => context.go('/wallet'),
            child: Container(
              height: height,
              padding: EdgeInsets.fromLTRB(big ? 12 : 10, 0, big ? 6 : 4, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HoneyCoin(size: big ? 12 : 11),
                  const SizedBox(width: 6),
                  Text(HiveFormat.count(balance), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(width: 4),
                  const Icon(Icons.add_circle_rounded, size: 22, color: HiveLook.honey),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CartButton extends StatelessWidget {
  const _CartButton();

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'HiveCart',
    color: HiveLook.propolis,
    onPressed: () => context.push('/cart'),
    icon: const Icon(Icons.shopping_basket_outlined),
  );
}

class _BellButton extends ConsumerWidget {
  const _BellButton({required this.ping});

  /// The phone's bell pulses while there's something unread.
  final bool ping;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationsProvider);
    return IconButton(
      tooltip: 'Notifications',
      color: HiveLook.propolis,
      onPressed: () => context.push('/notifications'),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_none_rounded),
          if (unread > 0) Positioned(top: -7, right: -12, child: _BellCount(unread, ping: ping)),
        ],
      ),
    );
  }
}

class _BellCount extends StatelessWidget {
  const _BellCount(this.count, {required this.ping});

  final int count;
  final bool ping;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: HiveLook.bellRed,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: HiveLook.honey, width: 2),
      ),
      child: Text(count > 99 ? '99+' : '$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700, height: 1.2)),
    );
    if (!ping) return badge;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Ticking(
              builder: (context, seconds) => seconds == null
                  ? const SizedBox.shrink()
                  : ValueListenableBuilder<double>(
                      valueListenable: seconds,
                      builder: (context, s, _) {
                        if (s < 1) return const SizedBox.shrink();
                        final t = ((s - 1) % 1.8) / 1.8;
                        return Opacity(
                          opacity: 0.55 * (1 - t),
                          child: Transform.scale(
                            scale: 1 + 1.4 * t,
                            child: DecoratedBox(decoration: BoxDecoration(color: HiveLook.bellRed, borderRadius: BorderRadius.circular(9))),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
        badge,
      ],
    );
  }
}

/// You, in a propolis hexagon: opens Profile (the honey bars).
class MeHexButton extends StatelessWidget {
  const MeHexButton({super.key, required this.me, required this.width});

  final Me me;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Profile',
      child: Semantics(
        button: true,
        label: 'Your profile',
        onTap: () => context.go('/profile'),
        excludeSemantics: true,
        child: InkResponse(
          radius: width * 0.7,
          onTap: () => context.go('/profile'),
          child: Hex(
            width: width,
            height: width * 1.14,
            color: HiveLook.propolis,
            child: HexFace(id: me.id, initials: me.person.initials, name: me.person.fullName, avatarUrl: me.person.avatarUrl, width: width - 5),
          ),
        ),
      ),
    );
  }
}

class _LogInButton extends ConsumerWidget {
  const _LogInButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: HiveLook.propolis,
        foregroundColor: HiveLook.honeyBright,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: const StadiumBorder(),
      ),
      onPressed: () => ref.read(sessionProvider.notifier).showLogin(),
      child: const Text('Log in'),
    );
  }
}
