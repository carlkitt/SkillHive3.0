import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/providers.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/hive_3d.dart';
import '../widgets/hive_look.dart';
import 'home/home_frame.dart';
import 'profile/missions.dart';

/// The leaderboard of the "SkillHive — Leaderboard" designs (desktop and phone).
///
/// The Hive ranks this month (the season) for Students or Tutors, of every college or one: the
/// top three on a podium under the lights, everyone after them with a bar against the leader.
/// The Hall of Fame keeps each past season's top Student and top Tutor. You stay pinned at the
/// bottom, with what it takes to pass the next bee.
class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

const _hiveLine = 'Earn points from missions and sessions to climb the hive.';
const _hallLine = 'Champions of past seasons, preserved in honey.';

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  bool _hall = false;
  String _role = 'learner';
  String _sort = 'points';
  String? _college;

  /// The colleges and the season the server last named, so the chips stay put while another
  /// board loads.
  List<String> _colleges = const [];
  Leaderboard? _lastBoard;

  LeaderboardQuery get _query => ('hive', _role, _sort, _college);

  void _setRole(String role) {
    if (role == _role) return;
    setState(() {
      _role = role;
      // Students are ranked by points; Tutors open on sessions, as in the design.
      _sort = role == 'tutor' ? 'sessions' : 'points';
    });
  }

  void _setView(bool hall) => setState(() => _hall = hall);

  Future<void> _refresh() async {
    ref.invalidate(leaderboardProvider);
    if (_hall) ref.invalidate(leaderboardSeasonsProvider);
    try {
      await (_hall ? ref.read(leaderboardSeasonsProvider.future) : ref.read(leaderboardProvider(_query).future));
    } catch (_) {
      // The page shows the error, with Try again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = !isWide(context);
    final look = HiveLook.of(context);
    final board = ref.watch(leaderboardProvider(_query));
    final me = ref.watch(meProvider);
    final data = board.value;
    if (data != null) {
      _colleges = data.colleges;
      _lastBoard = data;
    }
    final season = _lastBoard == null ? null : _Season.of(_lastBoard!);

    final results = AsyncView<Leaderboard>(
      value: board,
      onRetry: () => ref.invalidate(leaderboardProvider(_query)),
      loading: const _Loading(),
      builder: (b) => _Results(key: ValueKey(_query), board: b, meId: me?.id, phone: phone, filtered: _college != null),
    );
    void setSort(String s) => setState(() => _sort = s);
    void setCollege(String? c) => setState(() => _college = c);

    final hive = phone
        ? <Widget>[
            Entrance(
              delay: const Duration(milliseconds: 100),
              child: Row(
                children: [
                  _RoleToggle(role: _role, phone: true, onChanged: _setRole),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: season == null ? null : _SeasonChip(season: season, phone: true),
                    ),
                  ),
                ],
              ),
            ),
            if (_role == 'tutor') ...[
              const SizedBox(height: 12),
              Entrance(child: _SortChips(sort: _sort, phone: true, onChanged: setSort)),
            ],
            const SizedBox(height: 12),
            Entrance(
              delay: const Duration(milliseconds: 150),
              child: _CollegeChips(colleges: _colleges, selected: _college, phone: true, onChanged: setCollege),
            ),
            const SizedBox(height: 12),
            results,
          ]
        : <Widget>[
            Entrance(
              delay: const Duration(milliseconds: 150),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _RoleToggle(role: _role, phone: false, onChanged: _setRole),
                        if (_role == 'tutor') Entrance(child: _SortChips(sort: _sort, phone: false, onChanged: setSort)),
                      ],
                    ),
                  ),
                  if (season != null) ...[const SizedBox(width: 10), _SeasonChip(season: season, phone: false)],
                ],
              ),
            ),
            const SizedBox(height: 20),
            Entrance(
              delay: const Duration(milliseconds: 200),
              child: _CollegeChips(colleges: _colleges, selected: _college, phone: false, onChanged: setCollege),
            ),
            const SizedBox(height: 20),
            results,
          ];
    final hall = <Widget>[
      if (phone) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(_hallLine, style: hiveText(13, weight: FontWeight.w400, color: look.muted)),
        ),
        const SizedBox(height: 12),
      ],
      _HallOfFame(phone: phone, seasonMonth: season?.month),
    ];

    final pinned = me != null && data != null && data.meInBoard ? _YouBar(board: data, me: me, phone: phone) : null;
    final Widget scroll;
    if (phone) {
      scroll = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(14, 18, 14, pinned == null ? 32 : 100),
        children: _hall ? hall : hive,
      );
    } else {
      scroll = SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(32, 44, 32, pinned == null ? 48 : 120),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Entrance(
                  delay: const Duration(milliseconds: 100),
                  child: _WideTitle(hall: _hall, onView: _setView),
                ),
                const SizedBox(height: 20),
                ...(_hall ? hall : hive),
              ],
            ),
          ),
        ),
      );
    }

    return HomeFrame(
      phoneHeader: _PhoneHeader(hall: _hall, onView: _setView),
      body: Stack(
        children: [
          Positioned.fill(
            child: RefreshIndicator(onRefresh: _refresh, color: HiveLook.honeyDeep, child: scroll),
          ),
          if (pinned != null)
            Positioned(
              left: phone ? 12 : 32,
              right: phone ? 12 : 32,
              bottom: phone ? 12 : 18,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Entrance(delay: const Duration(milliseconds: 700), child: pinned),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Colours of the Leaderboard design that the Home look doesn't have

/// The podium and the Hall of Fame cards.
const _stageTop = Color(0xFF33251A);
const _stageBottom = Color(0xFF231910);

/// Small text on the dark cards.
const _onDarkMuted = Color(0xFFC9BBA0);
const _openSpot = Color(0xFFB9A888);

/// Gold, silver and bronze: the rims of the top three and their pillars.
const _medals = [Color(0xFFF5A524), Color(0xFFC9C3B8), Color(0xFFC98A4B)];
const _pillars = [
  [Color(0xFFFFC24A), Color(0xFFF5A524)],
  [Color(0xFFE9E4DA), Color(0xFFC9C3B8)],
  [Color(0xFFE0A86C), Color(0xFFC98A4B)],
];

/// Each college keeps a colour for its hexagon.
const _collegeHues = [
  Color(0xFF6C5CE7),
  Color(0xFF1E9E6A),
  Color(0xFFC8326B),
  Color(0xFF2F7FD8),
  Color(0xFFD9822B),
  Color(0xFF0E9AA7),
  Color(0xFF8E44AD),
  Color(0xFF5E8C31),
];

Color _collegeColor(String name) => _collegeHues[name.codeUnits.fold<int>(7, (a, c) => (a * 31 + c) & 0x7fffffff) % _collegeHues.length];

/// Small honey-brown text on honey tints (the rank hexagons).
Color _honeyInk(HiveLook look) => look.dark ? HiveLook.honeyBright : const Color(0xFF8A5A10);

/// Icons on the cream cards (the metric, the season timer).
Color _honeyIcon(HiveLook look) => look.dark ? HiveLook.honey : HiveLook.honeyDeep;

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

/// "1st", "2nd", "11th".
String _ordinal(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  final suffix = teen
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$suffix';
}

/// "600 pts", "3 sessions", "4.9".
String _metric(String sort, num v) => switch (sort) {
  'sessions' => '${HiveFormat.count(v)} ${v == 1 ? 'session' : 'sessions'}',
  'rating' => v <= 0 ? '—' : v.toStringAsFixed(1),
  _ => '${HiveFormat.count(v)} pts',
};

String _spokenMetric(String sort, num v) => switch (sort) {
  'sessions' => '${HiveFormat.count(v)} ${v == 1 ? 'session' : 'sessions'}',
  'rating' => v <= 0 ? 'not rated yet' : 'rated ${v.toStringAsFixed(1)}',
  _ => '${HiveFormat.count(v)} points',
};

IconData _metricIcon(String sort) => switch (sort) {
  'sessions' => Icons.school_rounded,
  'rating' => Icons.star_rounded,
  _ => Icons.hexagon_rounded,
};

/// The month being ranked and how long it has left.
class _Season {
  const _Season(this.month, this.left);

  /// "December".
  final String month;

  /// "22 days", "5 hours".
  final String left;

  static _Season? of(Leaderboard b) {
    final from = b.periodFrom;
    final to = b.periodTo;
    if (from == null || to == null) return null;
    // The middle of the month, on the business clock, names it whatever the device's zone.
    final middle = HiveFormat.manila(from.add(to.difference(from) ~/ 2));
    final remaining = to.difference(DateTime.now());
    final String left;
    if (remaining.inMinutes >= 24 * 60) {
      final days = (remaining.inMinutes / (24 * 60)).ceil();
      left = '$days ${days == 1 ? 'day' : 'days'}';
    } else if (remaining.inMinutes >= 60) {
      final hours = (remaining.inMinutes / 60).ceil();
      left = '$hours ${hours == 1 ? 'hour' : 'hours'}';
    } else {
      left = 'under an hour';
    }
    return _Season(Season.monthNames[middle.month - 1], left);
  }
}

// ---------------------------------------------------------------------------------------------
// Headers and filters

/// Windows: the trophy and the title, the line under it, and The Hive | Hall of Fame.
class _WideTitle extends StatelessWidget {
  const _WideTitle({required this.hall, required this.onView});

  final bool hall;
  final ValueChanged<bool> onView;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.emoji_events_rounded, size: 30, color: _honeyIcon(look)),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Semantics(
                      header: true,
                      child: Text('Leaderboard', maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveTitle(28, color: look.ink)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(hall ? _hallLine : _hiveLine, style: hiveText(13, weight: FontWeight.w400, color: look.muted)),
            ],
          ),
        ),
        const SizedBox(width: 16),
        _ViewToggle(hall: hall, onChanged: onView),
      ],
    );
  }
}

