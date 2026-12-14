import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../models/models.dart';
import '../../widgets/hive_look.dart';

/// The parts of Profile (the Profile design, phone and desktop): the dark card with your photo,
/// your level on a honey bar, the places Profile leads to, and your referral code as a ticket.

/// "Forager Bee" (tutors) or "Apprentice Bee".
String beeName(Person person) => person.beeType == 'forager' ? 'Forager Bee' : 'Apprentice Bee';

/// The design's pastel tiles and their icons' colours; in the dark theme the tile is the deep
/// colour over the card and the icon the pastel.
enum PlaceTint {
  honey(Color(0xFFFFE3A8), Color(0xFF8A5A10)),
  lavender(Color(0xFFE7E2FB), Color(0xFF5B4BD6)),
  rose(Color(0xFFF9DCE7), Color(0xFFB52D60)),
  mint(Color(0xFFD7F0E3), Color(0xFF1E8A5C)),
  sky(Color(0xFFDAEAFB), Color(0xFF2F70C0));

  const PlaceTint(this.pale, this.deep);

  final Color pale;
  final Color deep;

  Color bg(HiveLook look) => look.dark ? Color.alphaBlend(deep.withValues(alpha: 0.45), look.card) : pale;
  Color fg(HiveLook look) => look.dark ? pale : deep;
}

/// Figures that line up: the XP and the referral code.
const _tabular = [FontFeature.tabularFigures()];

// ---------------------------------------------------------------------------------------------
// The dark card

/// The dark card on top: your photo in a honey hexagon (the camera changes it), your name and
/// school, and chips for your bee, Tutor and your badge. Wide windows keep Settings on it.
class ProfileHero extends StatelessWidget {
  const ProfileHero({super.key, required this.me, required this.wide, required this.onPhoto, this.onSettings});

  final Me me;
  final bool wide;
  final VoidCallback onPhoto;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final person = me.person;
    final align = wide ? TextAlign.start : TextAlign.center;
    final name = Text(person.fullName, textAlign: align, style: hiveTitle(wide ? 30 : 24, color: Colors.white, height: 1.15));
    final line = Text(
      ['@${person.username}', if (person.schoolLine.isNotEmpty) person.schoolLine].join(' · '),
      textAlign: align,
      style: TextStyle(fontSize: wide ? 14 : 13, color: HiveLook.sand, height: 1.35),
    );
    final chips = Wrap(
      spacing: wide ? 8 : 6,
      runSpacing: 6,
      alignment: wide ? WrapAlignment.start : WrapAlignment.center,
      children: [
        Entrance(
          pop: true,
          delay: const Duration(milliseconds: 450),
          child: _HeroChip(beeName(person), icon: const Icon(Icons.emoji_nature_rounded), kind: _ChipKind.honey, wide: wide),
        ),
        if (me.isTutor)
          Entrance(
            pop: true,
            delay: const Duration(milliseconds: 520),
            child: _HeroChip('Tutor', icon: const Icon(Icons.co_present_outlined), kind: _ChipKind.glass, wide: wide),
          ),
        if (person.badge != null)
          Entrance(
            pop: true,
            delay: const Duration(milliseconds: 590),
            child: _HeroChip(
              person.badge!.name,
              icon: CrownIcon(size: wide ? 15 : 14, color: HiveLook.honeyBright),
              kind: _ChipKind.outline,
              wide: wide,
            ),
          ),
      ],
    );
    final avatar = Entrance(
      pop: true,
      delay: const Duration(milliseconds: 200),
      child: _HeroAvatar(me: me, width: wide ? 112 : 96, onPhoto: onPhoto),
    );

    final content = wide
        ? Row(
            children: [
              avatar,
              const SizedBox(width: 22),
              Expanded(
                child: Padding(
                  // Clear of Settings in the corner.
                  padding: EdgeInsets.only(right: onSettings == null ? 0 : 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, const SizedBox(height: 8), line, const SizedBox(height: 12), chips],
                  ),
                ),
              ),
            ],
          )
        : Column(children: [avatar, const SizedBox(height: 14), name, const SizedBox(height: 6), line, const SizedBox(height: 12), chips]);

    return Container(
      decoration: darkCardDecoration(look, wide: wide),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: DarkCardBackdrop(
              glows: wide ? _wideGlows : _phoneGlows,
              drifts: wide ? _wideDrifts : _phoneDrifts,
              sparks: wide ? _wideSparks : _phoneSparks,
            ),
          ),
          Padding(padding: wide ? const EdgeInsets.all(28) : const EdgeInsets.fromLTRB(18, 24, 18, 20), child: content),
          if (onSettings != null) Positioned(top: 18, right: 18, child: _HeroSettings(onPressed: onSettings!)),
        ],
      ),
    );
  }
}

enum _ChipKind { honey, glass, outline }

class _HeroChip extends StatelessWidget {
  const _HeroChip(this.label, {required this.icon, required this.kind, required this.wide});

