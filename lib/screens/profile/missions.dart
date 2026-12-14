import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_glow.dart';
import '../../widgets/hive_look.dart';

/// Missions (the Home design): today's and this week's, with progress and Claim. As a sheet
/// (phones, the streak chip, Missions buttons), in the wide Home's side column, and on Profile.

/// The icon for what a mission counts.
IconData missionIcon(Mission m) => switch (m.event) {
  'login' => Icons.login_rounded,
  'booking_made' => m.period == 'daily' ? Icons.event_available_outlined : Icons.event_outlined,
  'message_sent' => Icons.chat_outlined,
  'leaderboard_viewed' => Icons.emoji_events_outlined,
  'session_attended' => Icons.school_outlined,
  'session_taught' => Icons.co_present_outlined,
  'review_posted' => Icons.rate_review_outlined,
  'friend_referred' => Icons.person_add_alt_outlined,
  _ => Icons.flag_outlined,
};

/// "Daily · resets in 6h 12m" or "Weekly · resets Monday".
String missionsResetLabel(List<Mission> missions, {required bool weekly, DateTime? now}) {
  if (weekly) return 'Weekly · resets Monday';
  final at = now ?? DateTime.now();
  final resets = missions.map((m) => m.resetsAt).whereType<DateTime>().where((d) => d.isAfter(at)).firstOrNull;
  // Without the server's time, the next Manila midnight.
  final manila = HiveFormat.manila(at);
  final next = resets ?? DateTime.utc(manila.year, manila.month, manila.day + 1).subtract(HiveFormat.manilaOffset);
  final left = next.difference(at);
  final hours = left.inHours;
  final minutes = left.inMinutes % 60;
  return 'Daily · resets in ${hours > 0 ? '${hours}h ' : ''}${minutes}m';
}