/// Phones: the honey header with the trophy, the title, your Honey and you, then the views.
class _PhoneHeader extends ConsumerWidget {
  const _PhoneHeader({required this.hall, required this.onView});

  final bool hall;
  final ValueChanged<bool> onView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: ColoredBox(
        color: HiveLook.honey,
        child: Stack(
          children: [
            Positioned(left: 0, right: 0, top: top - 10, height: 110, child: const BarBee(phone: true)),
            Padding(
              padding: EdgeInsets.fromLTRB(16, top + 10, 16, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Hex(width: 32, height: 37, color: HiveLook.propolis, child: Icon(Icons.emoji_events_rounded, size: 19, color: HiveLook.honey)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Leaderboard',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: hiveTitle(21, color: HiveLook.propolis, weight: FontWeight.w800),
                          ),
                        ),
                      ),
                      if (me != null) ...[
                        const HoneyBalance(height: 34),
                        const SizedBox(width: 8),
                        MeHexButton(me: me, width: 34),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  _ViewToggle(hall: hall, onChanged: onView, onHoney: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Hive | Hall of Fame: on a white strip (windows) or on the honey (phones).
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.hall, required this.onChanged, this.onHoney = false});

  final bool hall;
  final ValueChanged<bool> onChanged;
  final bool onHoney;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    Widget part(bool value, String label, IconData icon, IconData selectedIcon, String key) {
      final selected = hall == value;
      final fg = selected ? (onHoney ? HiveLook.honeyBright : look.selectedText) : (onHoney ? HiveLook.propolis : look.inkSoft);
      final button = Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: label,
        onTap: () => onChanged(value),
        child: Material(
          key: ValueKey(key),
          color: selected ? (onHoney ? HiveLook.propolis : look.selectedFill) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            hoverColor: onHoney ? HiveLook.propolis.withValues(alpha: 0.08) : look.softer,
            onTap: () {
              if (!selected) onChanged(value);
            },
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(selected ? selectedIcon : icon, size: 18, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hiveText(13, weight: selected || onHoney ? FontWeight.w600 : FontWeight.w500, color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return onHoney ? Expanded(child: button) : button;
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: onHoney ? HiveLook.propolis.withValues(alpha: 0.12) : look.card,
        border: onHoney ? null : Border.all(color: look.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: onHoney ? MainAxisSize.max : MainAxisSize.min,
        children: [
          part(false, 'The Hive', Icons.hive_outlined, Icons.hive_rounded, 'leaderboard-hive'),
          const SizedBox(width: 2),
          part(true, 'Hall of Fame', Icons.workspace_premium_outlined, Icons.workspace_premium_rounded, 'leaderboard-hall'),
        ],
      ),
    );
  }
}

/// Students | Tutors, on a honey strip.
class _RoleToggle extends StatelessWidget {
  const _RoleToggle({required this.role, required this.phone, required this.onChanged});

  final String role;
  final bool phone;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final quiet = look.dark ? look.inkSoft : readableOn(const Color(0xFF8A6A2B), look.soft);
    Widget part(String value, String label, IconData icon) {
      final selected = role == value;
      final fg = selected ? look.ink : quiet;
      return Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: label,
        onTap: () => onChanged(value),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? look.card : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected ? [BoxShadow(color: HiveLook.propolis.withValues(alpha: 0.12), blurRadius: 3, offset: const Offset(0, 1))] : null,
          ),
          child: Material(
            key: ValueKey('leaderboard-role-$value'),
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => onChanged(value),
              child: Container(
                height: phone ? 36 : 32,
                padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 14),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: fg),
                    SizedBox(width: phone ? 5 : 6),
                    Text(label, maxLines: 1, style: hiveText(13, weight: selected ? FontWeight.w600 : FontWeight.w500, color: fg)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: look.soft, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          part('learner', 'Students', Icons.school_outlined),
          const SizedBox(width: 2),
          part('tutor', 'Tutors', Icons.co_present_outlined),
        ],
      ),
    );
  }
}

/// A rounded chip: propolis when chosen, white with a line otherwise.
class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.height,
    this.icon,
    this.hex,
    this.padding = 12,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double height;
  final IconData? icon;

  /// A college's colour, as a small hexagon before the label.
  final Color? hex;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final fg = selected ? (look.dark ? HiveLook.propolis : (hex != null ? Colors.white : HiveLook.honeyBright)) : (hex != null ? look.ink : look.inkSoft);
    final shape = StadiumBorder(side: BorderSide(color: selected ? look.selectedFill : look.line));
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: label,
      onTap: onTap,
      child: Material(
        color: selected ? look.selectedFill : look.card,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          hoverColor: selected ? null : look.softer,
          onTap: onTap,
          // No alignment: in a Wrap the chip keeps to its label's width.
          child: Container(
            height: height,
            padding: EdgeInsets.symmetric(horizontal: padding),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 5)],
                if (hex != null) ...[Hex(width: 10, height: 12, color: hex), const SizedBox(width: 6)],
                Text(label, maxLines: 1, style: hiveText(12, weight: FontWeight.w500, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tutors only: Rank by Most sessions, Top rated or Points.
class _SortChips extends StatelessWidget {
  const _SortChips({required this.sort, required this.phone, required this.onChanged});

  final String sort;
  final bool phone;
  final ValueChanged<String> onChanged;

  static const _sorts = [
    ('sessions', 'Most sessions', Icons.school_outlined),
    ('rating', 'Top rated', Icons.star_outline_rounded),
    ('points', 'Points', Icons.hexagon_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final (value, label, icon) in _sorts)
        _Chip(
          key: ValueKey('leaderboard-sort-$value'),
          label: label,
          icon: icon,
          selected: sort == value,
          height: phone ? 34 : 30,
          onTap: () => onChanged(value),
        ),
    ];
    if (phone) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: c)]),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Rank by', style: hiveText(12, weight: FontWeight.w400, color: HiveLook.of(context).muted)),
        for (final c in chips) Padding(padding: const EdgeInsets.only(left: 6), child: c),
      ],
    );
  }
}