  final String label;
  final Widget icon;
  final _ChipKind kind;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, Color? edge) = switch (kind) {
      _ChipKind.honey => (HiveLook.honey, HiveLook.propolis, null),
      _ChipKind.glass => (Colors.white.withValues(alpha: 0.1), Colors.white, null),
      _ChipKind.outline => (HiveLook.honeyBright.withValues(alpha: 0.15), HiveLook.honeyBright, HiveLook.honeyBright.withValues(alpha: 0.35)),
    };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(wide ? 9 : 8),
        border: edge == null ? null : Border.all(color: edge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTheme.merge(data: IconThemeData(size: wide ? 15 : 14, color: fg), child: icon),
          SizedBox(width: wide ? 5 : 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w700, color: fg, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroSettings extends StatelessWidget {
  const _HeroSettings({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Settings',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.04),
        foregroundColor: HiveLook.honeyBright,
        fixedSize: const Size(42, 42),
        minimumSize: const Size(42, 42),
        padding: EdgeInsets.zero,
        side: BorderSide(color: HiveLook.honeyBright.withValues(alpha: 0.3)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      icon: const Icon(Icons.settings_outlined, size: 22),
    );
  }
}

/// Your photo (or initials) in a honey hexagon, a dashed ring turning slowly around it, and the
/// camera that changes it.
class _HeroAvatar extends StatelessWidget {
  const _HeroAvatar({required this.me, required this.width, required this.onPhoto});

  final Me me;
  final double width;
  final VoidCallback onPhoto;

  @override
  Widget build(BuildContext context) {
    final person = me.person;
    final height = width * 1.15;
    final ring = width + 28;
    final big = width > 100;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: (width - ring) / 2, top: (height - ring) / 2, width: ring, height: ring, child: const _TurningRing()),
          Hex(
            width: width,
            height: height,
            color: HiveLook.honey,
            child: HexFace(
              id: person.id,
              initials: person.initials,
              name: person.fullName,
              avatarUrl: person.avatarUrl,
              width: width - (big ? 10 : 8),
            ),
          ),
          Positioned(right: big ? -4 : -6, bottom: big ? 10 : 6, child: _CameraButton(size: big ? 36 : 34, onTap: onPhoto)),
        ],
      ),
    );
  }
}

class _CameraButton extends StatelessWidget {
  const _CameraButton({required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Change photo',
      child: Semantics(
        button: true,
        label: 'Change photo',
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: HiveLook.honeyBright,
          shape: const CircleBorder(side: BorderSide(color: HiveLook.propolis, width: 3)),
          child: InkWell(
            key: const ValueKey('profile-photo'),
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(dimension: size, child: Icon(Icons.photo_camera_rounded, size: size / 2, color: HiveLook.propolis)),
          ),
        ),
      ),
    );
  }
}

class _TurningRing extends StatelessWidget {
  const _TurningRing();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(child: Ticking(builder: (context, seconds) => CustomPaint(painter: _RingPainter(seconds)))),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.seconds) : super(repaint: seconds);

  final ValueListenable<double>? seconds;

  @override
  void paint(Canvas canvas, Size size) {
    // The design's ring: r 66 in a 140 box, 3 on and 9 off, once around every 24 s.
    final unit = size.width / 140;
    final r = 66 * unit;
    final paint = Paint()
      ..color = HiveLook.honey.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * unit
      ..strokeCap = StrokeCap.round;
    final turn = 2 * math.pi * (((seconds?.value ?? 0) % 24) / 24);
    final count = (2 * math.pi * r / (12 * unit)).round();
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, turn + i * 2 * math.pi / count, 3 * unit / r, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.seconds != seconds;
}

/// Honey light pooling on the card, hexagons drifting and sparks twinkling.
/// The dark cards (Profile's and the wallet's): propolis, a shade lighter at the top.
BoxDecoration darkCardDecoration(HiveLook look, {required bool wide}) => BoxDecoration(
  borderRadius: BorderRadius.circular(26),
  gradient: LinearGradient(
    begin: wide ? const Alignment(-0.35, -1) : const Alignment(-0.18, -1),
    end: wide ? const Alignment(0.35, 1) : const Alignment(0.18, 1),
    colors: const [Color(0xFF33251A), Color(0xFF231910)],
  ),
  border: look.dark ? Border.all(color: look.line) : null,
);

/// A glow: its centre and radii (shares of the card), its colour, and how far out it fades.
typedef CardGlow = (double x, double y, double rx, double ry, Color color, double end);

/// A drifting hexagon: where (shares of the card), its size, colour, period and delay.
typedef CardDrift = (double x, double y, double w, double h, Color color, double period, double delay);

/// A spark: where (shares of the card), its size, colour, period and delay.
typedef CardSpark = (double x, double y, double size, Color color, double period, double delay);

