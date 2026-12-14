import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/feed.dart';
import '../../data/providers.dart';
import '../../models/feed.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/follow_button.dart';
import '../../widgets/hive_glow.dart';
import '../../widgets/hive_look.dart';
import '../profile/missions.dart';

/// The parts of Home (the Home design): the welcome card, the streak and missions, the hives,
/// Queen bees and Your swarm.

// ---------------------------------------------------------------------------------------------
// Shared

/// A section's title, with an icon before it and a link or switch after it.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.icon, this.leading, this.trailing, this.size = 17});

  final String title;
  final IconData? icon;

  /// Instead of [icon] (the crown).
  final Widget? leading;
  final Widget? trailing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Row(
      children: [
        if (leading != null)
          leading!
        else if (icon != null)
          Icon(icon, size: size + 3, color: HiveLook.honeyDeep),
        if (leading != null || icon != null) const SizedBox(width: 8),
        // Expanded, not Flexible beside a Spacer: the two would split the
        // room, leaving the trailing link short of the edge.
        Expanded(
          child: Semantics(header: true, child: Text(title, style: hiveTitle(size, color: look.ink))),
        ),
        ?trailing,
      ],
    );
  }
}

/// A small text link in the design's dark honey ("See all", "Manage").
class HiveLink extends StatelessWidget {
  const HiveLink(this.label, {super.key, required this.onTap, this.trailingIcon});

  final String label;
  final VoidCallback onTap;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: look.link,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(44, 40),
        textStyle: hiveText(13, weight: FontWeight.w600),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (trailingIcon != null) Icon(trailingIcon, size: 17),
        ],
      ),
    );
  }
}

/// A white card in the wide window's side column.
class AsideCard extends StatelessWidget {
  const AsideCard({super.key, required this.children, this.gap = 14});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
        ],
      ),
    );
  }
}

/// People you have a HiveChat with who are online now.
Set<String> onlineIds(WidgetRef ref) {
  if (ref.watch(meProvider) == null) return const {};
  final conversations = ref.watch(conversationsProvider).value ?? const <Conversation>[];
  return {
    for (final c in conversations)
      if (c.online && !c.support && c.withPerson != null) c.withPerson!.id,
  };
}

/// The tutors you follow.
Set<String> swarmIds(WidgetRef ref) {
  if (ref.watch(meProvider) == null) return const {};
  return {for (final e in ref.watch(followingProvider).value ?? const <FollowingEntry>[]) e.tutor.id};
}