/// All colleges, then each college the server knows, with its colour.
class _CollegeChips extends StatelessWidget {
  const _CollegeChips({required this.colleges, required this.selected, required this.phone, required this.onChanged});

  final List<String> colleges;
  final String? selected;
  final bool phone;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final chips = [
      _Chip(
        key: const ValueKey('leaderboard-college-all'),
        label: 'All colleges',
        hex: HiveLook.honey,
        selected: selected == null,
        height: phone ? 34 : 32,
        padding: phone ? 13 : 14,
        onTap: () => onChanged(null),
      ),
      for (final c in colleges)
        _Chip(
          key: ValueKey('leaderboard-college-$c'),
          label: c,
          hex: _collegeColor(c),
          selected: selected == c,
          height: phone ? 34 : 32,
          padding: phone ? 13 : 14,
          onTap: () => onChanged(c),
        ),
    ];
    if (phone) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: c)]),
      );
    }
    // A mouse can't drag a row sideways: on windows the chips wrap.
    return Wrap(spacing: 8, runSpacing: 8, children: chips);
  }
}

/// "December season ends in 22 days" (phones: "22 days left").
class _SeasonChip extends StatelessWidget {
  const _SeasonChip({required this.season, required this.phone});

  final _Season season;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final strong = hiveText(phone ? 11 : 12, weight: FontWeight.w600, color: look.ink);
    final plain = hiveText(phone ? 11 : 12, weight: FontWeight.w400, color: look.inkSoft);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: phone ? 9 : 12, vertical: 7),
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(phone ? 11 : 12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: phone ? 16 : 17, color: _honeyIcon(look)),
          SizedBox(width: phone ? 5 : 8),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: phone
                    ? [TextSpan(text: season.left, style: strong), TextSpan(text: ' left', style: plain)]
                    : [TextSpan(text: '${season.month} season ends in ', style: plain), TextSpan(text: season.left, style: strong)],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 60),
    child: Center(child: CircularProgressIndicator(color: HiveLook.honeyDeep)),
  );
}

// ---------------------------------------------------------------------------------------------
// The Hive

/// The podium and the rows after it, or the empty board.
class _Results extends StatelessWidget {
  const _Results({super.key, required this.board, required this.meId, required this.phone, required this.filtered});

  final Leaderboard board;
  final String? meId;
  final bool phone;