/// Behind a dark card's content: honey glows, hexagons drifting up and turning, sparks
/// twinkling. Still when the system asks for less motion.
class DarkCardBackdrop extends StatelessWidget {
  const DarkCardBackdrop({super.key, required this.glows, this.drifts = const [], this.sparks = const []});

  final List<CardGlow> glows;
  final List<CardDrift> drifts;
  final List<CardSpark> sparks;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: Ticking(
          builder: (context, seconds) => CustomPaint(
            painter: _BackdropPainter(seconds: seconds, glows: glows, drifts: drifts, sparks: sparks),
          ),
        ),
      ),
    ),
  );
}

const List<CardGlow> _phoneGlows = [(0.5, 0, 0.7, 0.6, Color(0x5CFFC24A), 0.72), (1, 1, 0.5, 0.5, Color(0x33E8890C), 0.7)];

const List<CardGlow> _wideGlows = [(0.14, 0, 0.5, 0.9, Color(0x57FFC24A), 0.7), (1, 1, 0.4, 0.6, Color(0x33E8890C), 0.7)];

const List<CardDrift> _phoneDrifts = [
  (0.08, 0.14, 30, 35, Color(0x1FF5A524), 9, 0),
  (0.84, 0.22, 16, 18, Color(0x38FFC24A), 7, 1),
  (0.78, 0.62, 44, 51, Color(0x12F5A524), 11, 2),
];

const List<CardDrift> _wideDrifts = [
  (0.62, 0.14, 40, 46, Color(0x1FF5A524), 9, 0),
  (0.78, 0.52, 18, 21, Color(0x38FFC24A), 7, 1),
  (0.90, 0.08, 64, 74, Color(0x12F5A524), 11, 2),
];

const List<CardSpark> _phoneSparks = [(0.18, 0.70, 4, Color(0xFFFFD27A), 2.6, 0), (0.70, 0.10, 3, Color(0xFFFFE7B0), 3.2, 0.6)];

const List<CardSpark> _wideSparks = [
  (0.52, 0.70, 4, Color(0xFFFFD27A), 2.6, 0),
  (0.70, 0.24, 3, Color(0xFFFFE7B0), 3.2, 0.6),
  (0.84, 0.80, 4, Color(0xFFFFE7B0), 2.2, 1.2),
];

/// 0 → 1 → 0 over [period] seconds once [delay] has passed, easing in and out.
double _swell(double s, double period, double delay) {
  if (s < delay) return 0;
  return (1 - math.cos(2 * math.pi * (((s - delay) % period) / period))) / 2;
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({required this.seconds, required this.glows, required this.drifts, required this.sparks}) : super(repaint: seconds);

  final ValueListenable<double>? seconds;
  final List<CardGlow> glows;
  final List<CardDrift> drifts;
  final List<CardSpark> sparks;

  /// An elliptical glow centred at ([fx], [fy]) of the card, [rx] and [ry] of its size across,
  /// fading out by [end] of the way.
  void _glow(Canvas canvas, Size size, double fx, double fy, double rx, double ry, Color color, double end) {
    final cx = size.width * fx;
    final cy = size.height * fy;
    final sx = size.width * rx;
    final sy = size.height * ry;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(sx, sy);
    final paint = Paint()
      ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)], stops: [0, end]).createShader(Rect.fromCircle(center: Offset.zero, radius: 1));
    canvas.drawRect(Rect.fromLTRB(-cx / sx, -cy / sy, (size.width - cx) / sx, (size.height - cy) / sy), paint);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final (x, y, rx, ry, color, end) in glows) {
      _glow(canvas, size, x, y, rx, ry, color, end);
    }

    final s = seconds?.value;
    for (final (x, y, w, h, color, period, delay) in drifts) {
      final v = s == null ? 0.0 : _swell(s, period, delay);
      canvas.save();
      canvas.translate(size.width * x + w / 2, size.height * y + h / 2 - 12 * v);
      canvas.rotate(12 * math.pi / 180 * v);
      canvas.drawPath(hexagonPath(Size(w, h)).shift(Offset(-w / 2, -h / 2)), Paint()..color = color);
      canvas.restore();
    }
    for (final (x, y, d, color, period, delay) in sparks) {
      final v = s == null ? 1.0 : _swell(s, period, delay);
      final opacity = 0.15 + 0.85 * v;
      final r = d / 2 * (0.6 + 0.4 * v);
      final c = Offset(size.width * x + d / 2, size.height * y + d / 2);
      canvas.drawCircle(
        c,
        r + 2,
        Paint()
          ..color = HiveLook.honeyBright.withValues(alpha: 0.8 * opacity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: opacity));
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.seconds != seconds || old.glows != glows || old.drifts != drifts || old.sparks != sparks;
}

// ---------------------------------------------------------------------------------------------
// Level

/// Your level and the honey bar to the next, with a bee riding its edge, then your points and
/// sessions. XP from a claimed mission flies up from the figures.
class ProfileLevelCard extends StatefulWidget {
  const ProfileLevelCard({super.key, required this.me, required this.progress, required this.wide});