/// Opens (or starts) your HiveChat with someone.
Future<void> messagePerson(BuildContext context, WidgetRef ref, String userId) async {
  if (!requireAccount(context, ref, 'Log in to message tutors.')) return;
  try {
    final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': userId});
    if (context.mounted) context.push('/chat/${res.obj('conversation').str('id')}');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

// ---------------------------------------------------------------------------------------------
// Welcome

({String text, IconData icon}) _greeting() {
  final hour = HiveFormat.manila(DateTime.now()).hour;
  if (hour >= 5 && hour < 12) return (text: 'Good morning', icon: Icons.wb_sunny_outlined);
  if (hour >= 12 && hour < 18) return (text: 'Good afternoon', icon: Icons.wb_sunny_outlined);
  return (text: 'Good evening', icon: Icons.nights_stay_outlined);
}

/// The dark card on top: hello, your level on its badge and what's left to the next, and where
/// to go next; honey glows, floating hexagons and a bee flying across behind it all.
class WelcomeCard extends ConsumerWidget {
  const WelcomeCard({super.key, required this.wide, required this.onBrowse});

  final bool wide;

  /// Browse sessions: down to the feed.
  final VoidCallback onBrowse;

  static const _phoneSparkles = Sparkles(
    sheen: Sheen(width: 0.3, color: Color(0x14FFDC8C), period: 7, delay: 1.2),
    hexes: [
      FloatingHex(x: 0.62, y: -0.1, width: 70, height: 81, color: Color(0x14F5A524), period: 12, delay: 2),
      FloatingHex(x: 0.5, y: 0.44, width: 22, height: 25, color: Color(0x29FFC24A), period: 8),
      FloatingHex(x: 0.84, y: 0.58, width: 40, height: 46, color: Color(0x17F5A524), period: 10, delay: 1),
      FloatingHex(x: 0.08, y: 0.78, width: 16, height: 18, color: Color(0x24FFC24A), period: 7, delay: 3),
    ],
    twinkles: [
      Twinkle(x: 0.4, y: 0.16, color: Color(0xFFFFD27A), period: 2.6),
      Twinkle(x: 0.7, y: 0.36, period: 3.2, delay: 0.6),
      Twinkle(x: 0.26, y: 0.6, period: 2.2, delay: 1.2),
      Twinkle(x: 0.92, y: 0.12, color: Color(0xFFFFD27A), period: 3.6, delay: 1.8),
    ],
  );

  static const _wideSparkles = Sparkles(
    sheen: Sheen(width: 0.28, color: Color(0x14FFDC8C), period: 7, delay: 1.2),
    hexes: [
      FloatingHex(x: 0.58, y: 0.12, width: 42, height: 48, color: Color(0x21F5A524), period: 9),
      FloatingHex(x: 0.66, y: 0.62, width: 20, height: 23, color: Color(0x3DFFC24A), period: 7, delay: 1),
      FloatingHex(x: 0.74, y: -0.14, width: 86, height: 99, color: Color(0x12F5A524), period: 12, delay: 2),
      FloatingHex(x: 0.48, y: 0.74, width: 30, height: 35, color: Color(0x14FFC24A), period: 10, delay: 3),
      FloatingHex(x: 0.92, y: 0.7, width: 56, height: 64, color: Color(0x17F5A524), period: 11, delay: 0.5),
    ],
    twinkles: [
      Twinkle(x: 0.44, y: 0.22, size: 4, color: Color(0xFFFFD27A), glow: 8, period: 2.6),
      Twinkle(x: 0.63, y: 0.4, period: 3.2, delay: 0.6),
      Twinkle(x: 0.71, y: 0.84, size: 4, glow: 8, period: 2.2, delay: 1.2),
      Twinkle(x: 0.88, y: 0.18, period: 3.6, delay: 1.8),
      Twinkle(x: 0.36, y: 0.88, color: Color(0xFFFFD27A), period: 2.9, delay: 2.3),
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final p = me == null ? null : ref.watch(missionsProvider.select((o) => o.value?.progress));
    final greeting = _greeting();
    final look = HiveLook.of(context);

    final hello = Row(
      children: [
        Icon(greeting.icon, size: wide ? 17 : 15, color: HiveLook.honeyBright),
        SizedBox(width: wide ? 6 : 5),
        Text(greeting.text, style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w600, color: HiveLook.honeyBright)),
      ],
    );
    final title = Text(
      me == null ? 'Find a tutor from your school' : 'Welcome back to the hive, ${me.person.fullName.split(' ').first}',
      style: hiveTitle(wide ? 31 : 22, color: Colors.white, weight: FontWeight.w700, height: wide ? 1.15 : 1.2),
    );

    return GlowCard(
      backdrop: wide ? Backdrop.heroWide : Backdrop.heroPhone,
      sparkles: wide ? _wideSparkles : _phoneSparkles,
      radius: 24,
      border: look.dark ? look.line : null,
      child: Stack(
        children: [
          Positioned.fill(child: BeeFlight(size: wide ? 30 : 22, period: wide ? 9 : 8, phone: !wide)),
          Padding(
            padding: EdgeInsets.all(wide ? 30 : 20),
            child: me == null ? _guest(context, ref, hello, title) : _member(context, me, p, hello, title),
          ),
        ],
      ),
    );
  }

  Widget _member(BuildContext context, Me me, LevelProgress? p, Widget hello, Widget title) {
    final level = p?.level ?? me.person.level;
    final next = p?.nextLevelXp;
    final left = p == null || next == null ? null : HiveFormat.count(math.max(0, next - p.xp));
    final badge = HexLevelBadge(level: level, fraction: p?.fraction ?? 0, size: wide ? 150 : 96);
    final browse = _honeyButton('Browse sessions', onBrowse, arrow: !wide);
    final hive = me.isTutor ? _outlineButton('Your hive', () => context.go('/hive'), icon: Icons.hive_outlined) : null;
    if (wide) {
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                hello,
                const SizedBox(height: 10),
                title,
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Text(
                    left != null
                        ? '$left XP to go until level ${level + 1}. Sessions and missions get you there.'
                        : p == null
                        ? 'Sessions and missions earn you XP.'
                        : 'You’re at the top level. Every session still counts on the leaderboard.',
                    style: const TextStyle(fontSize: 14, color: HiveLook.sand, height: 1.5),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(spacing: 10, runSpacing: 10, children: [browse, ?hive]),
              ],
            ),
          ),
          const SizedBox(width: 28),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              badge,
              if (p != null) ...[const SizedBox(height: 8), _LevelPill(next == null ? 'Top level' : '${(p.fraction * 100).round()}% to level ${level + 1}')],
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [hello, const SizedBox(height: 6), title]),
            ),
            const SizedBox(width: 14),
            badge,
          ],
        ),
        const SizedBox(height: 14),
        StripedBar(value: p?.fraction ?? 0, semanticLabel: 'Level progress'),
        const SizedBox(height: 6),
        Text(
          left != null ? '$left XP until level ${level + 1}' : (p == null ? '${HiveFormat.count(me.xp)} XP' : 'Top level · ${HiveFormat.count(p.xp)} XP'),
          style: const TextStyle(fontSize: 12, color: HiveLook.sand),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: browse),
            if (hive != null) ...[const SizedBox(width: 8), hive],
          ],
        ),
      ],
    );
  }

  Widget _guest(BuildContext context, WidgetRef ref, Widget hello, Widget title) {
    final body = Text(
      'Book a session with a classmate who knows the subject. Log in to book, follow tutors and earn XP.',
      style: TextStyle(fontSize: wide ? 14 : 13, color: HiveLook.sand, height: 1.5),
    );
    final login = _honeyButton('Log in', () => ref.read(sessionProvider.notifier).showLogin());
    final browse = _outlineButton('Browse sessions', onBrowse);
    final logo = ExcludeSemantics(child: HiveBrand.logoMark(size: wide ? 112 : 72));
    if (wide) {
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                hello,
                const SizedBox(height: 10),
                title,
                const SizedBox(height: 10),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: body),
                const SizedBox(height: 16),
                Wrap(spacing: 10, runSpacing: 10, children: [login, browse]),
              ],
            ),
          ),
          const SizedBox(width: 28),
          logo,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [hello, const SizedBox(height: 6), title]),
            ),
            const SizedBox(width: 14),
            logo,
          ],
        ),
        const SizedBox(height: 10),
        body,
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: login),
            const SizedBox(width: 8),
            Expanded(child: browse),
          ],
        ),
      ],
    );
  }

  Widget _honeyButton(String label, VoidCallback onPressed, {bool arrow = false}) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: HiveLook.honey,
      foregroundColor: HiveLook.propolis,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: hiveText(wide ? 13 : 14, weight: FontWeight.w700),
    ),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        if (arrow) ...[const SizedBox(width: 6), const Icon(Icons.arrow_forward_rounded, size: 18)],
      ],
    ),
  );

  Widget _outlineButton(String label, VoidCallback onPressed, {IconData? icon}) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      foregroundColor: HiveLook.honeyBright,
      side: BorderSide(color: HiveLook.honeyBright.withValues(alpha: 0.35)),
      minimumSize: const Size(0, 44),
      padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: hiveText(wide ? 13 : 14, weight: FontWeight.w600),
    ),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)],
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}