  /// One college is chosen.
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final entries = board.entries;
    if (entries.isEmpty) return _EmptyBoard(board: board, filtered: filtered, phone: phone);
    final top = entries.first.value <= 0 ? 1 : entries.first.value;
    final tutors = board.role == 'tutor';
    void open(LeaderboardEntry e) => context.push('/tutor/${e.person.id}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Entrance(
          delay: const Duration(milliseconds: 250),
          child: _Podium(top: entries.take(3).toList(), sort: board.sort, meId: meId, phone: phone, onOpen: tutors ? open : null),
        ),
        if (entries.length > 3) ...[
          SizedBox(height: phone ? 12 : 20),
          for (var i = 3; i < entries.length; i++) ...[
            if (i > 3) const SizedBox(height: 8),
            Entrance(
              // Rows past the first screenful come in together.
              delay: Duration(milliseconds: 500 + 70 * math.min(i - 3, 8)),
              child: _RankRow(
                entry: entries[i],
                sort: board.sort,
                share: entries[i].value / top,
                me: entries[i].person.id == meId,
                phone: phone,
                onTap: tutors ? () => open(entries[i]) : null,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// No one on this board yet.
class _EmptyBoard extends StatelessWidget {
  const _EmptyBoard({required this.board, required this.filtered, required this.phone});

  final Leaderboard board;
  final bool filtered;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final how = switch ((board.role, board.sort)) {
      ('tutor', 'sessions') => 'Teach a session this month to be the first.',
      ('tutor', 'rating') => 'Tutors appear here once learners rate them.',
      _ => 'Finish a mission or session to be the first.',
    };
    return Entrance(
      child: _Dashed(
        color: look.dark ? look.softBorder : const Color(0xFFE6D6B4),
        radius: 22,
        child: Container(
          decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(22)),
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: phone ? 40 : 60),
          child: Column(
            children: [
              Bobbing(child: Icon(Icons.emoji_nature_rounded, size: phone ? 36 : 40, color: _honeyIcon(look))),
              const SizedBox(height: 10),
              Text(
                filtered ? 'No bees from this college on the board yet.' : 'No bees on this board yet.',
                textAlign: TextAlign.center,
                style: hiveText(phone ? 13 : 14, weight: FontWeight.w500, color: look.inkSoft),
              ),
              const SizedBox(height: 4),
              Text(how, textAlign: TextAlign.center, style: hiveText(12, weight: FontWeight.w400, color: look.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The top three on their pillars, second | first | third, under the lights.
class _Podium extends StatelessWidget {
  const _Podium({required this.top, required this.sort, required this.meId, required this.phone, required this.onOpen});

  final List<LeaderboardEntry> top;
  final String sort;
  final String? meId;
  final bool phone;
  final void Function(LeaderboardEntry e)? onOpen;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(phone ? 24 : 26);
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        children: [
          Positioned.fill(
            child: Ticking(
              builder: (context, seconds) => RepaintBoundary(child: CustomPaint(painter: _StagePainter(phone: phone, seconds: seconds))),
            ),
          ),
          Padding(
            padding: phone ? const EdgeInsets.fromLTRB(14, 22, 14, 0) : const EdgeInsets.fromLTRB(28, 30, 28, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (column, place) in const [(0, 1), (1, 0), (2, 2)]) ...[
                  if (column > 0) SizedBox(width: phone ? 8 : 14),
                  Expanded(
                    child: _PodiumPlace(
                      place: place,
                      column: column,
                      entry: place < top.length ? top[place] : null,
                      sort: sort,
                      me: place < top.length && top[place].person.id == meId,
                      phone: phone,
                      onOpen: onOpen,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PodiumPlace extends StatelessWidget {
  const _PodiumPlace({
    required this.place,
    required this.column,
    required this.entry,
    required this.sort,
    required this.me,
    required this.phone,
    required this.onOpen,
  });

  /// 0 for the first.
  final int place;
  final int column;
  final LeaderboardEntry? entry;
  final String sort;
  final bool me;
  final bool phone;
  final void Function(LeaderboardEntry e)? onOpen;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final first = place == 0;
    final pillarHeight = (phone ? const [96.0, 70.0, 54.0] : const [130.0, 96.0, 72.0])[place];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (e == null)
          Entrance(delay: const Duration(milliseconds: 600), child: _OpenSpot(phone: phone))
        else
          Entrance(
            pop: true,
            delay: Duration(milliseconds: 550 + 120 * column),
            child: _PodiumPerson(entry: e, place: place, sort: sort, me: me, phone: phone, onTap: onOpen == null ? null : () => onOpen!(e)),
          ),
        SizedBox(height: phone ? 10 : 14),
        _Play(
          delay: Duration(milliseconds: 350 + 120 * place),
          duration: const Duration(milliseconds: 900),
          curve: const Cubic(0.2, 0.8, 0.2, 1),
          builder: (context, t, child) => Transform(alignment: Alignment.bottomCenter, transform: Matrix4.diagonal3Values(1, t, 1), child: child),
          child: ExcludeSemantics(
            child: SizedBox(
              height: pillarHeight,
              width: double.infinity,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Ticking(
                      builder: (context, seconds) => RepaintBoundary(child: CustomPaint(painter: _PillarPainter(place: place, phone: phone, seconds: seconds))),
                    ),
                  ),
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: phone ? 10 : 14),
                      child: Text(
                        '${e?.rank ?? place + 1}',
                        style: hiveTitle(first ? (phone ? 30 : 40) : (phone ? 24 : 30), weight: FontWeight.w800, color: HiveLook.propolis, height: 1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PodiumPerson extends StatelessWidget {
  const _PodiumPerson({required this.entry, required this.place, required this.sort, required this.me, required this.phone, this.onTap});

  final LeaderboardEntry entry;
  final int place;
  final String sort;
  final bool me;
  final bool phone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = entry.person;
    final first = place == 0;
    final size = first ? (phone ? 72.0 : 96.0) : (phone ? 58.0 : 78.0);
    final inner = size - (phone ? 7 : 8);
    final college = p.user.college;
    final name = phone ? _firstName(p.fullName) : p.fullName;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (first) ...[_Crown(size: phone ? 28 : 34), SizedBox(height: phone ? 4 : 6)],
        Hex(
          width: size,
          height: size * 1.15,
          color: _medals[place],
          child: HexFace(id: p.id, initials: p.initials, name: p.fullName, avatarUrl: p.avatarUrl, width: inner),
        ),
        SizedBox(height: phone ? 6 : 8),
        Text(
          me ? '$name (you)' : name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: hiveText(phone ? 13 : 15, color: Colors.white),
        ),
        if (!phone) ...[
          const SizedBox(height: 6),
          Text(
            [?college, 'Lv ${p.level}'].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: hiveText(11, weight: FontWeight.w400, color: _onDarkMuted),
          ),
        ],
        SizedBox(height: phone ? 4 : 8),
        Container(
          padding: EdgeInsets.symmetric(horizontal: phone ? 7 : 10, vertical: phone ? 3 : 4),
          decoration: BoxDecoration(color: HiveLook.honey.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(phone ? 8 : 10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_metricIcon(sort), size: phone ? 13 : 15, color: HiveLook.honeyBright),
              SizedBox(width: phone ? 3 : 5),
              Flexible(
                child: Text(
                  _metric(sort, entry.value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hiveText(phone ? 11 : 13, weight: FontWeight.w700, color: HiveLook.honeyBright),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Semantics(
      label: '${_ordinal(entry.rank)} place: ${p.fullName}${me ? ' (you)' : ''}, ${[?college, 'level ${p.level}'].join(', ')}, ${_spokenMetric(sort, entry.value)}',
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: onTap == null
          ? body
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(onTap: onTap, child: body),
            ),
    );
  }
}

/// A place on the podium nobody has taken yet.
class _OpenSpot extends StatelessWidget {
  const _OpenSpot({required this.phone});

  final bool phone;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Open spot, could be you',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Hex(
            width: phone ? 54 : 70,
            height: phone ? 62 : 80,
            color: HiveLook.honey.withValues(alpha: 0.12),
            child: Bobbing(child: Icon(Icons.emoji_nature_outlined, size: phone ? 22 : 26, color: HiveLook.honey)),
          ),
          SizedBox(height: phone ? 5 : 6),
          Text(
            phone ? 'Open spot' : 'Open spot\ncould be you',
            textAlign: TextAlign.center,
            style: hiveText(phone ? 11 : 12, weight: FontWeight.w400, color: _openSpot, height: 1.3),
          ),
        ],
      ),
    );
  }
}

/// The crown over the first, rocking.
class _Crown extends StatelessWidget {
  const _Crown({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final crown = CrownIcon(size: size, color: HiveLook.honey);
    return Ticking(
      builder: (context, seconds) => seconds == null
          ? crown
          : ValueListenableBuilder<double>(
              valueListenable: seconds,
              child: crown,
              builder: (context, s, child) {
                final f = _wave(s, 3);
                return Transform.translate(
                  offset: Offset(0, -4 * f),
                  child: Transform.rotate(angle: (-6 + 12 * f) * math.pi / 180, child: child),
                );
              },
            ),
    );
  }
}

/// One bee after the podium: rank, face, name, a bar against the leader, and the score.
class _RankRow extends StatefulWidget {
  const _RankRow({required this.entry, required this.sort, required this.share, required this.me, required this.phone, this.onTap});

  final LeaderboardEntry entry;
  final String sort;

  /// Of the leader's score.
  final double share;
  final bool me;
  final bool phone;
  final VoidCallback? onTap;

  @override
  State<_RankRow> createState() => _RankRowState();
}

class _RankRowState extends State<_RankRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final e = widget.entry;
    final p = e.person;
    final phone = widget.phone;
    final college = p.user.college;
    final name = widget.me ? '${p.fullName} (you)' : p.fullName;
    final details = [?college, phone ? 'Lv ${p.level}' : 'Level ${p.level}'].join(' · ');
    final nameStyle = hiveText(phone ? 14 : 15, color: look.ink);
    final detailStyle = hiveText(phone ? 11 : 12, weight: FontWeight.w400, color: look.muted);
    final bar = _ShareBar(share: widget.share, height: phone ? 5 : 6, track: look.soft);
    final rank = Hex(
      width: phone ? 28 : 32,
      height: phone ? 32 : 36,
      color: look.soft,
      child: Text(
        '${e.rank}',
        maxLines: 1,
        style: hiveText(phone ? 12 : 13, weight: FontWeight.w700, color: _honeyInk(look)),
      ),
    );
    final metric = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(_metricIcon(widget.sort), size: phone ? 15 : 17, color: _honeyIcon(look)),
        SizedBox(width: phone ? 3 : 5),
        Text(_metric(widget.sort, e.value), maxLines: 1, style: hiveText(phone ? 13 : 15, weight: FontWeight.w700, color: look.ink)),
      ],
    );
    final row = Row(
      children: [
        rank,
        SizedBox(width: phone ? 10 : 14),
        HexFace(id: p.id, initials: p.initials, name: p.fullName, avatarUrl: p.avatarUrl, width: phone ? 40 : 44),
        SizedBox(width: phone ? 10 : 14),
        Expanded(
          child: phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
                    const SizedBox(height: 3),
                    Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: detailStyle),
                    const SizedBox(height: 5),
                    bar,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle)),
                        const SizedBox(width: 8),
                        Flexible(child: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: detailStyle)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: bar),
                  ],
                ),
        ),
        SizedBox(width: phone ? 10 : 14),
        metric,
      ],
    );
    final radius = BorderRadius.circular(18);
    final lifted = _hover && !phone;
    return Semantics(
      label: 'Rank ${e.rank}: ${p.fullName}${widget.me ? ' (you)' : ''}, ${[?college, 'level ${p.level}'].join(', ')}, ${_spokenMetric(widget.sort, e.value)}',
      button: widget.onTap != null,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          transform: Matrix4.translationValues(lifted ? 4 : 0, 0, 0),
          decoration: BoxDecoration(
            color: widget.me ? look.softer : look.card,
            border: Border.all(color: widget.me ? HiveLook.honey : look.line, width: widget.me ? 1.5 : 1),
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF8A5A10).withValues(alpha: lifted ? (look.dark ? 0.3 : 0.08) : 0),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: widget.onTap,
              mouseCursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
              hoverColor: Colors.transparent,
              child: Padding(
                padding: phone ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10) : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How far a bee is behind the leader: honey on a honey track, filling in once.
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.share, required this.height, required this.track});

  final double share;
  final double height;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final fill = share.isFinite ? share.clamp(0.04, 1.0) : 0.04;
    final radius = BorderRadius.circular(height / 2);
    return ExcludeSemantics(
      child: Container(
        height: height,
        decoration: BoxDecoration(color: track, borderRadius: radius),
        alignment: Alignment.centerLeft,
        child: _Play(
          delay: const Duration(milliseconds: 500),
          duration: const Duration(milliseconds: 900),
          builder: (context, t, child) => FractionallySizedBox(widthFactor: fill * t, heightFactor: 1, child: child),
          child: DecoratedBox(decoration: BoxDecoration(color: HiveLook.honey, borderRadius: radius)),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The Hall of Fame

class _HallOfFame extends ConsumerWidget {
  const _HallOfFame({required this.phone, required this.seasonMonth});

  final bool phone;

  /// The month the Hive is ranking, for the empty Hall's promise.
  final String? seasonMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seasons = ref.watch(leaderboardSeasonsProvider);
    // A server from before the Hall of Fame answers 404.
    final error = seasons.error;
    if (seasons.value == null && error is ApiException && error.status == 404) {
      return const _EmptyHall(title: 'The Hall of Fame isn’t open yet.', body: 'It opens with the next SkillHive server update.');
    }
    return AsyncView<List<Season>>(
      value: seasons,
      onRetry: () => ref.invalidate(leaderboardSeasonsProvider),
      loading: const _Loading(),
      builder: (list) {
        if (list.isEmpty) {
          return _EmptyHall(
            title: 'No champions yet.',
            body: seasonMonth == null
                ? 'The first are crowned when this season ends.'
                : 'The first are crowned when the $seasonMonth season ends.',
          );
        }
        void open(Person p) => context.push('/tutor/${p.id}');
        final cards = [
          for (var i = 0; i < list.length; i++)
            Entrance(
              pop: true,
              delay: Duration(milliseconds: 150 + 100 * math.min(i, 6)),
              child: _FameCard(season: list[i], phone: phone, onTutor: open),
            ),
        ];
        if (phone) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(height: 12), cards[i]],
            ],
          );
        }
        return LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 720 ? 3 : (box.maxWidth >= 460 ? 2 : 1);
            final width = (box.maxWidth - 14 * (columns - 1)) / columns;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [for (final c in cards) SizedBox(width: width, child: c)],
            );
          },
        );
      },
    );
  }
}

class _EmptyHall extends StatelessWidget {
  const _EmptyHall({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Entrance(
      child: _Dashed(
        color: look.dark ? look.softBorder : const Color(0xFFE6D6B4),
        radius: 22,
        child: Container(
          decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(22)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
          child: Column(
            children: [
              Bobbing(child: Icon(Icons.workspace_premium_rounded, size: 40, color: _honeyIcon(look))),
              const SizedBox(height: 10),
              Text(title, textAlign: TextAlign.center, style: hiveText(14, weight: FontWeight.w500, color: look.inkSoft)),
              const SizedBox(height: 4),
              Text(body, textAlign: TextAlign.center, style: hiveText(12, weight: FontWeight.w400, color: look.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// One past season: its top Student and its top Tutor.
class _FameCard extends StatelessWidget {
  const _FameCard({required this.season, required this.phone, required this.onTutor});

  final Season season;
  final bool phone;
  final ValueChanged<Person> onTutor;

  @override
  Widget build(BuildContext context) {
    final student = season.student;
    final tutor = season.tutor;
    final title = Row(
      children: [
        const Icon(Icons.workspace_premium_rounded, size: 22, color: HiveLook.honey),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(season.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveText(15, color: Colors.white)),
          ),
        ),
      ],
    );
    final studentTile = _Champion(
      role: 'Top student',
      champion: student,
      stat: student == null ? null : _metric('points', student.value),
      medal: _medals[0],
      fill: HiveLook.honey.withValues(alpha: 0.1),
      phone: phone,
    );
    final tutorTile = _Champion(
      role: 'Top tutor',
      champion: tutor,
      stat: tutor == null ? null : _metric('sessions', tutor.value),
      medal: _medals[1],
      fill: Colors.white.withValues(alpha: 0.05),
      phone: phone,
      onTap: tutor == null ? null : () => onTutor(tutor.person),
    );
    if (phone) {
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22)),
        child: CustomPaint(
          painter: const _FameGlowPainter(),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: studentTile),
                      const SizedBox(width: 8),
                      Expanded(child: tutorTile),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: HiveLook.propolis, borderRadius: BorderRadius.circular(22)),
      child: Stack(
        children: [
          const Positioned.fill(child: HexPattern(opacity: 0.1)),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [title, const SizedBox(height: 14), studentTile, const SizedBox(height: 14), tutorTile],
            ),
          ),
        ],
      ),
    );
  }
}

/// "TOP STUDENT · Ana Lopez · 820 pts", in a hexagon with its medal's rim.
class _Champion extends StatelessWidget {
  const _Champion({
    required this.role,
    required this.champion,
    required this.stat,
    required this.medal,
    required this.fill,
    required this.phone,
    this.onTap,
  });

  final String role;
  final SeasonChampion? champion;
  final String? stat;
  final Color medal;
  final Color fill;
  final bool phone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = champion;
    final p = c?.person;
    final face = Hex(
      width: 46,
      height: 52,
      color: p == null ? Colors.white.withValues(alpha: 0.08) : medal,
      child: p == null
          ? Icon(Icons.emoji_nature_outlined, size: 20, color: HiveLook.honey.withValues(alpha: 0.6))
          : HexFace(id: p.id, initials: p.initials, name: p.fullName, avatarUrl: p.avatarUrl, width: 40),
    );
    final label = Text(
      role.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: phone ? TextAlign.center : TextAlign.start,
      style: hiveText(phone ? 10 : 11, color: HiveLook.honeyBright).copyWith(letterSpacing: phone ? 0.5 : 0.55),
    );
    final name = Text(
      p?.fullName ?? 'No champion',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: phone ? TextAlign.center : TextAlign.start,
      style: hiveText(phone ? 13 : 14, color: p == null ? _onDarkMuted : Colors.white),
    );
    final detail = Text(
      stat ?? 'Nobody this season',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: phone ? TextAlign.center : TextAlign.start,
      style: hiveText(phone ? 11 : 12, weight: FontWeight.w400, color: _onDarkMuted),
    );
    final body = phone
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [face, const SizedBox(height: 6), label, const SizedBox(height: 6), name, const SizedBox(height: 6), detail],
          )
        : Row(
            children: [
              face,
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, name, detail]),
              ),
            ],
          );
    final radius = BorderRadius.circular(14);
    return Semantics(
      label: '$role: ${p == null ? 'no champion' : '${p.fullName}, ${stat ?? ''}'}',
      button: onTap != null,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: fill,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(padding: phone ? const EdgeInsets.symmetric(horizontal: 8, vertical: 12) : const EdgeInsets.all(10), child: body),
        ),
      ),
    );
  }
}

/// The phone cards' background: a honey glow from the top-left corner over the dark.
class _FameGlowPainter extends CustomPainter {
  const _FameGlowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // linear-gradient(160deg, …): from the top, a little to the left.
    final angle = 160 * math.pi / 180;
    final dir = Offset(math.sin(angle), -math.cos(angle));
    final half = (size.width * dir.dx.abs() + size.height * dir.dy.abs()) / 2;
    final c = rect.center;
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(c - dir * half, c + dir * half, const [_stageTop, _stageBottom]));
    _ellipse(canvas, size, const Offset(0, 0), const Offset(0.6, 0.8), const [Color(0x38FFC24A), Color(0x00FFC24A)], const [0, 0.7]);
  }