  final Me me;

  /// From the missions; null until they have loaded.
  final LevelProgress? progress;
  final bool wide;

  @override
  State<ProfileLevelCard> createState() => _ProfileLevelCardState();
}

class _ProfileLevelCardState extends State<ProfileLevelCard> with SingleTickerProviderStateMixin {
  late final AnimationController _gain = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  int _gained = 0;

  @override
  void didUpdateWidget(ProfileLevelCard old) {
    super.didUpdateWidget(old);
    final before = old.progress?.xp;
    final now = widget.progress?.xp;
    if (before != null && now != null && now > before) {
      _gained = now - before;
      _gain.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _gain.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final me = widget.me;
    final p = widget.progress;
    final wide = widget.wide;
    final level = p?.level ?? me.person.level;
    final next = p?.nextLevelXp;
    final xp = p?.xp ?? me.xp;
    final title = 'Level $level · ${beeName(me.person)}';
    final figures = next == null ? '${HiveFormat.count(xp)} XP' : '${HiveFormat.count(xp)} / ${HiveFormat.count(next)}${wide ? ' XP' : ''}';
    final toGo = next != null
        ? '${HiveFormat.count(math.max(0, next - xp))} XP until Level ${level + 1}'
        : p != null
        ? 'You’re at the top level'
        : null;
    final marks = p == null
        ? const <String>[]
        : next == null
        ? ['Lv $level', 'Top level']
        : [
            'Lv $level',
            for (final q in const [0.25, 0.5, 0.75]) HiveFormat.count((p.levelXp + (next - p.levelXp) * q).round()),
            'Lv ${level + 1}',
          ];

    final badge = ExcludeSemantics(
      child: Hex(
        width: wide ? 52 : 44,
        height: wide ? 60 : 50,
        color: look.selectedFill,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$level', style: hiveTitle(wide ? 20 : 17, color: look.selectedText, height: 1)),
            Text(
              'LEVEL',
              style: TextStyle(fontSize: wide ? 8 : 7, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: look.selectedText, height: 1.3),
            ),
          ],
        ),
      ),
    );
    final figuresText = Stack(
      clipBehavior: Clip.none,
      children: [
        Text(
          figures,
          style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w600, color: look.inkSoft, fontFeatures: _tabular),
        ),
        Positioned(right: 0, top: -4, child: _FlyUp(animation: _gain, label: '+${HiveFormat.count(_gained)} XP')),
      ],
    );
    final titleText = Text(title, style: TextStyle(fontSize: wide ? 16 : 15, fontWeight: FontWeight.w700, color: look.ink));
    final toGoText = toGo == null ? null : Text(toGo, style: TextStyle(fontSize: 12, color: look.muted));
    final bar = _XpBar(fraction: p?.fraction ?? 0, height: wide ? 18 : 16, marks: marks, wide: wide);

    final stats = <Widget>[
      _Stat(
        value: HiveFormat.count(me.points),
        label: 'Points',
        icon: Icons.hexagon_rounded,
        bg: HiveLook.honey,
        fg: HiveLook.propolis,
        wide: wide,
      ),
      _Stat(
        value: HiveFormat.count(me.sessionsAttended),
        label: wide ? 'Sessions attended' : 'Attended',
        icon: Icons.school_outlined,
        bg: PlaceTint.sky.bg(look),
        fg: PlaceTint.sky.fg(look),
        wide: wide,
      ),
      if (me.isTutor)
        _Stat(
          value: HiveFormat.count(me.person.tutor?.sessionsDone ?? 0),
          label: wide ? 'Sessions taught' : 'Taught',
          icon: Icons.co_present_outlined,
          bg: PlaceTint.mint.bg(look),
          fg: PlaceTint.mint.fg(look),
          wide: wide,
        ),
    ];
    final statsRow = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < stats.length; i++) ...[
            if (i > 0) SizedBox(width: wide ? 10 : 8),
            Expanded(child: stats[i]),
          ],
        ],
      ),
    );

    final List<Widget> children;
    if (wide) {
      children = [
        Row(
          children: [
            badge,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: titleText),
                      const SizedBox(width: 10),
                      figuresText,
                    ],
                  ),
                  // Room for the bee.
                  const SizedBox(height: 32),
                  bar,
                  if (toGoText != null) ...[const SizedBox(height: 8), toGoText],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        statsRow,
      ];
    } else {
      children = [
        Row(
          children: [
            badge,
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [titleText, ?toGoText]),
            ),
            const SizedBox(width: 8),
            figuresText,
          ],
        ),
        const SizedBox(height: 30),
        bar,
        const SizedBox(height: 14),
        statsRow,
      ];
    }

    return Container(
      padding: EdgeInsets.all(wide ? 20 : 16),
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// "+15 XP", rising and fading over the figures.
class _FlyUp extends StatelessWidget {
  const _FlyUp({required this.animation, required this.label});

  final AnimationController animation;
  final String label;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: animation,
          child: Text(label, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: look.green)),
          builder: (context, child) {
            if (still || !animation.isAnimating) return const SizedBox.shrink();
            final t = animation.value;
            return Opacity(
              opacity: keyframes(t, const [0, 0.2, 1], const [0, 1, 0]),
              child: Transform.translate(offset: Offset(0, keyframes(t, const [0, 1], const [6, -26], Curves.ease)), child: child),
            );
          },
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.icon, required this.bg, required this.fg, required this.wide});

  final String value;
  final String label;
  final IconData icon;
  final Color bg;
  final Color fg;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final hex = Hex(width: wide ? 38 : 30, height: wide ? 44 : 34, color: bg, child: Icon(icon, size: wide ? 20 : 16, color: fg));
    final number = Text(value, maxLines: 1, style: hiveTitle(wide ? 22 : 19, color: look.ink, height: 1.1));
    final caption = Text(
      label,
      textAlign: wide ? TextAlign.start : TextAlign.center,
      style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted, height: 1.25),
    );
    return MergeSemantics(
      child: Container(
        padding: wide ? const EdgeInsets.all(14) : const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        decoration: BoxDecoration(color: look.softer, borderRadius: BorderRadius.circular(wide ? 16 : 14)),
        child: wide
            ? Row(
                children: [
                  hex,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [number, caption]),
                  ),
                ],
              )
            : Column(children: [hex, const SizedBox(height: 4), number, const SizedBox(height: 4), caption]),
      ),
    );
  }
}