/// Claims a mission's reward and says what it brought.
Future<void> claimMission(BuildContext context, WidgetRef ref, Mission m) async {
  try {
    final res = await ref.read(apiProvider).post('/missions/${m.id}/claim');
    ref.read(sessionProvider.notifier).setPoints(res.integer('points'));
    ref.invalidate(missionsProvider);
    final up = res.optObj('levelUp');
    if (up != null) await ref.read(sessionProvider.notifier).refreshMe();
    if (context.mounted) {
      showMessage(
        context,
        up != null
            ? 'Claimed! +${m.rewardPoints} points. Level up: you’re now level ${up.integer('to')}!'
            : 'Claimed! +${m.rewardPoints} points, +${m.rewardXp} XP.',
      );
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

Future<void> showMissionsSheet(BuildContext context) {
  final look = HiveLook.of(context);
  final router = GoRouter.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: look.page,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (sheet, controller) => _Missions(
        layout: _Layout.sheet,
        controller: controller,
        onShop: () {
          Navigator.pop(sheet);
          router.push('/shop');
        },
      ),
    ),
  );
}

/// The wide Home's side column.
class MissionsPanel extends StatelessWidget {
  const MissionsPanel({super.key});

  @override
  Widget build(BuildContext context) => _Missions(layout: _Layout.panel, onShop: () => context.push('/shop'));
}

/// Profile's missions (the Profile design): a honey-tinted panel with how many wait to be
/// claimed, Today | This week with their counts, and the list. [wide] for the side column.
class MissionsList extends StatelessWidget {
  const MissionsList({super.key, this.wide = false});

  final bool wide;

  @override
  Widget build(BuildContext context) => _Missions(layout: _Layout.page, wide: wide, onShop: () => context.push('/shop'));
}

enum _Layout { sheet, panel, page }

class _Missions extends ConsumerStatefulWidget {
  const _Missions({required this.layout, required this.onShop, this.controller, this.wide = false});

  final _Layout layout;
  final VoidCallback onShop;

  /// The sheet's scrolling.
  final ScrollController? controller;

  /// Profile's side column on wide windows (a little roomier, with a word on what missions are).
  final bool wide;

  @override
  ConsumerState<_Missions> createState() => _MissionsState();
}

class _MissionsState extends ConsumerState<_Missions> {
  /// Null until chosen: Today, or This week when there's nothing for today.
  bool? _weekly;

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(missionsProvider);
    final o = overview.value;
    final look = HiveLook.of(context);
    final layout = widget.layout;
    final page = layout == _Layout.page;
    final wide = widget.wide;
    final big = layout == _Layout.sheet;
    final all = o?.missions ?? const <Mission>[];
    final daily = [for (final m in all) if (m.period == 'daily') m];
    final weekly = [for (final m in all) if (m.period != 'daily') m];
    final showWeekly = _weekly ?? (daily.isEmpty && weekly.isNotEmpty);
    final shown = showWeekly ? weekly : daily;
    final reset = missionsResetLabel(shown, weekly: showWeekly);

    final header = switch (layout) {
      _Layout.sheet => Row(
        children: [
          const Hex(width: 40, height: 46, color: HiveLook.honey, child: Icon(Icons.flag_rounded, size: 22, color: HiveLook.propolis)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text('Missions', style: hiveTitle(20, color: look.ink))),
                Text(reset, style: TextStyle(fontSize: 12, color: look.muted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            style: IconButton.styleFrom(backgroundColor: look.soft, foregroundColor: look.ink, fixedSize: const Size(44, 44)),
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.close_rounded, size: 22),
          ),
        ],
      ),
      // Home's side column: white text on the dark top of the card.
      _Layout.panel => Row(
        children: [
          const Hex(
            width: 36,
            height: 41,
            color: HiveLook.honey,
            child: Bobbing(height: 4, child: Icon(Icons.flag_rounded, size: 20, color: HiveLook.propolis)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text('Missions', style: hiveTitle(15, color: Colors.white))),
                Text(reset, style: const TextStyle(fontSize: 11, color: Color(0xFFC9BBA0))),
              ],
            ),
          ),
          if ((o?.claimable ?? 0) > 0)
            Entrance(
              pop: true,
              delay: const Duration(milliseconds: 900),
              child: PulseRing(
                period: 1.8,
                delay: 1.4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: HiveLook.honey, borderRadius: BorderRadius.circular(9)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.redeem_rounded, size: 14, color: HiveLook.propolis),
                      const SizedBox(width: 4),
                      Text('${o!.claimable} to claim', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: HiveLook.propolis)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      _Layout.page => Row(
        children: [
          Hex(
            width: wide ? 38 : 34,
            height: wide ? 44 : 39,
            color: HiveLook.honey,
            child: Icon(Icons.flag_rounded, size: wide ? 21 : 19, color: HiveLook.propolis),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text('Missions', style: hiveTitle(page ? (wide ? 17 : 16) : 15, color: look.ink))),
                Text(reset, style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted)),
              ],
            ),
          ),
          if ((o?.claimable ?? 0) > 0)
            Entrance(
              pop: true,
              delay: const Duration(milliseconds: 900),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: HiveLook.propolis, borderRadius: BorderRadius.circular(8)),
                child: Text('${o!.claimable} to claim', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: HiveLook.honeyBright)),
              ),
            ),
        ],
      ),
    };

    final toggle = HiveToggle<bool>(
      value: showWeekly,
      expand: true,
      tall: big || page,
      options: [
        HiveToggleOption(false, page && o != null ? 'Today · ${daily.length}' : 'Today', key: const ValueKey('missions-today')),
        HiveToggleOption(true, page && o != null ? 'This week · ${weekly.length}' : 'This week', key: const ValueKey('missions-week')),
      ],
      onChanged: (v) => setState(() => _weekly = v),
    );

    final Widget list;
    if (o == null) {
      list = overview.hasError
          ? ErrorView(error: overview.error!, onRetry: () => ref.invalidate(missionsProvider))
          : const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    } else if (shown.isEmpty) {
      list = Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          showWeekly ? 'No missions this week.' : 'No missions today. Check back tomorrow.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: look.muted),
        ),
      );
    } else {
      list = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Entrance(
              key: ValueKey('mission-${shown[i].id}'),
              delay: Duration(milliseconds: 40 * i),
              child: _MissionTile(
                shown[i],
                big: big,
                // Profile on phones: a full-size Claim; the points as a honey hexagon and a number.
                claimHeight: page && !wide ? 44 : null,
                coin: page,
                onClaim: () => claimMission(context, ref, shown[i]),
              ),
            ),
          ],
        ],
      );
    }

    final shop = layout == _Layout.sheet
        ? FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: look.soft,
              foregroundColor: look.link,
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: hiveText(13, weight: FontWeight.w600),
            ),
            onPressed: widget.onShop,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text('Spend points in the shop', maxLines: 1, overflow: TextOverflow.ellipsis)),
                Icon(Icons.chevron_right_rounded, size: 18),
              ],
            ),
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: look.link,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 36),
                textStyle: hiveText(12, weight: FontWeight.w600),
              ),
              onPressed: widget.onShop,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text('Spend points on borders & badges', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  Icon(Icons.chevron_right_rounded, size: 16),
                ],
              ),
            ),
          );

    if (layout == _Layout.panel) {
      // A white card with a dark top, as Home's side column has it.
      return DecoratedBox(
        decoration: BoxDecoration(
          color: look.card,
          borderRadius: BorderRadius.circular(22),
          border: look.dark ? Border.all(color: look.line) : null,
          boxShadow: look.dark
              ? null
              : const [
                  BoxShadow(color: Color(0x1FE8890C), offset: Offset(0, 1)),
                  BoxShadow(color: Color(0x1A8A5A10), blurRadius: 28, offset: Offset(0, 10)),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlowCard(
                backdrop: Backdrop.missionsTop,
                radius: 0,
                sparkles: const Sparkles(
                  hexes: [FloatingHex(x: 1, dx: -48, y: 1, dy: -53, width: 60, height: 69, color: Color(0x1FF5A524), period: 10)],
                  twinkles: [Twinkle(x: 0.6, y: 0.28, period: 2.6)],
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: header,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [toggle, const SizedBox(height: 12), list, const SizedBox(height: 12), shop],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final children = [
      if (layout == _Layout.sheet) ...[
        Center(
          child: Container(
            width: 40,
            height: 5,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(color: look.dark ? look.line : const Color(0xFFE6D6B4), borderRadius: BorderRadius.circular(3)),
          ),
        ),
      ],
      header,
      SizedBox(height: page && !wide ? 12 : 14),
      if (layout == _Layout.sheet || wide) ...[
        Text(
          'Finish them for points and XP. Points buy borders, badges and vouchers in the shop.',
          style: TextStyle(fontSize: wide ? 12 : 13, color: look.inkSoft, height: 1.45),
        ),
        const SizedBox(height: 14),
      ],
      toggle,
      SizedBox(height: big ? 14 : 12),
      list,
      // Profile has the shop among its own places.
      if (!page) ...[SizedBox(height: big ? 14 : 12), shop],
    ];

    return switch (layout) {
      _Layout.sheet => ListView(controller: widget.controller, padding: const EdgeInsets.fromLTRB(16, 10, 16, 34), children: children),
      _Layout.panel || _Layout.page => Container(
        padding: EdgeInsets.all(wide ? 18 : 14),
        decoration: BoxDecoration(color: look.softer, border: Border.all(color: look.softBorder), borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    };
  }
}

class _MissionTile extends StatelessWidget {
  const _MissionTile(this.mission, {required this.big, required this.onClaim, this.claimHeight, this.coin = false});

  final Mission mission;
  final bool big;
  final Future<void> Function() onClaim;

  /// Claim's height, when not the tile's usual.
  final double? claimHeight;

  /// The reward as a honey hexagon and a number, rather than "25 pts".
  final bool coin;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final m = mission;
    final count = m.count.clamp(0, m.target);
    final value = m.target == 0 ? 1.0 : count / m.target;
    final Widget end;
    if (m.claimable) {
      end = Entrance(
        pop: true,
        delay: const Duration(milliseconds: 300),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(big ? 12 : 10),
            boxShadow: [BoxShadow(color: HiveLook.honeyDeep.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4))],
          ),
          child: BusyButton(
            key: ValueKey('claim-${m.id}'),
            label: 'Claim',
            onPressed: onClaim,
            style: FilledButton.styleFrom(
              backgroundColor: HiveLook.honey,
              foregroundColor: HiveLook.propolis,
              minimumSize: Size(0, claimHeight ?? (big ? 44 : 36)),
              padding: EdgeInsets.symmetric(horizontal: big ? 16 : (claimHeight != null ? 14 : 12)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(big ? 12 : 10)),
              textStyle: hiveText(big || claimHeight != null ? 13 : 12, weight: FontWeight.w700),
            ),
          ),
        ),
      );
    } else if (m.claimed) {
      end = Entrance(
        pop: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, size: big ? 19 : 18, color: look.green),
            const SizedBox(width: 3),
            Text('Done', style: TextStyle(fontSize: big ? 13 : 12, fontWeight: FontWeight.w600, color: look.green)),
          ],
        ),
      );
    } else if (coin) {
      end = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Hex(width: 10, height: 12, color: HiveLook.honey),
          const SizedBox(width: 4),
          Text(
            HiveFormat.count(m.rewardPoints),
            semanticsLabel: '${m.rewardPoints} points',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: look.ink),
          ),
        ],
      );
    } else {
      end = Text.rich(
        TextSpan(
          text: HiveFormat.count(m.rewardPoints),
          children: [TextSpan(text: ' pts', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: look.muted))],
        ),
        semanticsLabel: '${m.rewardPoints} points',
        style: TextStyle(fontSize: big ? 14 : 13, fontWeight: FontWeight.w700, color: look.ink),
      );
    }
    return Container(
      padding: EdgeInsets.all(big ? 12 : 10),
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(big ? 16 : 14)),
      child: Row(
        children: [
          Hex(
            width: big ? 34 : 30,
            height: big ? 39 : 34,
            color: m.completed ? HiveLook.honey : look.tile,
            child: Icon(missionIcon(m), size: big ? 19 : 17, color: m.completed || !look.dark ? HiveLook.propolis : HiveLook.honeyBright),
          ),
          SizedBox(width: big ? 12 : 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.title, style: TextStyle(fontSize: big ? 14 : 13, fontWeight: FontWeight.w600, color: look.ink)),
                SizedBox(height: big ? 6 : 5),
                _MissionBar(value: value.toDouble(), label: m.title),
                SizedBox(height: big ? 6 : 5),
                Text(
                  '$count / ${m.target} · +${m.rewardPoints} points · +${m.rewardXp} XP',
                  style: TextStyle(fontSize: 11, color: look.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          end,
        ],
      ),
    );
  }
}

class _MissionBar extends StatelessWidget {
  const _MissionBar({required this.value, required this.label});

  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Semantics(
      label: '$label progress',
      value: '${(value * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          height: 6,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => ColoredBox(
              color: look.soft,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(widthFactor: v, heightFactor: 1, child: const ColoredBox(color: HiveLook.honey)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