  @override
  bool shouldRepaint(_FameGlowPainter old) => false;
}

// ---------------------------------------------------------------------------------------------
// You

/// You, pinned over the bottom of the page: your rank, how far to the next bee, and a mission.
class _YouBar extends StatelessWidget {
  const _YouBar({required this.board, required this.me, required this.phone});

  final Leaderboard board;
  final Me me;
  final bool phone;

  /// What it takes to pass the bee just ahead of you.
  String get _hint {
    final entries = board.entries;
    final mine = board.meValue;
    if (entries.isEmpty) return 'Be the first on this board';
    if (board.meRank == 1) return 'You’re top of the hive. Keep buzzing!';
    LeaderboardEntry? ahead;
    for (final e in entries) {
      if (e.value > mine) ahead = e;
    }
    if (ahead == null) return 'Keep buzzing to climb the hive';
    final name = _firstName(ahead.person.fullName);
    final need = (ahead.value - mine).floor() + 1;
    return switch (board.sort) {
      'rating' => mine <= 0 ? 'Get your first rating to join the board' : 'Great sessions lift your rating past $name',
      'sessions' => 'Teach $need ${mine <= 0 ? '' : 'more '}${need == 1 ? 'session' : 'sessions'} to pass $name',
      _ => 'Earn ${HiveFormat.count(need)} pts to pass $name',
    };
  }