/// The honey bar: comb-patterned honey filling to your XP, a shine sweeping over it, bubbles
/// rising in it and a bee riding its edge; the quarter marks under it.
class _XpBar extends StatelessWidget {
  const _XpBar({required this.fraction, required this.height, required this.marks, required this.wide});

  final double fraction;
  final double height;
  final List<String> marks;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final value = fraction.clamp(0.0, 1.0);
    final bee = wide ? 24.0 : 22.0;
    final markStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      color: readableOn(const Color(0xFFB9A888), look.card),
      fontFeatures: _tabular,
    );
    final lastStyle = markStyle.copyWith(color: look.dark ? HiveLook.honeyBright : const Color(0xFF8A5A10));
    return Semantics(
      label: 'Level progress',
      value: '${(value * 100).round()}%',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value),
              duration: still ? Duration.zero : const Duration(milliseconds: 1400),
              curve: const Cubic(0.2, 0.8, 0.2, 1),
              builder: (context, f, _) => LayoutBuilder(
                builder: (context, box) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: Ticking(
                          builder: (context, seconds) => CustomPaint(
                            painter: _XpBarPainter(fill: f, seconds: seconds, dark: look.dark, wide: wide),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: box.maxWidth * f - bee / 2,
                      top: -bee - 1,
                      child: ExcludeSemantics(
                        child: Bobbing(
                          period: 1.6,
                          height: 4,
                          child: Icon(Icons.emoji_nature_rounded, size: bee, color: look.dark ? HiveLook.honeyBright : HiveLook.propolis),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (marks.isNotEmpty) ...[
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < marks.length - 1; i++) Text(marks[i], style: markStyle),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(marks.last, style: lastStyle),
                      if (wide) ...[const SizedBox(width: 3), const Hex(width: 9, height: 10, color: HiveLook.honey)],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _XpBarPainter extends CustomPainter {
  _XpBarPainter({required this.fill, required this.seconds, required this.dark, required this.wide}) : super(repaint: seconds);

  final double fill;
  final ValueListenable<double>? seconds;
  final bool dark;
  final bool wide;

  /// One 14 × 24 tile of the comb on the honey.
  static final _comb = Path()
    ..moveTo(7, 16)
    ..lineTo(0, 12)
    ..lineTo(0, 4)
    ..lineTo(7, 0)
    ..lineTo(14, 4)
    ..lineTo(14, 12)
    ..lineTo(7, 16)
    ..lineTo(7, 24)
    ..moveTo(7, 0)
    ..lineTo(7, 8)
    ..lineTo(0, 12)
    ..lineTo(0, 20)
    ..lineTo(7, 24)
    ..lineTo(14, 20)
    ..lineTo(14, 12)
    ..lineTo(7, 8);

  /// Bubbles: where (a share of the honey), px up from the bottom, size, opacity, period, delay.
  static const List<(double, double, double, double, double, double)> _phoneBubbles = [
    (0.22, 3, 4, 0.75, 2.4, 0.9),
    (0.58, 2, 3, 0.7, 2.8, 1.5),
  ];
  static const List<(double, double, double, double, double, double)> _wideBubbles = [
    (0.18, 3, 4, 0.75, 2.4, 0.9),
    (0.46, 2, 3, 0.7, 2.8, 1.5),
    (0.72, 3, 5, 0.6, 3.1, 2.1),
  ];

  /// What's outside [r] after moving it by [by]: the edge an inset shadow paints.
  static Path _rim(RRect r, Offset by) =>
      Path.combine(PathOperation.difference, Path()..addRect(r.outerRect.inflate(12)), Path()..addRRect(r.shift(by)));

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds?.value;
    final h = size.height;
    final radius = Radius.circular(h / 2);
    final track = RRect.fromRectAndRadius(Offset.zero & size, radius);

    // The track, pressed in, with quarter marks.
    canvas.drawRRect(
      track,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark ? const [Color(0xFF221810), Color(0xFF3A2B16)] : const [Color(0xFFF6E6C4), Color(0xFFFFF4DE)],
        ).createShader(Offset.zero & size),
    );
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawPath(
      _rim(track, const Offset(0, 2)),
      Paint()
        ..color = dark ? Colors.black.withValues(alpha: 0.35) : const Color(0xFF8A5A10).withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    if (!dark) canvas.drawPath(_rim(track, const Offset(0, -1)), Paint()..color = Colors.white.withValues(alpha: 0.8));
    final tick = Paint()..color = dark ? HiveLook.honey.withValues(alpha: 0.18) : const Color(0xFF8A5A10).withValues(alpha: 0.15);
    for (final q in const [0.25, 0.5, 0.75]) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(size.width * q - 1, 4, 2, h - 8), const Radius.circular(1)), tick);
    }
    canvas.restore();

    // The honey: never thinner than it is tall.
    final x = size.width * fill;
    final w = math.max(h, x);
    final honey = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), radius);
    canvas.drawRRect(
      honey.shift(const Offset(0, 2)),
      Paint()
        ..color = HiveLook.honeyDeep.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(
      honey,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFD885), Color(0xFFF7AE2E), Color(0xFFE8890C)],
          stops: [0, 0.45, 1],
        ).createShader(honey.outerRect),
    );
    canvas.save();
    canvas.clipRRect(honey);
    final comb = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var cx = 0.0; cx < w; cx += 14) {
      for (var cy = 0.0; cy < h; cy += 24) {
        canvas.drawPath(_comb.shift(Offset(cx, cy)), comb);
      }
    }
    final gloss = Rect.fromLTWH(8, 3, w - 16, wide ? 4 : 3);
    if (gloss.width > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(gloss, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            colors: [Colors.white.withValues(alpha: 0.15), Colors.white.withValues(alpha: 0.65), Colors.white.withValues(alpha: 0.15)],
          ).createShader(gloss),
      );
    }
    if (s != null) {
      // A shine crossing every 3.2 s.
      if (s >= 1.6) {
        final t = ((s - 1.6) % 3.2) / 3.2;
        if (t < 0.6) {
          final k = Curves.easeInOut.transform(t / 0.6);
          final band = Rect.fromLTWH(w * (-0.3 + 1.4 * k), 0, w * 0.22, h);
          canvas.drawRect(
            band,
            Paint()
              ..shader = LinearGradient(
                begin: const Alignment(-1, -0.2),
                end: const Alignment(1, 0.2),
                colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.55), Colors.white.withValues(alpha: 0)],
              ).createShader(band),
          );
        }
      }
      for (final (at, up, d, alpha, period, delay) in wide ? _wideBubbles : _phoneBubbles) {
        if (s < delay) continue;
        final t = ((s - delay) % period) / period;
        final e = Curves.easeOut.transform(t);
        final opacity = keyframes(t, const [0, 0.3, 1], const [0, 0.9, 0], Curves.easeOut);
        canvas.drawCircle(
          Offset(w * at + d / 2, h - up - d / 2 + 6 - 16 * e),
          d / 2 * (0.4 + 0.6 * e),
          Paint()..color = Colors.white.withValues(alpha: alpha * opacity),
        );
      }
    }
    canvas.restore();

    // The glowing drop where the honey ends, under the bee.
    final dot = wide ? 6.0 : 5.0;
    final c = Offset(x, h / 2);
    final u = s == null ? 0.0 : _swell(s, 1.8, 1.8);
    canvas.drawCircle(c, dot + 6 * u, Paint()..color = HiveLook.honey.withValues(alpha: 0.55 * (1 - u)));
    canvas.drawCircle(
      c,
      dot + 2 + 2 * u,
      Paint()
        ..color = HiveLook.honeyBright.withValues(alpha: 0.7 + 0.2 * u)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, (10 + 6 * u) / 2),
    );
    canvas.drawCircle(c, dot, Paint()..color = const Color(0xFFFFE7B0));
  }

  @override
  bool shouldRepaint(_XpBarPainter old) => old.fill != fill || old.seconds != seconds || old.dark != dark || old.wide != wide;
}

