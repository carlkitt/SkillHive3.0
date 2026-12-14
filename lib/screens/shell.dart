import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/settings.dart';
import '../data/providers.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/hive_3d.dart';
import '../widgets/hive_glow.dart';
import '../widgets/hive_look.dart';
import '../widgets/update_card.dart';

class _Place {
  const _Place(this.label, this.icon, this.selectedIcon, this.path, {this.why, this.short});
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String path;

  /// Why a guest must log in first; null for the places guests may open.
  final String? why;

  /// The label on the phone bar, when shorter.
  final String? short;

  String get key => 'nav-${path.substring(1)}';
}

const _places = [
  _Place('Home', Icons.home_outlined, Icons.home_rounded, '/home'),
  _Place('Bookings', Icons.event_outlined, Icons.event_rounded, '/bookings', why: 'Log in to see your bookings.'),
  _Place('HiveChat', Icons.forum_outlined, Icons.forum_rounded, '/chat', why: 'Log in to chat in HiveChat.'),
  _Place('Leaderboard', Icons.emoji_events_outlined, Icons.emoji_events_rounded, '/leaderboard', why: 'Log in to see the leaderboard.', short: 'Ranks'),
  _Place('Profile', Icons.person_outline_rounded, Icons.person_rounded, '/profile', why: 'Log in to see your profile.'),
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

/// A chat open on its own (not the list, not Add friend): on phones it takes the whole screen.
bool _isThread(String location) => location.startsWith('/chat/') && location != '/chat/add';

/// The frame of the Home design around every page: on windows 840 px and wider, the dark
/// sidebar with the five places; on phones, the Bookings design's dark bar with Home raised in
/// the middle as a hexagon and Profile, your face, at its end. A phone chat hides the bar.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  void _go(BuildContext context, WidgetRef ref, int index) {
    final place = _places[index];
    final why = place.why;
    if (why != null && !requireAccount(context, ref, why)) return;
    final me = ref.read(meProvider);
    // A tutor's Home opens on "Your hive".
    context.go(index == 0 && me?.isTutor == true ? '/hive' : place.path);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = placeFor(location);
    final me = ref.watch(meProvider);
    final signedIn = me != null;
    final muted = ref.watch(mutedChatsProvider);
    final unreadChats = signedIn
        ? (ref.watch(conversationsProvider).value ?? const []).fold<int>(0, (sum, c) => muted.contains(c.id) ? sum : sum + c.unread)
        : 0;

    if (!isWide(context)) {
      if (_isThread(location)) return Scaffold(body: child);
      // The pages on the Home design's cream (HomeFrame).
      final homePage = const {'/home', '/hive', '/bookings', '/chat', '/leaderboard', '/profile', '/wallet'}.contains(location);
      return Scaffold(
        // Beside the raised Home, the page shows through above the bar.
        backgroundColor: homePage ? HiveLook.of(context).page : null,
        body: Stack(fit: StackFit.expand, children: [child, const UpdateCardSlot(wide: false)]),
        bottomNavigationBar: _PhoneBar(index: index, me: me, unreadChats: unreadChats, onGo: (i) => _go(context, ref, i)),
      );
    }

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            children: [
              _Sidebar(
                index: index,
                extended: MediaQuery.sizeOf(context).width >= 1200,
                unreadChats: unreadChats,
                signedIn: signedIn,
                onGo: (i) => _go(context, ref, i),
                onLogIn: () => ref.read(sessionProvider.notifier).showLogin(),
              ),
              Expanded(child: child),
            ],
          ),
          // A newer SkillHive, when the server has one.
          const UpdateCardSlot(wide: true),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Wide windows