  @override
  Widget build(BuildContext context) {
    final rank = board.meRank;
    final metric = _metric(board.sort, board.meValue);
    final person = me.person;
    final face = Hex(
      width: phone ? 38 : 40,
      height: phone ? 44 : 46,
      color: HiveLook.honey,
      child: HexFace(id: me.id, initials: person.initials, name: person.fullName, avatarUrl: person.avatarUrl, width: phone ? 33 : 35),
    );
    final mission = FilledButton.icon(
      key: const ValueKey('leaderboard-mission'),
      style: FilledButton.styleFrom(
        backgroundColor: HiveLook.honey,
        foregroundColor: HiveLook.propolis,
        minimumSize: const Size(0, 40),
        padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: hiveText(phone ? 12 : 13, weight: FontWeight.w600),
      ),
      onPressed: () => showMissionsSheet(context),
      icon: Icon(Icons.flag_outlined, size: phone ? 17 : 18),
      label: Text(phone ? 'Mission' : 'Do a mission'),
    );
    final hint = _hint;
    final where = rank == null ? 'not ranked yet' : '${_ordinal(rank)} place';
    final spoken = 'You: $where, ${_spokenMetric(board.sort, board.meValue)}. $hint';

    final Widget row;
    if (phone) {
      row = Row(
        children: [
          face,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('You', style: hiveText(14, color: Colors.white)),
                    const SizedBox(width: 6),
                    if (rank != null) ...[
                      Text('#$rank', style: hiveText(12, weight: FontWeight.w700, color: Colors.white)),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(metric, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveText(12, weight: FontWeight.w700, color: HiveLook.honeyBright)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveText(11, weight: FontWeight.w400, color: _onDarkMuted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          mission,
        ],
      );
    } else {
      row = Row(
        children: [
          Hex(
            width: 32,
            height: 36,
            color: HiveLook.honey.withValues(alpha: 0.18),
            child: Text(rank == null ? '—' : '$rank', maxLines: 1, style: hiveText(14, weight: FontWeight.w700, color: HiveLook.honeyBright)),
          ),
          const SizedBox(width: 14),
          face,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'You', style: hiveText(15, color: Colors.white)),
                      TextSpan(text: ' · $where', style: hiveText(13, weight: FontWeight.w400, color: _onDarkMuted)),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveText(12, weight: FontWeight.w400, color: _onDarkMuted)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          mission,
          const SizedBox(width: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text(metric, textAlign: TextAlign.right, style: hiveText(16, weight: FontWeight.w700, color: HiveLook.honeyBright)),
          ),
        ],
      );
    }
    return Container(
      key: const ValueKey('leaderboard-you'),
      padding: phone ? const EdgeInsets.fromLTRB(12, 10, 10, 10) : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: HiveLook.propolis,
        borderRadius: BorderRadius.circular(phone ? 18 : 20),
        boxShadow: [BoxShadow(color: HiveLook.propolis.withValues(alpha: 0.3), blurRadius: phone ? 30 : 34, offset: const Offset(0, 14))],
      ),
      // The button speaks for itself; the rest is read as one line.
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(child: Semantics(label: spoken, excludeSemantics: true, child: ExcludeSemantics(child: row))),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Painting and motion

/// 0 → 1 → 0 over [period] seconds, easing in and out at each end (the design's keyframes).
double _wave(double s, double period, [double delay = 0]) {
  final t = ((s - delay) % period) / period;
  return Curves.easeInOut.transform(t < 0.5 ? t * 2 : 2 - t * 2);
}

/// A CSS `radial-gradient(ellipse rx ry at x y, …)`: [center] and [radii] as shares of [size].
void _ellipse(Canvas canvas, Size size, Offset center, Offset radii, List<Color> colors, List<double> stops) {
  final c = Offset(size.width * center.dx, size.height * center.dy);
  final rx = size.width * radii.dx;
  final ry = size.height * radii.dy;
  if (rx <= 0 || ry <= 0) return;
  canvas.save();
  canvas.translate(c.dx, c.dy);
  canvas.scale(rx, ry);
  canvas.drawRect(
    Rect.fromLTRB(-c.dx / rx, -c.dy / ry, (size.width - c.dx) / rx, (size.height - c.dy) / ry),
    Paint()..shader = ui.Gradient.radial(Offset.zero, 1, colors, stops),
  );
  canvas.restore();
}

/// The podium's stage: the dark with honey glows, beams of light, drifting hexagons and twinkles.
class _StagePainter extends CustomPainter {
  _StagePainter({required this.phone, required this.seconds}) : super(repaint: seconds);

  final bool phone;
  final ValueListenable<double>? seconds;

  /// (left, top as shares; width, height; colour; period, delay in seconds).
  static const _wideHexes = [
    (0.06, 0.18, 46.0, 53.0, Color(0x1AF5A524), 9.0, 0.0),
    (0.26, 0.08, 18.0, 21.0, Color(0x38F5A524), 7.0, 1.0),
    (0.69, 0.12, 28.0, 32.0, Color(0x29FFC24A), 8.0, 0.5),
    (0.90, 0.30, 60.0, 69.0, Color(0x12F5A524), 11.0, 2.0),
    (0.38, 0.42, 12.0, 14.0, Color(0x40FFC24A), 6.0, 1.5),
    (0.58, 0.38, 14.0, 16.0, Color(0x33FFC24A), 7.5, 0.8),
  ];
  static const _phoneHexes = [
    (0.04, 0.16, 30.0, 35.0, Color(0x1AF5A524), 9.0, 0.0),
    (0.84, 0.10, 22.0, 25.0, Color(0x29FFC24A), 8.0, 0.5),
    (0.30, 0.30, 10.0, 12.0, Color(0x40FFC24A), 6.0, 1.5),
  ];

  /// (left, top as shares; size; colour; glow; period, delay).
  static const _wideSparks = [
    (0.12, 0.52, 4.0, Color(0xFFFFD27A), 8.0, 2.6, 0.0),
    (0.33, 0.22, 3.0, Color(0xFFFFE7B0), 6.0, 3.2, 0.6),
    (0.46, 0.06, 4.0, Color(0xFFFFE7B0), 8.0, 2.2, 1.2),
    (0.62, 0.24, 3.0, Color(0xFFFFD27A), 6.0, 2.8, 0.3),
    (0.80, 0.10, 4.0, Color(0xFFFFE7B0), 8.0, 3.4, 1.6),
    (0.94, 0.58, 3.0, Color(0xFFFFD27A), 6.0, 2.4, 0.9),
  ];
  static const _phoneSparks = [
    (0.14, 0.48, 3.0, Color(0xFFFFD27A), 8.0, 2.6, 0.0),
    (0.46, 0.06, 3.0, Color(0xFFFFE7B0), 8.0, 2.2, 1.2),
    (0.72, 0.30, 3.0, Color(0xFFFFD27A), 6.0, 2.8, 0.3),
    (0.92, 0.54, 3.0, Color(0xFFFFE7B0), 6.0, 2.4, 0.9),
  ];

  /// A beam of light from above: a trapezoid [width] wide, narrow by [inset] at the top.
  void _beam(Canvas canvas, {required double x, required double width, required double height, required double inset, required double turn, required List<Color> colors, required List<double> stops, required double opacity}) {
    canvas.save();
    canvas.translate(x, -10);
    canvas.rotate(turn * math.pi / 180);
    final half = width / 2;
    final path = Path()
      ..moveTo(-half + width * inset, 0)
      ..lineTo(half - width * inset, 0)
      ..lineTo(half, height)
      ..lineTo(-half, height)
      ..close();
    final faded = [for (final c in colors) c.withValues(alpha: c.a * opacity)];
    canvas.drawPath(path, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, height), faded, stops));
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final s = seconds?.value;
    final w = size.width;
    final h = size.height;

    // The stage, then the glows in the corners and from above (the last listed in CSS first).
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), const [_stageTop, _stageBottom]));
    _ellipse(canvas, size, Offset(phone ? 1 : 0.92, 1), Offset(phone ? 0.5 : 0.4, 0.5), const [Color(0x2EE8890C), Color(0x00E8890C)], const [0, 0.7]);
    _ellipse(canvas, size, Offset(phone ? 0 : 0.08, 1), Offset(phone ? 0.5 : 0.4, 0.5), const [Color(0x38C98A4B), Color(0x00C98A4B)], const [0, 0.7]);
    _ellipse(
      canvas,
      size,
      const Offset(0.5, -0.05),
      Offset(phone ? 0.6 : 0.55, 0.7),
      const [Color(0x61FFC24A), Color(0x14F5A524), Color(0x00F5A524)],
      const [0, 0.55, 0.75],
    );