// ---------------------------------------------------------------------------------------------
// Places

enum PlaceTone { honey, dark, plain }

/// A big tile that opens a place: the wallet in honey, Your hive in propolis, the rest white.
/// It lifts under the mouse.
class ProfilePlaceTile extends StatefulWidget {
  const ProfilePlaceTile({
    super.key,
    required this.title,
    required this.icon,
    required this.tone,
    required this.onTap,
    required this.wide,
    this.tint = PlaceTint.honey,
    this.subtitle,
    this.honey,
  });

  final String title;
  final IconData icon;
  final PlaceTone tone;

  /// Null while it can't be opened (a tutor application waiting for review).
  final VoidCallback? onTap;
  final bool wide;

  /// A white tile's icon colours.
  final PlaceTint tint;
  final String? subtitle;

  /// The wallet's balance, shown big.
  final int? honey;

  @override
  State<ProfilePlaceTile> createState() => _ProfilePlaceTileState();
}

class _ProfilePlaceTileState extends State<ProfilePlaceTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final w = widget;
    final wide = w.wide;
    final enabled = w.onTap != null;
    final (Color bg, Color fg, Color sub, Color hexBg, Color hexFg, Color arrow, Color shadow) = switch (w.tone) {
      PlaceTone.honey => (
        HiveLook.honey,
        HiveLook.propolis,
        HiveLook.propolis,
        HiveLook.propolis,
        HiveLook.honey,
        HiveLook.propolis,
        HiveLook.honeyDeep.withValues(alpha: 0.3),
      ),
      PlaceTone.dark => (
        HiveLook.propolis,
        Colors.white,
        const Color(0xFFC9BBA0),
        HiveLook.honey,
        HiveLook.propolis,
        HiveLook.honeyBright,
        HiveLook.propolis.withValues(alpha: 0.25),
      ),
      PlaceTone.plain => (
        look.card,
        look.ink,
        look.muted,
        w.tint.bg(look),
        w.tint.fg(look),
        look.muted,
        const Color(0xFF8A5A10).withValues(alpha: 0.1),
      ),
    };
    final edge = w.tone == PlaceTone.plain || (look.dark && w.tone == PlaceTone.dark) ? BorderSide(color: look.line) : BorderSide.none;
    final radius = BorderRadius.circular(wide ? 20 : 18);
    final lift = _hover && enabled && !MediaQuery.disableAnimationsOf(context);
    final honey = w.honey;

    final content = Padding(
      padding: EdgeInsets.all(wide ? 18 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Hex(width: wide ? 40 : 34, height: wide ? 46 : 39, color: hexBg, child: Icon(w.icon, size: wide ? 21 : 18, color: hexFg)),
              const Spacer(),
              if (enabled) Icon(Icons.arrow_outward_rounded, size: wide ? 22 : 20, color: arrow),
            ],
          ),
          SizedBox(height: wide ? 10 : 8),
          Text(w.title, style: TextStyle(fontSize: wide ? 15 : 14, fontWeight: FontWeight.w700, color: fg, height: 1.25)),
          if (honey != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Hex(width: wide ? 14 : 12, height: wide ? 16 : 14, color: HiveLook.propolis),
                  SizedBox(width: wide ? 6 : 5),
                  Text(
                    HiveFormat.count(honey),
                    semanticsLabel: '${HiveFormat.count(honey)} Honey',
                    style: hiveTitle(wide ? 24 : 20, color: fg, height: 1.15),
                  ),
                ],
              ),
            )
          else if (w.subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(w.subtitle!, style: TextStyle(fontSize: wide ? 12 : 11, color: sub, height: 1.35)),
            ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, lift ? -3 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [BoxShadow(color: lift ? shadow : shadow.withValues(alpha: 0), blurRadius: 24, offset: const Offset(0, 12))],
        ),
        child: MergeSemantics(
          child: Semantics(
            button: true,
            enabled: enabled,
            child: Material(
              color: bg,
              shape: RoundedRectangleBorder(borderRadius: radius, side: edge),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: w.onTap, child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiles in rows of [columns], each row as tall as its tallest tile.
class ProfilePlaceGrid extends StatelessWidget {
  const ProfilePlaceGrid({super.key, required this.columns, required this.children, this.gap = 12});

  final int columns;
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final rows = [for (var i = 0; i < children.length; i += columns) children.sublist(i, math.min(i + columns, children.length))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < columns; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  Expanded(child: i < rows[r].length ? rows[r][i] : const SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class ProfileMenuItem {
  const ProfileMenuItem({required this.title, required this.icon, required this.tint, required this.onTap, this.subtitle, this.key});

  final String title;
  final IconData icon;
  final PlaceTint tint;
  final VoidCallback onTap;
  final String? subtitle;
  final Key? key;
}

/// Phones: the other places in one white card, a row each.
class ProfileMenu extends StatelessWidget {
  const ProfileMenu({super.key, required this.items});

  final List<ProfileMenuItem> items;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final chevron = readableOn(const Color(0xFFB9A888), look.card, 3);
    return Material(
      color: look.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: look.line)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: look.lineSoft),
            MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(
                  key: items[i].key,
                  onTap: items[i].onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          Hex(width: 32, height: 37, color: items[i].tint.bg(look), child: Icon(items[i].icon, size: 18, color: items[i].tint.fg(look))),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(items[i].title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.ink)),
                                if (items[i].subtitle != null)
                                  Text(items[i].subtitle!, style: TextStyle(fontSize: 11, color: look.muted, height: 1.3)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.chevron_right_rounded, size: 20, color: chevron),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Referral

/// Your referral code as a ticket: a gift on the stub, then the code and Copy.
class ProfileReferral extends StatefulWidget {
  const ProfileReferral({super.key, required this.code, required this.wide, this.rewardPoints});

  final String code;
  final bool wide;

  /// What this week's Refer a friend mission pays, while it is still to do.
  final int? rewardPoints;

  @override
  State<ProfileReferral> createState() => _ProfileReferralState();
}

class _ProfileReferralState extends State<ProfileReferral> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.code));
    _timer?.cancel();
    setState(() => _copied = true);
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final wide = widget.wide;
    final stub = wide ? 96.0 : 62.0;
    final notch = wide ? 24.0 : 22.0;
    final reward = widget.rewardPoints;
    final note = reward == null
        ? 'Friends who sign up with it bring you points'
        : wide
        ? 'A friend who signs up with it this week brings you +$reward points'
        : 'Refer a friend this week: +$reward pts';

    final Widget action;
    if (_copied) {
      action = Entrance(
        key: const ValueKey('profile-code-copied'),
        pop: true,
        child: Semantics(
          liveRegion: true,
          label: 'Code copied',
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: BoxDecoration(color: look.greenSoft, borderRadius: BorderRadius.circular(12)),
            child: SizedBox(
              height: 44,
              width: wide ? null : 44,
              child: wide
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle_rounded, size: 18, color: look.green),
                          const SizedBox(width: 6),
                          Text('Copied', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: look.green)),
                        ],
                      ),
                    )
                  : Icon(Icons.check_circle_rounded, size: 22, color: look.green),
            ),
          ),
        ),
      );
    } else if (wide) {
      action = FilledButton.icon(
        key: const ValueKey('profile-copy-code'),
        style: FilledButton.styleFrom(
          backgroundColor: look.selectedFill,
          foregroundColor: look.selectedText,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: hiveText(13, weight: FontWeight.w600),
        ),
        onPressed: _copy,
        icon: const Icon(Icons.content_copy_rounded, size: 18),
        label: const Text('Copy code'),
      );
    } else {
      action = IconButton(
        key: const ValueKey('profile-copy-code'),
        tooltip: 'Copy code',
        onPressed: _copy,
        style: IconButton.styleFrom(
          backgroundColor: look.selectedFill,
          foregroundColor: look.selectedText,
          fixedSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: const Icon(Icons.content_copy_rounded, size: 20),
      );
    }

    final notchDot = Container(
      width: notch,
      height: notch,
      decoration: BoxDecoration(color: look.page, shape: BoxShape.circle, border: Border.all(color: look.line)),
    );
    return Container(
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(wide ? 20 : 18)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: stub,
                  color: look.soft,
                  alignment: Alignment.center,
                  child: Bobbing(
                    period: 2.6,
                    height: 4,
                    child: Icon(Icons.redeem_rounded, size: wide ? 34 : 26, color: HiveLook.honeyDeep),
                  ),
                ),
                SizedBox(width: 2, child: CustomPaint(painter: _DashesPainter(look.dark ? look.softBorder : const Color(0xFFEADBBE)))),
                Expanded(
                  child: Padding(
                    padding: wide ? const EdgeInsets.symmetric(horizontal: 18, vertical: 16) : const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('Your referral code', style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted)),
                              SizedBox(height: wide ? 2 : 0),
                              Text(
                                widget.code,
                                style: TextStyle(
                                  fontSize: wide ? 22 : 18,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: wide ? 2.6 : 1.8,
                                  color: look.ink,
                                  fontFeatures: _tabular,
                                ),
                              ),
                              SizedBox(height: wide ? 2 : 0),
                              Text(note, style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted, height: 1.3)),
                            ],
                          ),
                        ),
                        SizedBox(width: wide ? 16 : 10),
                        action,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // The ticket's punched edge.
          Positioned(left: stub + 1 - notch / 2, top: -notch / 2, child: notchDot),
          Positioned(left: stub + 1 - notch / 2, bottom: -notch / 2, child: notchDot),
        ],
      ),
    );
  }
}

class _DashesPainter extends CustomPainter {
  const _DashesPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = 0.0; y < size.height; y += 10) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, math.min(6, size.height - y)), paint);
    }
  }

  @override
  bool shouldRepaint(_DashesPainter old) => old.color != color;
}