/// The dark sidebar: the logo, then the places, and at its foot a hive with a bee circling it;
/// 236 px from 1200 px windows, a narrow rail (without the hive) below.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.index,
    required this.extended,
    required this.unreadChats,
    required this.signedIn,
    required this.onGo,
    required this.onLogIn,
  });

  final int index;
  final bool extended;
  final int unreadChats;
  final bool signedIn;
  final ValueChanged<int> onGo;
  final VoidCallback onLogIn;

  /// Where the hive's corner of the sidebar starts, under the places.
  static const _hiveTop = 340.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: extended ? 236 : 88,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2E2110), Color(0xFF231709), Color(0xFF1A1107)],
            stops: [0, 0.55, 1],
          ),
        ),
        child: Stack(
          children: [
            // The hive needs room under the places: short windows go without it.
            if (extended)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, box) => box.maxHeight - _hiveTop < 170
                      ? const SizedBox.shrink()
                      : const Padding(padding: EdgeInsets.only(top: _hiveTop), child: SidebarHive()),
                ),
              ),
            SafeArea(
              right: false,
              child: ListView(
                primary: false,
                padding: EdgeInsets.symmetric(vertical: 20, horizontal: extended ? 14 : 10),
                children: [
                  Entrance(pop: true, child: _SidebarLogo(extended: extended)),
                  const SizedBox(height: 28),
                  for (var i = 0; i < _places.length; i++) ...[
                    if (i > 0) const SizedBox(height: 4),
                    Entrance(
                      slide: true,
                      delay: Duration(milliseconds: 50 * (i + 1)),
                      child: _SideItem(
                        key: ValueKey(_places[i].key),
                        place: _places[i],
                        selected: i == index,
                        extended: extended,
                        badge: i == 2 ? unreadChats : 0,
                        onTap: () => onGo(i),
                      ),
                    ),
                  ],
                  if (!signedIn) ...[
                    const SizedBox(height: 28),
                    Entrance(delay: const Duration(milliseconds: 300), child: _SideLogIn(extended: extended, onTap: onLogIn)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarLogo extends StatelessWidget {
  const _SidebarLogo({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'SkillHive',
      excludeSemantics: true,
      child: extended
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  LogoHex(width: 38),
                  SizedBox(width: 10),
                  Flexible(child: HiveWordmark(onDark: true)),
                ],
              ),
            )
          : const Center(child: LogoHex(width: 44)),
    );
  }
}

/// One place: honey when it is the open one, honey-tinted under the mouse.
class _SideItem extends StatefulWidget {
  const _SideItem({
    super.key,
    required this.place,
    required this.selected,
    required this.extended,
    required this.badge,
    required this.onTap,
  });

  final _Place place;
  final bool selected;
  final bool extended;
  final int badge;
  final VoidCallback onTap;

  @override
  State<_SideItem> createState() => _SideItemState();
}

class _SideItemState extends State<_SideItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.place;
    final selected = widget.selected;
    final extended = widget.extended;
    final fg = selected ? HiveLook.propolis : (_hover ? HiveLook.honeyBright : HiveLook.sand);
    final icon = Icon(selected ? p.selectedIcon : p.icon, size: 21, color: fg);
    // On the open place the count is propolis on the honey; elsewhere, red.
    final badge = widget.badge <= 0
        ? null
        : selected
        ? Container(
            constraints: const BoxConstraints(minWidth: 20),
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: HiveLook.propolis, borderRadius: BorderRadius.circular(10)),
            child: Text(
              widget.badge > 99 ? '99+' : '${widget.badge}',
              style: hiveText(11, weight: FontWeight.w600, color: HiveLook.honeyBright, height: 1),
            ),
          )
        : CountBadge(widget.badge, color: HiveLook.bellRed);
    final label = Text(
      p.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: hiveText(extended ? 14 : 11, weight: selected ? FontWeight.w700 : FontWeight.w600, color: fg, height: 1.2),
    );
    final content = extended
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                icon,
                const SizedBox(width: 12),
                Expanded(child: label),
                ?badge,
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(4, 9, 4, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    icon,
                    if (badge != null) Positioned(top: -7, right: -14, child: badge),
                  ],
                ),
                const SizedBox(height: 4),
                label,
              ],
            ),
          );
    return Semantics(
      button: true,
      selected: selected,
      label: widget.badge > 0 ? '${p.label}, ${widget.badge} unread' : p.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: Material(
        color: selected ? HiveLook.honey : (_hover ? HiveLook.honey.withValues(alpha: 0.12) : Colors.transparent),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          onHover: (v) => setState(() => _hover = v),
          hoverColor: Colors.transparent,
          splashColor: HiveLook.honey.withValues(alpha: 0.24),
          highlightColor: HiveLook.honey.withValues(alpha: 0.12),
          child: content,
        ),
      ),
    );
  }
}

/// Guests: Log in, under the places.
class _SideLogIn extends StatelessWidget {
  const _SideLogIn({required this.extended, required this.onTap});