    // The lights.
    const beamColors = [Color(0x47FFD682), Color(0x0FFFC24A), Color(0x00FFC24A)];
    final centre = s == null ? 0.7 : (phone ? 0.6 + 0.4 * _wave(s, 5) : 0.55 + 0.3 * _wave(s, 5));
    _beam(canvas, x: w / 2, width: phone ? 220 : 420, height: h * 1.1, inset: 0.4, turn: 0, colors: beamColors, stops: const [0, 0.6, 1], opacity: centre);
    if (!phone) {
      const side = [Color(0x1FFFD682), Color(0x00FFD682)];
      for (final (x, turn, delay) in const [(0.16, 14.0, 1.0), (0.84, -14.0, 2.0)]) {
        final o = s == null ? 0.7 : 0.55 + 0.3 * _wave(s, 6, delay);
        _beam(canvas, x: w * x, width: 220, height: h * 0.9, inset: 0.44, turn: turn, colors: side, stops: const [0, 0.7], opacity: o);
      }
    }

    // Hexagons drifting up and turning.
    for (final (x, y, hw, hh, color, period, delay) in phone ? _phoneHexes : _wideHexes) {
      final f = s == null ? 0.0 : _wave(s, period, delay);
      canvas.save();
      canvas.translate(w * x + hw / 2, h * y + hh / 2 - (phone ? 10 : 14) * f);
      canvas.rotate(12 * f * math.pi / 180);
      canvas.drawPath(hexagonPath(Size(hw, hh)).shift(Offset(-hw / 2, -hh / 2)), Paint()..color = color);
      canvas.restore();
    }