/// "64% to level 8" under the wide badge.
class _LevelPill extends StatelessWidget {
  const _LevelPill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: HiveLook.honeyBright.withValues(alpha: 0.12),
          border: Border.all(color: HiveLook.honeyBright.withValues(alpha: 0.25)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: HiveLook.honeyBright, fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Streak and missions

/// The streak beside the missions (phones and windows without the side column).
class StreakMissionsRow extends ConsumerWidget {
  const StreakMissionsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(meProvider) == null) return const SizedBox.shrink();
    final overview = ref.watch(missionsProvider).value;
    final streak = overview?.streak;
    final missions = MissionsCard(overview: overview);
    if (streak == null) return missions;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: StreakCard(streak: streak)),
          const SizedBox(width: 10),
          Expanded(child: missions),
        ],
      ),
    );
  }
}

/// The streak at the top of the wide window's side column.
class StreakAside extends ConsumerWidget {
  const StreakAside({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streak = ref.watch(meProvider) == null ? null : ref.watch(missionsProvider.select((o) => o.value?.streak));
    if (streak == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(bottom: 18), child: StreakCard(streak: streak, aside: true));
  }
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// The streaks worth reaching, in days.
const _milestones = [3, 7, 14, 30, 50, 100, 200, 365];

/// Days in a row on SkillHive, and this week's days as hexagons, today as a dark circle with a
/// flame; the wide window's side column also names the next milestone.
class StreakCard extends StatelessWidget {
  const StreakCard({super.key, required this.streak, this.aside = false});

  final Streak streak;

  /// The wide window's side column.
  final bool aside;

  static const _phoneSparkles = Sparkles(
    hexes: [
      FloatingHex(x: 1, dx: -44, dy: -16, width: 58, height: 67, color: Color(0x2EF5A524), period: 9),
      FloatingHex(x: 1, dx: -52, y: 1, dy: -17, width: 22, height: 25, color: Color(0x24E8890C), period: 7, delay: 1.5),
    ],
  );

  static const _asideSparkles = Sparkles(
    hexes: [
      FloatingHex(x: 1, dx: -50, dy: -16, width: 64, height: 74, color: Color(0x2EF5A524), period: 9),
      FloatingHex(x: 1, dx: -72, y: 1, dy: -20, width: 24, height: 28, color: Color(0x24E8890C), period: 7, delay: 1.5),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final s = streak;
    final today = HiveFormat.manila(DateTime.now()).weekday - 1;
    bool went(int i) => s.week[i] || (i == today && s.today);
    final visited = [for (var i = 0; i < 7; i++) if (went(i)) _weekdays[i]];
    final title = s.days == 0 ? 'Start a streak today' : '${s.days}-day streak';
    final next = _milestones.where((m) => m > s.days).firstOrNull;
    final brown = look.dark ? look.link : const Color(0xFF8A5A10);
    final faded = look.dark ? look.muted : const Color(0xFF9C7F4E);
    final off = look.dark ? const Color(0x40E8890C) : const Color(0x2EE8890C);
    final hexW = aside ? 18.0 : 15.0;
    final hexH = aside ? 21.0 : 17.0;
    final sub = aside
        ? (s.days == 0 ? 'Visit today to start one' : (next == null ? 'Keep buzzing' : 'Keep buzzing to reach $next'))
        : (s.days == 0 ? 'Start one today' : 'Streak');

    final header = Row(
      children: [
        FireHalo(size: aside ? 38 : 34, icon: aside ? 28 : 26),
        SizedBox(width: aside ? 10 : 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(
                  text: '${s.days}',
                  children: [
                    TextSpan(
                      text: aside ? ' day streak' : (s.days == 1 ? ' day' : ' days'),
                      style: TextStyle(fontSize: aside ? 13 : 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: hiveTitle(aside ? 24 : 22, weight: FontWeight.w800, height: 1.1, color: look.ink),
              ),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: brown, height: 1.25),
              ),
            ],
          ),
        ),
      ],
    );

    final week = Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: hexH,
                  child: Center(
                    child: i == today
                        ? _TodayDot(size: aside ? 19 : 15, lit: went(i))
                        : s.week[i]
                        ? Entrance(
                            pop: true,
                            delay: Duration(milliseconds: 500 + 60 * i),
                            child: Hex(width: hexW, height: hexH, color: HiveLook.honey),
                          )
                        : Hex(width: hexW, height: hexH, color: off),
                  ),
                ),
                SizedBox(height: aside ? 4 : 3),
                Text(
                  _dayLetters[i],
                  style: TextStyle(
                    fontSize: aside ? 10 : 9,
                    fontWeight: i == today ? FontWeight.w800 : FontWeight.w700,
                    color: i == today ? look.ink : (s.week[i] ? brown : faded),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      label: '$title. This week: ${visited.isEmpty ? 'no days yet' : visited.join(', ')}.',
      excludeSemantics: true,
      child: GlowCard(
        backdrop: Backdrop.streak(look),
        sparkles: aside ? _asideSparkles : _phoneSparkles,
        radius: aside ? 22 : 20,
        border: const Color(0x2EE8890C),
        padding: EdgeInsets.all(aside ? 16 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [header, SizedBox(height: aside ? 12 : 10), week],
        ),
      ),
    );
  }
}

/// Today in the streak's week: a dark circle with a flame, lit once today counts.
class _TodayDot extends StatelessWidget {
  const _TodayDot({required this.size, required this.lit});

  final double size;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return PulseRing(
      circle: true,
      delay: 1.2,
      child: Entrance(
        pop: true,
        delay: const Duration(milliseconds: 680),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: look.dark ? HiveLook.honey : HiveLook.propolis, shape: BoxShape.circle),
          child: Icon(
            Icons.local_fire_department_rounded,
            size: size * 0.72,
            color: (look.dark ? HiveLook.propolis : HiveLook.honeyBright).withValues(alpha: lit ? 1 : 0.45),
          ),
        ),
      ),
    );
  }
}