  final bool extended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const ValueKey('nav-login'),
      style: FilledButton.styleFrom(
        backgroundColor: HiveLook.honey,
        foregroundColor: HiveLook.propolis,
        minimumSize: const Size(0, 44),
        padding: EdgeInsets.symmetric(horizontal: extended ? 16 : 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: hiveText(extended ? 14 : 12, weight: FontWeight.w700),
      ),
      onPressed: onTap,
      icon: extended ? const Icon(Icons.login_rounded, size: 19) : null,
      label: const Text('Log in', maxLines: 1),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Phones

/// Icons and labels on the dark phone bar.
const _barMuted = Color(0xFFC9BBA0);

/// The phone bar of the Bookings design: dark and rounded at the top, with Bookings, Ranks, Home
/// (raised in the middle as a honey-rimmed hexagon), HiveChat and Profile, which shows your face
/// once you're signed in. The open place sits on a honey pill under a glowing mark.
class _PhoneBar extends StatelessWidget {
  const _PhoneBar({required this.index, required this.me, required this.unreadChats, required this.onGo});

  final int index;

  /// Null for guests: Profile keeps its icon.
  final Me? me;
  final int unreadChats;
  final ValueChanged<int> onGo;

  /// How far the Home hexagon stands above the bar: its 68 px and its label, less the bar's
  /// pill, gap and label.
  static const _rise = 28.0;

  @override
  Widget build(BuildContext context) {
    final me = this.me;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    // One line of label: the bar and the Home column both grow with it.
    final line = scaler.scale(10) * 1.25;
    final bar = 9 + 30 + 3 + line + 4;
    final bottom = math.max(MediaQuery.paddingOf(context).bottom, 10.0);

    Widget place(int i, {int badge = 0, Widget Function(Color color)? glyph}) {
      final p = _places[i];
      return _BarItem(
        key: ValueKey(p.key),
        label: p.short ?? p.label,
        icon: p.icon,
        selectedIcon: p.selectedIcon,
        glyph: glyph,
        selected: index == i,
        height: bar,
        badge: badge,
        onTap: () => onGo(i),
      );
    }

    const round = BorderRadius.vertical(top: Radius.circular(24));
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Entrance(
        delay: const Duration(milliseconds: 200),
        child: SizedBox(
          height: _rise + bar + bottom,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: _rise,
                bottom: 0,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: round,
                    boxShadow: [BoxShadow(color: Color(0x2E2A1E0E), blurRadius: 24, offset: Offset(0, -8))],
                  ),
                  child: ClipRRect(borderRadius: round, child: CustomPaint(painter: _BarPainter(), child: SizedBox.expand())),
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                top: 0,
                bottom: bottom,
                // Ink on the places paints here, above the bar's fill.
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: place(1)),
                      Expanded(child: place(3)),
                      Expanded(child: _HomeHex(key: ValueKey(_places[0].key), selected: index == 0, onTap: () => onGo(0))),
                      Expanded(child: place(2, badge: unreadChats)),
                      Expanded(child: place(4, glyph: me == null ? null : (color) => _BarFace(me: me, rim: color))),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar's fill: propolis at an angle with a honey glow rising from below the middle, and a
/// faint light along its top edge.
class _BarPainter extends CustomPainter {
  const _BarPainter();

  static const _fill = Backdrop(
    degrees: 160,
    colors: [Color(0xFF36271A), Color(0xFF1D140A)],
    glows: [Glow(Color(0x47F5A524), x: 0.5, y: 1.2, rx: 0.4, ry: 1.2)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    _fill.paint(canvas, rect);
    // The design's inset 0 1px 0: the bar less itself moved down a pixel.
    final edge = Path()..addRRect(RRect.fromRectAndCorners(rect, topLeft: const Radius.circular(24), topRight: const Radius.circular(24)));
    canvas.drawPath(Path.combine(PathOperation.difference, edge, edge.shift(const Offset(0, 1))), Paint()..color = const Color(0x1FFFDC8C));
  }

  @override
  bool shouldRepaint(_BarPainter old) => false;
}

class _BarItem extends StatelessWidget {
  const _BarItem({
    super.key,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.height,
    required this.onTap,
    this.glyph,
    this.badge = 0,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Drawn in place of the icon, in the item's colour: your face, on Profile.
  final Widget Function(Color color)? glyph;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  /// Unread chats.
  final int badge;

  @override
  Widget build(BuildContext context) {
    final color = selected ? HiveLook.propolis : _barMuted;
    final symbol = glyph?.call(color) ?? Icon(selected ? selectedIcon : icon, size: selected ? 20 : 23, color: color);
    final withBadge = badge <= 0
        ? symbol
        : Stack(
            clipBehavior: Clip.none,
            children: [
              symbol,
              Positioned(
                top: -5,
                right: -12,
                child: Entrance(pop: true, delay: const Duration(milliseconds: 600), child: _BarCount(badge)),
              ),
            ],
          );
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge unread' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: HiveLook.honeyBright.withValues(alpha: 0.18),
        highlightColor: HiveLook.honeyBright.withValues(alpha: 0.12),
        child: SizedBox(
          height: height,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              // The open place: a glowing honey mark at the bar's top and a honey pill.
              if (selected)
                Positioned(
                  top: 3,
                  child: Container(
                    width: 22,
                    height: 3,
                    decoration: const BoxDecoration(
                      color: HiveLook.honey,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(3)),
                      boxShadow: [BoxShadow(color: HiveLook.honey, blurRadius: 10)],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Column(
                  children: [
                    SizedBox(
                      height: 30,
                      child: Center(
                        child: selected
                            ? Entrance(
                                pop: true,
                                delay: const Duration(milliseconds: 400),
                                child: Container(
                                  width: 34,
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: HiveLook.honey,
                                    borderRadius: BorderRadius.circular(12),
                                    boxShadow: const [BoxShadow(color: Color(0x73F5A524), blurRadius: 12, offset: Offset(0, 4))],
                                  ),
                                  child: withBadge,
                                ),
                              )
                            : withBadge,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hiveText(
                        10,
                        weight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? HiveLook.honeyBright : _barMuted,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unread chats: red, ringed in the bar's dark.
class _BarCount extends StatelessWidget {
  const _BarCount(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 16),
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: HiveLook.red,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HiveLook.propolis, width: 2),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700, height: 1),
      ),
    );
  }
}

/// You, on Profile: your photo (or your initials) in a small hexagon, rimmed in the bar's colour
/// like the icons beside it.
class _BarFace extends StatelessWidget {
  const _BarFace({required this.me, required this.rim});

  final Me me;
  final Color rim;

  @override
  Widget build(BuildContext context) {
    final person = me.person;
    return Hex(
      width: 24,
      height: 27.5,
      color: rim,
      child: HexFace(
        id: person.id,
        initials: person.initials,
        name: person.fullName,
        avatarUrl: person.avatarUrl,
        width: 20,
        initialsSize: 9,
      ),
    );
  }
}

/// Home: a honey-rimmed hexagon standing above the bar in a breathing glow, its house bobbing;
/// dark inside on the other pages, honey inside (ringed in propolis) while Home is open.
class _HomeHex extends StatefulWidget {
  const _HomeHex({super.key, required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  State<_HomeHex> createState() => _HomeHexState();
}

class _HomeHexState extends State<_HomeHex> {
  bool _down = false;

  static const _rim = AngledGradient(160, colors: [Color(0xFFFFD27A), HiveLook.honeyDeep]);

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final house = Bobbing(
      period: 2.6,
      height: 4,
      delay: 1,
      child: Icon(Icons.home_rounded, size: 26, color: selected ? HiveLook.propolis : HiveLook.honeyBright),
    );
    final hex = Hex(
      width: 60,
      height: 68,
      gradient: _rim,
      child: selected
          ? Hex(
              width: 53,
              height: 60,
              color: HiveLook.propolis,
              child: Hex(width: 47, height: 53, color: HiveLook.honey, child: house),
            )
          : Hex(width: 52, height: 59, color: HiveLook.propolis, child: house),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: 'Home',
      excludeSemantics: true,
      onTap: widget.onTap,
      child: InkResponse(
        onTap: widget.onTap,
        onHighlightChanged: (down) => setState(() => _down = down),
        radius: 40,
        splashColor: HiveLook.honey.withValues(alpha: 0.3),
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 60,
              height: 68,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  const Positioned(left: -8, top: 2, width: 76, height: 76, child: _HomeGlow()),
                  AnimatedScale(
                    scale: _down ? 0.93 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: CustomPaint(painter: const _HexShadowPainter(), child: hex),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Home',
              maxLines: 1,
              style: hiveText(
                10,
                weight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? HiveLook.honeyBright : _barMuted,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The honey glow behind Home, breathing (the design's lvlGlow).
class _HomeGlow extends StatelessWidget {
  const _HomeGlow();

  @override
  Widget build(BuildContext context) {
    const glow = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // Out to the corners of the box, as CSS sizes a circle gradient (√2/2).
        gradient: RadialGradient(radius: 0.7071, colors: [Color(0x66F5A524), Color(0x00F5A524)], stops: [0, 0.65]),
      ),
      child: SizedBox.expand(),
    );
    return IgnorePointer(
      child: Ticking(
        builder: (context, seconds) => seconds == null
            ? const Opacity(opacity: 0.8, child: glow)
            : ValueListenableBuilder<double>(
                valueListenable: seconds,
                child: glow,
                builder: (context, s, child) {
                  final f = swing(loopPhase(s, 3));
                  return Opacity(opacity: 0.55 + 0.45 * f, child: Transform.scale(scale: 0.92 + 0.14 * f, child: child));
                },
              ),
      ),
    );
  }
}

/// A soft shadow under a hexagon (the design's drop-shadow(0 6px 10px)).
class _HexShadowPainter extends CustomPainter {
  const _HexShadowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      hexPath((Offset.zero & size).shift(const Offset(0, 6))),
      Paint()
        ..color = const Color(0x59000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
  }

  @override
  bool shouldRepaint(_HexShadowPainter old) => false;
}