    // Twinkles.
    for (final (x, y, d, color, glow, period, delay) in phone ? _phoneSparks : _wideSparks) {
      final f = s == null ? 0.6 : _wave(s, period, delay);
      final opacity = 0.15 + 0.85 * f;
      final scale = 0.6 + 0.4 * f;
      final c = Offset(w * x + d / 2, h * y + d / 2);
      canvas.drawCircle(
        c,
        d / 2 * scale + glow / 3,
        Paint()
          ..color = HiveLook.honeyBright.withValues(alpha: 0.55 * opacity)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, glow / 2),
      );
      canvas.drawCircle(c, d / 2 * scale, Paint()..color = color.withValues(alpha: opacity));
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) => old.phone != phone || old.seconds != seconds;
}

/// A pillar of the podium: gold, silver or bronze, with a honeycomb and a shine that sweeps by.
class _PillarPainter extends CustomPainter {
  _PillarPainter({required this.place, required this.phone, required this.seconds}) : super(repaint: seconds);

  final int place;
  final bool phone;
  final ValueListenable<double>? seconds;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = Radius.circular(phone ? 14 : 16);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndCorners(Offset.zero & size, topLeft: r, topRight: r));
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), _pillars[place]));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, phone ? 5 : 6), Paint()..color = Colors.white.withValues(alpha: 0.45));
    final big = phone ? const Size(100, 115) : const Size(150, 173);
    canvas.drawPath(
      hexagonPath(big).shift(Offset(w / 2 - big.width / 2, h / 2 - (phone ? 40 : 60))),
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );
    if (!phone) {
      canvas.drawPath(hexagonPath(const Size(110, 127)).shift(Offset(w / 2 - 55, h / 2 - 40)), Paint()..color = HiveLook.propolis.withValues(alpha: 0.06));
      const edge = Color(0x1F2A1E0E);
      const clear = Color(0x002A1E0E);
      canvas.drawRect(
        Offset.zero & size,
        Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w, 0), const [edge, clear, clear, edge], const [0, 0.18, 0.82, 1]),
      );
    }

    // The shine: from 1.4 s, every 4 s, across in the first 60%.
    final s = seconds?.value;
    if (s != null && s >= 1.4) {
      final t = ((s - 1.4) % 4) / 4;
      final p = t < 0.6 ? Curves.easeInOut.transform(t / 0.6) : 1.0;
      final band = w * 0.4;
      final left = phone ? w * (-0.4 + 1.6 * p) : band * (-1.2 + 3.4 * p);
      // skewX(-20deg) about the middle: the top leans right.
      final lean = phone ? 0.0 : math.tan(20 * math.pi / 180) * h / 2;
      final path = Path()
        ..moveTo(left + lean, 0)
        ..lineTo(left + band + lean, 0)
        ..lineTo(left + band - lean, h)
        ..lineTo(left - lean, h)
        ..close();
      const glow = [Color(0x00FFFFFF), Color(0x59FFFFFF), Color(0x00FFFFFF)];
      canvas.drawPath(path, Paint()..shader = ui.Gradient.linear(Offset(left, 0), Offset(left + band, 0), glow, const [0, 0.5, 1]));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PillarPainter old) => old.place != place || old.phone != phone || old.seconds != seconds;
}

/// A dashed rounded border around [child] (the empty boards).
class _Dashed extends StatelessWidget {
  const _Dashed({required this.color, required this.radius, required this.child});

  final Color color;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(foregroundPainter: _DashPainter(color, radius), child: child);
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), Radius.circular(radius)));
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 5, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color || old.radius != radius;
}

/// Runs [builder] from 0 to 1 once, after [delay]; at 1 from the start when the system asks for
/// less motion.
class _Play extends StatefulWidget {
  const _Play({required this.delay, required this.duration, required this.builder, this.curve = Curves.easeOutCubic, this.child});

  final Duration delay;
  final Duration duration;
  final Curve curve;
  final Widget Function(BuildContext context, double t, Widget? child) builder;
  final Widget? child;

  @override
  State<_Play> createState() => _PlayState();
}

class _PlayState extends State<_Play> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.delay + widget.duration);
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Interval(widget.delay.inMicroseconds / (widget.delay + widget.duration).inMicroseconds, 1, curve: widget.curve),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedBuilder(animation: _t, child: widget.child, builder: (context, child) => widget.builder(context, _t.value, child));
}