/// Missions in a dark card: how many wait to be claimed. Opens them.
class MissionsCard extends StatelessWidget {
  const MissionsCard({super.key, required this.overview});

  final MissionsOverview? overview;

  static const _sparkles = Sparkles(
    hexes: [FloatingHex(x: 1, dx: -48, y: 1, dy: -55, width: 60, height: 69, color: Color(0x1FF5A524), period: 10)],
    twinkles: [
      Twinkle(x: 0.62, y: 0.3, period: 2.6),
      Twinkle(x: 0.3, y: 0.78, color: Color(0xFFFFD27A), period: 3.2, delay: 0.8),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final o = overview;
    final claimable = o?.claimable ?? 0;
    final total = o?.missions.length ?? 0;
    final done = o?.missions.where((m) => m.claimed).length ?? 0;
    final status = claimable > 0
        ? '$claimable to claim'
        : o == null
        ? 'Today and this week'
        : total == 0
        ? 'None right now'
        : done == total
        ? 'All claimed'
        : '$done of $total claimed';
    const sand = Color(0xFFC9BBA0);
    final Widget badge;
    if (claimable > 0) {
      badge = Entrance(
        pop: true,
        delay: const Duration(milliseconds: 600),
        child: PulseRing(
          period: 1.8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: HiveLook.honey, borderRadius: BorderRadius.circular(9)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.redeem_rounded, size: 15, color: HiveLook.propolis),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: HiveLook.propolis),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (o != null && total > 0 && done == total) {
      badge = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_rounded, size: 15, color: Color(0xFF8FD3A8)),
          const SizedBox(width: 5),
          Flexible(child: Text(status, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF8FD3A8)))),
        ],
      );
    } else {
      badge = Text(status, style: const TextStyle(fontSize: 12, color: sand));
    }
    return Semantics(
      button: true,
      label: 'Missions: $status',
      onTap: () => showMissionsSheet(context),
      excludeSemantics: true,
      child: GlowCard(
        key: const ValueKey('home-missions'),
        backdrop: Backdrop.missions,
        sparkles: _sparkles,
        radius: 20,
        border: look.dark ? look.line : null,
        padding: const EdgeInsets.all(14),
        squish: true,
        onTap: () => showMissionsSheet(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                Hex(
                  width: 34,
                  height: 39,
                  color: HiveLook.honey,
                  child: Bobbing(height: 4, child: Icon(Icons.flag_rounded, size: 19, color: HiveLook.propolis)),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Missions', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white, height: 1.15)),
                      Text('Daily and weekly', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: sand, height: 1.3)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 20, color: HiveLook.honeyBright),
              ],
            ),
            const SizedBox(height: 10),
            badge,
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Hives

/// A hive as the design draws it: a hexagon with a rim in its colour, a soft light inside, its
/// icon on a white disc over its name, and a sheen sweeping across now and then. [all] is the
/// dark "All hives".
class HexHiveTile extends StatelessWidget {
  const HexHiveTile({
    super.key,
    required this.label,
    required this.icon,
    required this.base,
    required this.onTap,
    this.index = 0,
    this.wide = false,
    this.all = false,
  });

  /// One of the hives.
  HexHiveTile.category(Category category, {Key? key, required VoidCallback onTap, int index = 0, bool wide = false})
    : this(key: key, label: category.name, icon: categoryIcon(category.icon), base: category.color, onTap: onTap, index: index, wide: wide);

  final String label;
  final IconData icon;
  final Color base;
  final VoidCallback onTap;

  /// Its place in the row: the sheens and the bobbing take turns.
  final int index;
  final bool wide;
  final bool all;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final tint = categoryTint(context, base);
    final disc = all ? HiveLook.honey : (look.dark ? look.card : Colors.white);
    final iconColor = all ? HiveLook.propolis : readableOn(base, disc, 3);
    final painter = all
        ? const _HexTilePainter(rim: [Color(0xFFFFD27A), HiveLook.honeyDeep], light: Color(0xFF4A3620), fill: HiveLook.propolis, shadow: Color(0x4D2A1E0E))
        : _HexTilePainter(
            rim: [tint.bg, base],
            light: look.dark ? Color.lerp(tint.bg, Colors.white, 0.14)! : Colors.white,
            fill: tint.bg,
            shadow: base.withValues(alpha: 0.28),
            shadowY: wide ? 8 : 6,
            shadowBlur: wide ? 10 : 8,
          );
    final tile = Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: CustomPaint(
        painter: painter,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: ClipPath(
            clipper: const HexagonClipper(cornerRadius: 0),
            child: Stack(
              children: [
                Positioned.fill(
                  child: SparkleLayer(
                    Sparkles(
                      sheen: Sheen(
                        width: 0.34,
                        color: all ? const Color(0x2EFFDC8C) : Colors.white.withValues(alpha: look.dark ? 0.16 : 0.55),
                        period: 5,
                        delay: (all ? 0 : 0.6) + 0.6 * index,
                      ),
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: onTap,
                    child: SizedBox.expand(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: wide ? 44 : 40,
                            height: wide ? 44 : 40,
                            decoration: BoxDecoration(
                              color: disc,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: (all ? HiveLook.honey : base).withValues(alpha: all ? 0.4 : 0.3),
                                  blurRadius: all ? 10 : 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Bobbing(
                              height: 4,
                              period: 3,
                              delay: 0.4 * index,
                              child: Icon(icon, size: wide ? 23 : 22, color: iconColor),
                            ),
                          ),
                          SizedBox(height: wide ? 7 : 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: wide ? 12 : 11,
                                fontWeight: FontWeight.w700,
                                height: 1.15,
                                color: all ? Colors.white : look.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return wide ? HoverLift(lift: 4, child: tile) : Squish(scale: 0.94, child: tile);
  }
}

class _HexTilePainter extends CustomPainter {
  const _HexTilePainter({required this.rim, required this.light, required this.fill, required this.shadow, this.shadowY = 8, this.shadowBlur = 10});

  /// The rim's gradient, light to deep.
  final List<Color> rim;

  /// The inside: a soft light up and to the left, fading into [fill].
  final Color light;
  final Color fill;
  final Color shadow;
  final double shadowY;
  final double shadowBlur;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Offset.zero & size;
    final hex = hexPath(outer);
    canvas.drawPath(
      hex.shift(Offset(0, shadowY)),
      Paint()
        ..color = shadow
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, shadowBlur / 2),
    );
    canvas.drawPath(hex, Paint()..shader = angledGradient(outer, 160, rim));
    final inner = outer.deflate(3);
    final c = Offset(inner.left + inner.width * 0.35, inner.top + inner.height * 0.18);
    final far = math.sqrt(math.pow(inner.right - c.dx, 2) + math.pow(inner.bottom - c.dy, 2));
    canvas.drawPath(hexPath(inner), Paint()..shader = ui.Gradient.radial(c, far, [light, fill], const [0, 0.62]));
  }

  @override
  bool shouldRepaint(_HexTilePainter old) =>
      old.rim[0] != rim[0] || old.rim[1] != rim[1] || old.light != light || old.fill != fill || old.shadow != shadow;
}

void _openHive(BuildContext context, Category c) => context.push('/category/${c.id}');

/// Phones: the hives as big hexagons in a row.
class HiveTiles extends ConsumerWidget {
  const HiveTiles({super.key, this.side = 16});

  /// The page's side margin; the row scrolls out to the edges.
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView(
      value: ref.watch(categoriesProvider),
      onRetry: () => ref.invalidate(categoriesProvider),
      builder: (list) => list.isEmpty
          ? const EmptyView(icon: Icons.hexagon_outlined, title: 'No hives yet')
          : SizedBox(
              height: 131,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.fromLTRB(side, 4, side, 12),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => Entrance(
                  pop: true,
                  delay: Duration(milliseconds: 300 + 70 * math.min(i, 8)),
                  child: SizedBox(
                    width: 100,
                    height: 115,
                    child: HexHiveTile.category(list[i], index: i, onTap: () => _openHive(context, list[i])),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Wide windows: All hives, then every hive, as hexagons seven to a row.
class HiveGrid extends ConsumerWidget {
  const HiveGrid({super.key});

  static const _columns = 7;
  static const _gap = 10.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView(
      value: ref.watch(categoriesProvider),
      onRetry: () => ref.invalidate(categoriesProvider),
      builder: (list) => LayoutBuilder(
        builder: (context, box) {
          final w = (box.maxWidth - _gap * (_columns - 1)) / _columns;
          final tiles = <Widget>[
            HexHiveTile(
              label: 'All hives',
              icon: Icons.apps_rounded,
              base: HiveLook.honey,
              all: true,
              wide: true,
              onTap: () => showAllHives(context),
            ),
            for (var i = 0; i < list.length; i++) HexHiveTile.category(list[i], index: i, wide: true, onTap: () => _openHive(context, list[i])),
          ];
          return Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: Wrap(
              spacing: _gap,
              runSpacing: _gap,
              children: [
                for (var i = 0; i < tiles.length; i++)
                  SizedBox(
                    width: w,
                    height: w * 1.15,
                    child: Entrance(pop: true, delay: Duration(milliseconds: 250 + 50 * math.min(i, 10)), child: tiles[i]),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// See all: every hive as a honeycomb in a sheet.
Future<void> showAllHives(BuildContext context) {
  final router = GoRouter.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: HiveLook.of(context).page,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (sheet, controller) => Consumer(
        builder: (sheet, ref, _) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const SectionHeading('All hives', icon: Icons.hive_outlined),
            const SizedBox(height: 16),
            AsyncView(
              value: ref.watch(categoriesProvider),
              onRetry: () => ref.invalidate(categoriesProvider),
              builder: (list) => Honeycomb(
                categories: list,
                onOpen: (c) {
                  Navigator.pop(sheet);
                  router.push('/category/${c.id}');
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The hives as a honeycomb: odd rows sit half a cell to the right.
class Honeycomb extends StatelessWidget {
  const Honeycomb({super.key, required this.categories, required this.onOpen});

  final List<Category> categories;
  final ValueChanged<Category> onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final cols = maxW >= 560 ? 5 : (maxW >= 420 ? 4 : 3);
        // A row is cols + ½ cells wide; centred.
        final cell = (maxW / (cols + 0.5)).clamp(0.0, 132.0);
        final w = cell - 4;
        final h = w * 1.15;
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
                    child: _HexCell(category: rows[r][c], onTap: () => onOpen(rows[r][c])),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _HexCell extends StatelessWidget {
  const _HexCell({required this.category, required this.onTap});

  final Category category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final tint = categoryTint(context, category.color);
    return ClipPath(
      clipper: const HexagonClipper(cornerRadius: 0),
      child: Material(
        color: tint.bg,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(categoryIcon(category.icon), color: tint.icon, size: 28),
                const SizedBox(height: 6),
                Text(
                  category.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.15, color: look.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// People

/// The featured tutors, as ranked; and those of them to show (not you).
({List<TutorCard> all, List<TutorCard> shown}) _queens(WidgetRef ref) {
  final me = ref.watch(meProvider);
  final all = ref.watch(featuredTutorsProvider).value ?? const <TutorCard>[];
  return (all: all, shown: [for (final t in all) if (t.id != me?.id) t]);
}

/// A Queen bee as a card: their face under a crown, their name, a line about them and their
/// rating. The first is dark and gold, with their rank; the rest wear their own colours, with a
/// green dot when they're online. The side column adds Follow (or "In swarm") as [trailing].
class QueenCard extends StatelessWidget {
  const QueenCard({super.key, required this.tutor, required this.rank, required this.top, required this.inSwarm, required this.online, this.trailing});

  final TutorCard tutor;

  /// Their place among the featured tutors, from 1.
  final int rank;

  /// The first one shown.
  final bool top;
  final bool inSwarm;
  final bool online;
  final Widget? trailing;

  static const _topSparkles = Sparkles(
    sheen: Sheen(width: 0.3, color: Color(0x1AFFDC8C), period: 6, delay: 0.5),
    hexes: [FloatingHex(x: 1, dx: -42, dy: -16, width: 56, height: 64, color: Color(0x1FF5A524), period: 9)],
    twinkles: [Twinkle(x: 0.56, y: 0.73, period: 2.6)],
  );

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final t = tutor;
    final pair = facePair(t.id);
    final accent = look.dark ? pair.$1 : pair.$2;
    final rated = t.ratingAvg != null && t.ratingCount > 0;
    final name = top ? Colors.white : look.ink;
    final sideRoom = trailing != null;

    final crown = top ? HiveLook.honeyBright : Color.lerp(accent, const Color(0xFFCFCAD6), look.dark ? 0.3 : 0.62)!;
    final face = SizedBox(
      width: 48,
      height: 55,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Hex(
            width: 48,
            height: 55,
            gradient: AngledGradient(
              160,
              colors: top ? const [Color(0xFFFFD27A), HiveLook.honeyDeep] : [Color.lerp(pair.$1, pair.$2, 0.2)!, pair.$2],
            ),
          ),
          HexFace(id: t.id, initials: t.initials, name: t.fullName, avatarUrl: t.avatarUrl, width: 42, initialsSize: 14),
          Positioned(
            top: -11,
            child: top ? Bobbing(height: 4, period: 2.6, child: _ShadowedCrown(color: crown, shadow: const Color(0x66000000))) : _ShadowedCrown(color: crown, shadow: accent.withValues(alpha: 0.3)),
          ),
          if (top)
            Positioned(
              right: -4,
              bottom: 2,
              child: Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: HiveLook.honey,
                  shape: BoxShape.circle,
                  border: Border.all(color: HiveLook.propolis, width: 2),
                ),
                child: Text('$rank', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: HiveLook.propolis, height: 1)),
              ),
            )
          else if (online)
            Positioned(
              right: -4,
              bottom: 2,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: const Color(0xFF2E8A5A),
                  shape: BoxShape.circle,
                  border: Border.all(color: look.card, width: 2),
                ),
              ),
            ),
        ],
      ),
    );

    final Widget about = !top && inSwarm && !sideRoom
        ? Row(
            children: [
              Icon(Icons.check_rounded, size: 13, color: look.green),
              const SizedBox(width: 3),
              Text('In swarm', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: look.green)),
            ],
          )
        : Text(
            t.course ?? 'Tutor',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: top ? const Color(0xFFC9BBA0) : look.inkSoft),
          );

    final rating = Row(
      children: [
        Icon(Icons.star_rounded, size: 14, color: top ? HiveLook.honeyBright : HiveLook.honey),
        const SizedBox(width: 4),
        Text(
          rated ? t.ratingAvg!.toStringAsFixed(1) : 'New',
          semanticsLabel: rated ? 'Rated ${t.ratingAvg!.toStringAsFixed(1)}' : 'New tutor',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: top ? HiveLook.honeyBright : accent),
        ),
      ],
    );

    return GlowCard(
      backdrop: top ? Backdrop.queen : Backdrop.tinted(look, pair.$1, pair.$2),
      sparkles: top
          ? _topSparkles
          : Sparkles(
              hexes: [FloatingHex(x: 1, dx: -42, dy: -16, width: 56, height: 64, color: pair.$2.withValues(alpha: 0.08), period: 10, delay: 1)],
            ),
      radius: 20,
      border: look.dark && !top ? look.line : null,
      shadows: [
        BoxShadow(
          color: top ? const Color(0x382A1E0E) : pair.$2.withValues(alpha: look.dark ? 0 : 0.14),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
      padding: EdgeInsets.all(sideRoom ? 14 : 12),
      squish: !sideRoom,
      onTap: () => context.push('/tutor/${t.id}'),
      child: Row(
        children: [
          face,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t.fullName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: name, height: 1.2)),
                const SizedBox(height: 3),
                about,
                const SizedBox(height: 3),
                rating,
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// The crown over a Queen bee, with a soft shadow under it.
class _ShadowedCrown extends StatelessWidget {
  const _ShadowedCrown({required this.color, required this.shadow});

  final Color color;
  final Color shadow;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Transform.translate(
            offset: const Offset(0, 2),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
              child: CrownIcon(size: 20, color: shadow),
            ),
          ),
          CrownIcon(size: 20, color: color),
        ],
      ),
    );
  }
}

/// "Queen bees" with a crown.
class _QueenHeading extends StatelessWidget {
  const _QueenHeading({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SectionHeading('Queen bees', leading: CrownIcon(size: size + 4), size: size);
}

/// Phones and narrower windows: the featured tutors in a row of cards.
class QueenBeesRow extends ConsumerWidget {
  const QueenBeesRow({super.key, this.side = 16, this.top = 0});

  /// The page's side margin; the row scrolls out to the edges.
  final double side;

  /// Space above, kept only when there are tutors to show.
  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queens = _queens(ref);
    final tutors = queens.shown;
    if (tutors.isEmpty) return const SizedBox.shrink();
    final swarm = swarmIds(ref);
    final online = onlineIds(ref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: const _QueenHeading(size: 16)),
        const SizedBox(height: 10),
        // At most ten cards (the featured list's limit), so a plain row: it
        // takes the cards' height, which grows with the text size. Unclipped,
        // so the cards' shadows fade out instead of ending in a hard line; the
        // row runs the full width of the screen, so nothing shows past it.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.fromLTRB(side, 4, side, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < tutors.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Entrance(
                  delay: Duration(milliseconds: 400 + 70 * math.min(i, 6)),
                  child: SizedBox(
                    width: 236,
                    child: QueenCard(
                      tutor: tutors[i],
                      rank: queens.all.indexOf(tutors[i]) + 1,
                      top: i == 0,
                      inSwarm: swarm.contains(tutors[i].id),
                      online: online.contains(tutors[i].id),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The wide window's side column: the first few featured tutors, with Follow.
class QueenBeesAside extends ConsumerWidget {
  const QueenBeesAside({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queens = _queens(ref);
    final tutors = queens.shown.take(4).toList();
    if (tutors.isEmpty) return const SizedBox.shrink();
    final signedIn = ref.watch(meProvider) != null;
    final swarm = swarmIds(ref);
    final online = onlineIds(ref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: _QueenHeading(size: 15)),
        for (var i = 0; i < tutors.length; i++) ...[
          const SizedBox(height: 10),
          HoverLift(
            lift: 2,
            child: QueenCard(
              tutor: tutors[i],
              rank: queens.all.indexOf(tutors[i]) + 1,
              top: i == 0,
              inSwarm: swarm.contains(tutors[i].id),
              online: online.contains(tutors[i].id),
              trailing: FollowButton(
                tutorId: tutors[i].id,
                tutorName: tutors[i].fullName,
                following: signedIn ? swarm.contains(tutors[i].id) : null,
                compact: true,
                honey: i == 0,
                keyPrefix: 'queen-follow',
                followingLabel: 'In swarm',
                chip: const SwarmChip('In swarm', roomy: true),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The wide window's side column: the tutors you follow, online ones first.
class SwarmCard extends ConsumerWidget {
  const SwarmCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(meProvider) == null) return const SizedBox.shrink();
    final entries = ref.watch(followingProvider).value;
    if (entries == null) return const SizedBox.shrink();
    final online = onlineIds(ref);
    final look = HiveLook.of(context);
    final list = [...entries]..sort((a, b) => (online.contains(b.tutor.id) ? 1 : 0) - (online.contains(a.tutor.id) ? 1 : 0));
    return AsideCard(
      gap: 12,
      children: [
        Row(
          children: [
            Expanded(child: Semantics(header: true, child: Text('Your swarm', style: hiveTitle(15, color: look.ink)))),
            HiveLink('Manage', onTap: () => context.push('/profile/following')),
          ],
        ),
        if (list.isEmpty)
          Text('Follow tutors to see here when they’re buzzing.', style: TextStyle(fontSize: 13, color: look.muted, height: 1.4))
        else
          for (final e in list.take(6)) _SwarmRow(e.tutor, online: online.contains(e.tutor.id)),
      ],
    );
  }
}

class _SwarmRow extends ConsumerWidget {
  const _SwarmRow(this.tutor, {required this.online});

  final TutorCard tutor;
  final bool online;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final t = tutor;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.push('/tutor/${t.id}'),
            child: Row(
              children: [
                HexFace(id: t.id, initials: t.initials, name: t.fullName, avatarUrl: t.avatarUrl, width: 40, online: online),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.fullName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.ink)),
                      Text(
                        online ? 'Buzzing now' : (t.course ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: online ? look.green : look.muted, fontWeight: online ? FontWeight.w600 : FontWeight.w400),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Message ${t.fullName.split(' ').first}',
          color: look.muted,
          onPressed: () => messagePerson(context, ref, t.id),
          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Learn ↔ Your hive

/// For tutors, who learn too: Home or Your hive.
class LearnHiveToggle extends StatelessWidget {
  const LearnHiveToggle({super.key, required this.hive, this.expand = false, this.tall = false});

  final bool hive;
  final bool expand;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    return HiveToggle<bool>(
      value: hive,
      expand: expand,
      tall: tall,
      options: const [
        HiveToggleOption(false, 'Learn', icon: Icons.school_outlined, key: ValueKey('switch-learn')),
        HiveToggleOption(true, 'Your hive', icon: Icons.hive_outlined, key: ValueKey('switch-hive')),
      ],
      onChanged: (v) => context.go(v ? '/hive' : '/home'),
    );
  }
}
