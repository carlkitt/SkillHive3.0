import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/providers.dart';

/// The look of the Home design ("SkillHive — Home", desktop and phone): warm cream pages, honey
/// and propolis, hexagons everywhere and honey dripping from the top bar. The colours are the
/// design's; small text is a shade darker where the design's colour reads under 4.5:1.

// ---------------------------------------------------------------------------------------------
// Colours

@immutable
class HiveLook {
  const HiveLook._({
    required this.dark,
    required this.page,
    required this.card,
    required this.line,
    required this.lineSoft,
    required this.soft,
    required this.softer,
    required this.softBorder,
    required this.tile,
    required this.ink,
    required this.inkSoft,
    required this.muted,
    required this.link,
    required this.green,
    required this.greenSoft,
    required this.seatOpen,
    required this.dayOff,
    required this.quiet,
  });

  final bool dark;

  /// The page behind everything.
  final Color page;
  final Color card;

  /// Card borders.
  final Color line;

  /// Lines inside cards.
  final Color lineSoft;

  /// Honey-tinted fills: price pills, the streak card, Liked.
  final Color soft;

  /// A lighter honey tint: tags, hovers, the missions panel.
  final Color softer;
  final Color softBorder;

  /// The honey tile behind icons.
  final Color tile;
  final Color ink;

  /// Body text that isn't the main thing.
  final Color inkSoft;

  /// Small secondary text.
  final Color muted;
  final Color link;
  final Color green;
  final Color greenSoft;

  /// A seat nobody has taken yet.
  final Color seatOpen;

  /// A day of this week without a visit.
  final Color dayOff;

  /// The quiet buttons on a post (Like, Reviews).
  final Color quiet;

  static const honey = Color(0xFFF5A524);
  static const honeyBright = Color(0xFFFFC24A);
  static const honeyDeep = Color(0xFFE8890C);

  /// The search field on the honey bar, and its text.
  static const honeyCream = Color(0xFFFFF4DE);
  static const honeyCreamText = Color(0xFF7E5F22);

  /// The dark of the hero card and the sidebar, in both themes.
  static const propolis = Color(0xFF2A1E0E);

  /// Text on propolis.
  static const sand = Color(0xFFD9CCB4);
  static const red = Color(0xFFE5484D);
  static const bellRed = Color(0xFFC42B30);

  static const light = HiveLook._(
    dark: false,
    page: Color(0xFFFFFBF2),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFF1E6CF),
    lineSoft: Color(0xFFF6EEDD),
    soft: Color(0xFFFFF1D2),
    softer: Color(0xFFFFF8EA),
    softBorder: Color(0xFFF3E2BE),
    tile: Color(0xFFFFE3A8),
    ink: Color(0xFF2A1E0E),
    inkSoft: Color(0xFF6E5D44),
    muted: Color(0xFF7A6A50),
    link: Color(0xFFA35D07),
    green: Color(0xFF23774B),
    greenSoft: Color(0xFFE6F5EC),
    seatOpen: Color(0xFFF3E2BE),
    dayOff: Color(0xFFF3DDAE),
    quiet: Color(0xFFFBF6EC),
  );

  static const night = HiveLook._(
    dark: true,
    page: Color(0xFF1C140C),
    card: Color(0xFF2A2017),
    line: Color(0xFF3A2E23),
    lineSoft: Color(0xFF33281D),
    soft: Color(0xFF3D2C12),
    softer: Color(0xFF30251A),
    softBorder: Color(0xFF4A3A26),
    tile: Color(0xFF4A3412),
    ink: Color(0xFFF4EDE2),
    inkSoft: Color(0xFFD9CCB4),
    muted: Color(0xFFB9AA92),
    link: Color(0xFFFFC24A),
    green: Color(0xFF6FD19B),
    greenSoft: Color(0xFF1E3A2A),
    seatOpen: Color(0xFF4A3A26),
    dayOff: Color(0xFF4A3A26),
    quiet: Color(0xFF30251A),
  );

  static HiveLook of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? night : light;

  /// The chosen part of a toggle.
  Color get selectedFill => dark ? honey : propolis;
  Color get selectedText => dark ? propolis : honeyBright;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [base], made darker (or lighter) until it reads at [target]:1 on [on].
Color _readable(Color base, Color on, double target, {required bool darken}) {
  var hsl = HSLColor.fromColor(base);
  for (var i = 0; i < 50 && _contrast(hsl.toColor(), on) < target; i++) {
    hsl = hsl.withLightness((hsl.lightness + (darken ? -0.02 : 0.02)).clamp(0.0, 1.0));
  }
  return hsl.toColor();
}

/// [color], darkened (or lightened, on dark backgrounds) until it reads at [target]:1 on [background].
Color readableOn(Color color, Color background, [double target = 4.5]) =>
    _readable(color, background, target, darken: background.computeLuminance() > 0.4);

/// A category's pastel fill, its text colour and its icon colour (the design's hive tiles).
({Color bg, Color fg, Color icon}) categoryTint(BuildContext context, Color base) {
  final look = HiveLook.of(context);
  final bg = Color.alphaBlend(base.withValues(alpha: look.dark ? 0.24 : 0.3), look.card);
  return (
    bg: bg,
    fg: _readable(base, bg, 4.5, darken: !look.dark),
    icon: _readable(base, bg, 3, darken: !look.dark),
  );
}

// ---------------------------------------------------------------------------------------------
// Hexagons

/// A pointy-top hexagon: the shape of every icon tile, avatar and coin in the design.
class Hex extends StatelessWidget {
  const Hex({super.key, required this.width, this.height, this.color, this.gradient, this.image, this.child});

  final double width;

  /// Defaults to [width] × 1.15.
  final double? height;
  final Color? color;
  final Gradient? gradient;
  final DecorationImage? image;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height ?? width * 1.15,
      child: ClipPath(
        clipper: const HexagonClipper(cornerRadius: 0),
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, gradient: gradient, image: image),
          child: child == null ? null : Center(child: child),
        ),
      ),
    );
  }
}

/// The small honey hexagon beside every Honey amount.
class HoneyCoin extends StatelessWidget {
  const HoneyCoin({super.key, this.size = 11});

  final double size;

  @override
  Widget build(BuildContext context) =>
      Semantics(label: 'Honey', child: Hex(width: size, height: size * 1.18, color: HiveLook.honey));
}

/// "⬡ 40": an amount on a honey-tinted pill (post prices).
class HoneyPill extends StatelessWidget {
  const HoneyPill(this.amount, {super.key, this.big = false});

  final int amount;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      height: big ? 32 : 28,
      padding: EdgeInsets.symmetric(horizontal: big ? 12 : 10),
      decoration: BoxDecoration(color: look.soft, borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HoneyCoin(size: big ? 12 : 11),
          SizedBox(width: big ? 6 : 5),
          Text(HiveFormat.count(amount), style: TextStyle(fontWeight: FontWeight.w800, fontSize: big ? 15 : 14, color: look.ink)),
        ],
      ),
    );
  }
}

/// The honeycomb lines on the dark hero card, the session-request cards and behind HiveChat.
class HexPattern extends StatelessWidget {
  const HexPattern({super.key, this.opacity = 0.12, this.color = HiveLook.honey});

  final double opacity;
  final Color color;

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _HexPatternPainter(opacity, color)));
}

class _HexPatternPainter extends CustomPainter {
  _HexPatternPainter(this.opacity, this.color);

  final double opacity;
  final Color color;

  static final _tile = Path()
    ..moveTo(28, 66)
    ..lineTo(0, 50)
    ..lineTo(0, 16)
    ..lineTo(28, 0)
    ..lineTo(56, 16)
    ..lineTo(56, 50)
    ..lineTo(28, 66)
    ..lineTo(28, 100)
    ..moveTo(28, 0)
    ..lineTo(28, 34)
    ..lineTo(0, 50)
    ..lineTo(0, 84)
    ..lineTo(28, 100)
    ..lineTo(56, 84)
    ..lineTo(56, 50)
    ..lineTo(28, 34);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var y = 0.0; y < size.height; y += 100) {
      for (var x = 0.0; x < size.width; x += 56) {
        canvas.drawPath(_tile.shift(Offset(x, y)), paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HexPatternPainter old) => old.opacity != opacity || old.color != color;
}

/// Titles in the app's display face, as everywhere else in SkillHive.
TextStyle hiveTitle(double size, {Color? color, FontWeight weight = FontWeight.w700, double height = 1.2}) => TextStyle(
  fontFamily: HiveFonts.display,
  package: HiveFonts.package,
  fontSize: size,
  fontWeight: weight,
  height: height,
  letterSpacing: -0.3,
  color: color,
);

/// Text in the app's reading face, for styles that replace the inherited one (buttons).
TextStyle hiveText(double size, {FontWeight weight = FontWeight.w600, Color? color, double? height}) => TextStyle(
  fontFamily: HiveFonts.body,
  package: HiveFonts.package,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
);

/// "SkillHive", with "Hive" in honey on dark backgrounds.
class HiveWordmark extends StatelessWidget {
  const HiveWordmark({super.key, this.size = 21, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: 'Skill',
        children: [TextSpan(text: 'Hive', style: TextStyle(color: onDark ? HiveLook.honey : HiveLook.propolis))],
      ),
      maxLines: 1,
      style: hiveTitle(size, color: onDark ? Colors.white : HiveLook.propolis, weight: FontWeight.w800),
    );
  }
}

/// The logo: a honey hexagon with a bee buzzing in it (the sidebar, the login page).
class LogoHex extends StatelessWidget {
  const LogoHex({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Hex(
        width: width,
        height: width * 44 / 38,
        color: HiveLook.honey,
        child: Buzzing(child: Icon(Icons.emoji_nature_rounded, size: width * 22 / 38, color: HiveLook.propolis)),
      ),
    );
  }
}

/// The queen's crown (Queen bees).
class CrownIcon extends StatelessWidget {
  const CrownIcon({super.key, this.size = 20, this.color = HiveLook.honey});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: SizedBox.square(dimension: size, child: CustomPaint(painter: _CrownPainter(color))));
}

class _CrownPainter extends CustomPainter {
  _CrownPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()..color = color;
    canvas.drawPath(
      Path()
        ..moveTo(5, 17)
        ..lineTo(3.2, 7.4)
        ..lineTo(8, 11)
        ..lineTo(12, 4.6)
        ..lineTo(16, 11)
        ..lineTo(20.8, 7.4)
        ..lineTo(19, 17)
        ..close(),
      paint,
    );
    canvas.drawRRect(RRect.fromLTRBR(5, 18.6, 19, 20.8, const Radius.circular(1)), paint);
  }

  @override
  bool shouldRepaint(_CrownPainter old) => old.color != color;
}

// ---------------------------------------------------------------------------------------------
// Motion

/// Seconds since this widget appeared, ticking every frame; null when the system asks for less
/// motion, so the honey and the bees hold still.
class Ticking extends StatefulWidget {
  const Ticking({super.key, required this.builder});

  final Widget Function(BuildContext context, ValueListenable<double>? seconds) builder;

  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> with SingleTickerProviderStateMixin {
  final _seconds = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((elapsed) => _seconds.value = elapsed.inMicroseconds / 1e6);
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _still ? null : _seconds);
}

/// Linear keyframes: the value at [t] (0–1) between [stops] (sorted, 0 first, 1 last).
double keyframes(double t, List<double> stops, List<double> values, [Curve curve = Curves.linear]) {
  for (var i = 1; i < stops.length; i++) {
    if (t <= stops[i]) {
      final span = stops[i] - stops[i - 1];
      final f = span <= 0 ? 1.0 : curve.transform(((t - stops[i - 1]) / span).clamp(0.0, 1.0));
      return values[i - 1] + (values[i] - values[i - 1]) * f;
    }
  }
  return values.last;
}

/// Fades and rises into place once after [delay]; or pops (chips and tiles), or slides in from
/// the left (the sidebar).
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.child, this.delay = Duration.zero, this.pop = false, this.slide = false});

  final Widget child;
  final Duration delay;
  final bool pop;
  final bool slide;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  static const _length = Duration(milliseconds: 450);
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.delay + _length);
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Interval(widget.delay.inMicroseconds / (widget.delay + _length).inMicroseconds, 1, curve: Curves.easeOut),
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

  // The tree keeps one shape from the first frame to the last, so nothing inside loses its state
  // when the animation ends.
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) {
        final t = _t.value;
        if (widget.pop) {
          final scale = t < 0.7 ? 0.3 + (1.08 - 0.3) * (t / 0.7) : 1.08 - 0.08 * ((t - 0.7) / 0.3);
          return Opacity(opacity: (t / 0.7).clamp(0.0, 1.0), child: Transform.scale(scale: scale, child: child));
        }
        final away = 14 * (1 - t);
        return Opacity(opacity: t, child: Transform.translate(offset: widget.slide ? Offset(-away, 0) : Offset(0, away), child: child));
      },
    );
  }
}

/// Bobs up and down (the bee at the end of the feed, the Home hexagon).
class Bobbing extends StatelessWidget {
  const Bobbing({super.key, required this.child, this.period = 2.4, this.height = 5, this.delay = 0});

  final Widget child;
  final double period;
  final double height;

  /// Seconds before it starts, so a row of them doesn't bob as one.
  final double delay;

  @override
  Widget build(BuildContext context) {
    return Ticking(
      builder: (context, seconds) => seconds == null
          ? child
          : ValueListenableBuilder<double>(
              valueListenable: seconds,
              child: child,
              builder: (context, s, child) => Transform.translate(
                offset: Offset(0, s < delay ? 0 : -height * (1 - math.cos(2 * math.pi * ((s - delay) % period) / period)) / 2),
                child: child,
              ),
            ),
    );
  }
}

/// A bee buzzing in place (the logo).
class Buzzing extends StatelessWidget {
  const Buzzing({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Ticking(
      builder: (context, seconds) => seconds == null
          ? child
          : ValueListenableBuilder<double>(
              valueListenable: seconds,
              child: child,
              builder: (context, s, child) {
                final t = (s % 0.3) / 0.3;
                final d = keyframes(t, const [0, 0.25, 0.75, 1], const [0, 1, -1, 0]);
                return Transform.translate(offset: Offset(d, -d), child: child);
              },
            ),
    );
  }
}

/// A bee flying across its box on the design's path, again and again (the hero card).
class BeeFlight extends StatelessWidget {
  const BeeFlight({super.key, this.size = 30, this.period = 9, this.delay = 1, this.color = HiveLook.honeyBright, this.phone = false});

  final double size;
  final double period;
  final double delay;
  final Color color;

  /// The phone card's shorter, lower path.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final bee = ExcludeSemantics(child: Icon(Icons.emoji_nature_rounded, size: size, color: color));
    final List<double> xs = phone ? const [-30, 90, 190, 280, 400] : const [-40, 170, 360, 540, 780];
    final List<double> ys = phone ? const [50, 8, 46, 10, 36] : const [70, 10, 64, 14, 50];
    const List<double> turns = [15, -10, 12, -8, 10];
    const List<double> stops = [0, 0.25, 0.5, 0.75, 1];
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => Ticking(
          builder: (context, seconds) {
            if (seconds == null) return const SizedBox.shrink();
            final stretch = box.maxWidth.isFinite ? box.maxWidth / (phone ? 370 : 740) : 1.0;
            return Align(
              alignment: Alignment.topLeft,
              child: ValueListenableBuilder<double>(
                valueListenable: seconds,
                child: bee,
                builder: (context, s, child) {
                  if (s < delay) return const SizedBox.shrink();
                  final t = ((s - delay) % period) / period;
                  return Transform.translate(
                    offset: Offset(keyframes(t, stops, xs) * stretch, keyframes(t, stops, ys)),
                    child: Transform.rotate(angle: keyframes(t, stops, turns) * math.pi / 180, child: child),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Honey

class _Drip {
  const _Drip(this.left, this.width, this.height, this.period, this.delay);

  /// Where the drip starts, as a share of the width.
  final double left;
  final double width;
  final double height;
  final double period;
  final double delay;
}

const _wideDrips = [
  _Drip(0.04, 24, 32, 4.6, 0),
  _Drip(0.13, 18, 22, 3.8, 1.5),
  _Drip(0.27, 32, 46, 5.4, 0.5),
  _Drip(0.46, 20, 26, 4.2, 2.2),
  _Drip(0.61, 28, 38, 5.0, 1.0),
  _Drip(0.77, 18, 24, 3.9, 2.8),
  _Drip(0.91, 30, 42, 5.6, 0.2),
];

const _phoneDrips = [
  _Drip(0.09, 22, 30, 4.6, 0),
  _Drip(0.36, 16, 20, 3.8, 1.5),
  _Drip(0.62, 28, 40, 5.2, 0.5),
  _Drip(0.86, 18, 24, 4.2, 2.2),
];

// The login page: fewer drips, falling farther.
const _fewWideDrips = [
  _Drip(0.12, 26, 36, 4.6, 0),
  _Drip(0.34, 18, 24, 3.8, 1.5),
  _Drip(0.52, 34, 48, 5.4, 0.5),
  _Drip(0.88, 22, 30, 4.2, 2.2),
];

const _fewPhoneDrips = [
  _Drip(0.10, 20, 28, 4.6, 0),
  _Drip(0.58, 28, 38, 5.2, 0.5),
  _Drip(0.86, 16, 22, 4.2, 2.0),
];

/// The honey bar's wavy lower edge with drops oozing and falling from it. It hangs over the
/// content below the bar and lets every tap through.
class HoneyDrips extends StatelessWidget {
  const HoneyDrips({super.key, this.wide = false, this.few = false});

  final bool wide;

  /// Fewer drips whose drops fall farther (the login page).
  final bool few;

  @override
  Widget build(BuildContext context) {
    final drips = few ? (wide ? _fewWideDrips : _fewPhoneDrips) : (wide ? _wideDrips : _phoneDrips);
    final fall = (wide ? 110.0 : 90.0) + (few ? 50.0 : 0.0);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Ticking(
            builder: (context, seconds) => CustomPaint(
              size: Size.infinite,
              painter: _DripsPainter(seconds: seconds, drips: drips, fall: fall, wide: wide),
            ),
          ),
        ),
      ),
    );
  }
}

class _DripsPainter extends CustomPainter {
  _DripsPainter({required this.seconds, required this.drips, required this.fall, required this.wide}) : super(repaint: seconds);

  final ValueListenable<double>? seconds;
  final List<_Drip> drips;
  final double fall;
  final bool wide;

  static final _wave = Path()
    ..moveTo(0, 0)
    ..lineTo(240, 0)
    ..lineTo(240, 5)
    ..cubicTo(222, 5, 214, 12, 196, 11)
    ..cubicTo(178, 10, 170, 3, 150, 4)
    ..cubicTo(130, 5, 122, 13, 102, 12)
    ..cubicTo(84, 11, 74, 4, 56, 5)
    ..cubicTo(38, 6, 26, 10, 12, 8)
    ..cubicTo(6, 7, 3, 5, 0, 5)
    ..close();

  /// One drop in a 30 × 40 box.
  static final _drop = Path()
    ..moveTo(0, 0)
    ..cubicTo(8, 0, 10.5, 7, 11.2, 15)
    ..cubicTo(11.8, 22, 9, 27, 9, 32)
    ..arcToPoint(const Offset(21, 32), radius: const Radius.circular(6), clockwise: false)
    ..cubicTo(21, 27, 18.2, 22, 18.8, 15)
    ..cubicTo(19.5, 7, 22, 0, 30, 0)
    ..close();

  static final _shine = Path()
    ..moveTo(5, 1.5)
    ..cubicTo(8, 2, 9.5, 6, 10, 11);

  static const _dropColors = [Color(0xFFFFE7B0), Color(0xFFFFE7B0), HiveLook.honey, Color(0xFFE39410)];

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds?.value;
    final honey = Paint()..color = HiveLook.honey;

    // The wavy edge, repeated across.
    for (var x = 0.0; x < size.width; x += 240) {
      canvas.drawPath(_wave.shift(Offset(x, 0)), honey);
    }

    for (var i = 0; i < drips.length; i++) {
      final d = drips[i];
      final left = d.left * size.width;
      const top = 4.0;
      // Grows in once, then oozes.
      final grow = s == null ? 1.0 : Curves.easeOutCubic.transform(((s - (0.5 + i * 0.07)) / 1.1).clamp(0.0, 1.0));
      if (grow <= 0) continue;
      final phase = s == null || s < d.delay ? 0.0 : ((s - d.delay) % d.period) / d.period;
      final ooze = s == null ? 1.0 : keyframes(phase, const [0, 0.45, 0.55, 0.7, 1], const [1, 1.22, 0.92, 1.03, 1], Curves.easeInOut);

      canvas.save();
      canvas.translate(left, top);
      canvas.scale(d.width / 30, d.height / 40 * grow * ooze);
      canvas.drawPath(_drop, honey);
      canvas.drawOval(Rect.fromCenter(center: const Offset(13, 31), width: 3.6, height: 5.6), Paint()..color = const Color(0xFFFFE7B0).withValues(alpha: 0.85));
      if (wide) {
        canvas.drawPath(
          _shine,
          Paint()
            ..color = const Color(0xFFFFD27A).withValues(alpha: 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.restore();

      // A drop that swells at the tip, lets go and falls.
      if (s == null || grow < 1 || s < d.delay) continue;
      final opacity = keyframes(phase, const [0, 0.2, 0.25, 0.45, 1], const [0, 0, 1, 1, 0]);
      if (opacity <= 0) continue;
      final scaleX = keyframes(phase, const [0, 0.2, 0.45, 1], const [0, 0, 1, 0.85]);
      final scaleY = keyframes(phase, const [0, 0.2, 0.45, 1], const [0, 0, 1.1, 1.15]);
      final dy = keyframes(phase, const [0, 0.2, 0.45, 1], [0, 0, 4, fall], Curves.easeIn);
      final w = d.width * 0.37 * scaleX;
      final h = d.width * 0.46 * scaleY;
      if (w <= 0 || h <= 0) continue;
      final rect = Rect.fromCenter(center: Offset(left + d.width / 2, top + d.height * 0.9 + d.width * 0.23 + dy), width: w, height: h);
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.24, -0.36),
            radius: 0.75,
            colors: [for (final c in _dropColors) c.withValues(alpha: opacity)],
            stops: const [0, 0.18, 0.45, 1],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_DripsPainter old) => old.drips != drips || old.seconds != seconds;
}

// ---------------------------------------------------------------------------------------------
// Progress

/// A progress bar filled with moving diagonal stripes (level progress).
class StripedBar extends StatelessWidget {
  const StripedBar({
    super.key,
    required this.value,
    this.height = 8,
    this.track = const Color(0x26FFC24A),
    this.stripeA = HiveLook.honey,
    this.stripeB = HiveLook.honeyBright,
    this.stripe = 8,
    this.semanticLabel,
  });

  final double value;
  final double height;
  final Color track;
  final Color stripeA;
  final Color stripeB;
  final double stripe;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      value: '${(value.clamp(0, 1) * 100).round()}%',
      child: SizedBox(
        height: height,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 1100),
          curve: Curves.easeOutCubic,
          builder: (context, fill, _) => Ticking(
            builder: (context, seconds) => RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: _StripesPainter(fill: fill, seconds: seconds, track: track, a: stripeA, b: stripeB, stripe: stripe),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StripesPainter extends CustomPainter {
  _StripesPainter({required this.fill, required this.seconds, required this.track, required this.a, required this.b, required this.stripe})
    : super(repaint: seconds);

  final double fill;
  final ValueListenable<double>? seconds;
  final Color track;
  final Color a;
  final Color b;
  final double stripe;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, radius), Paint()..color = track);
    final w = size.width * fill;
    if (w <= 0) return;
    final bar = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), radius);
    canvas.save();
    canvas.clipRRect(bar);
    canvas.drawRect(bar.outerRect, Paint()..color = a);
    final band = stripe * 1.4;
    final period = band * 2;
    final shift = ((seconds?.value ?? 0) * 32) % period;
    final paint = Paint()..color = b;
    final h = size.height;
    for (var x = -period - h + shift; x < w + h; x += period) {
      canvas.drawPath(
        Path()
          ..moveTo(x, h)
          ..lineTo(x + band, h)
          ..lineTo(x + band + h, 0)
          ..lineTo(x + h, 0)
          ..close(),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StripesPainter old) => old.fill != fill || old.seconds != seconds || old.a != a || old.b != b || old.track != track;
}

// ---------------------------------------------------------------------------------------------
// Controls

class HiveToggleOption<T> {
  const HiveToggleOption(this.value, this.label, {this.icon, this.key});

  final T value;
  final String label;
  final IconData? icon;
  final Key? key;
}

/// The design's two-way switch: a white strip with the chosen part in propolis and honey.
class HiveToggle<T> extends StatelessWidget {
  const HiveToggle({super.key, required this.value, required this.options, required this.onChanged, this.expand = false, this.tall = false});

  final T value;
  final List<HiveToggleOption<T>> options;
  final ValueChanged<T> onChanged;

  /// Fill the width, each part the same size.
  final bool expand;

  /// Phone-sized parts (38 px).
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final parts = [
      for (final o in options)
        _TogglePart(
          option: o,
          selected: o.value == value,
          tall: tall,
          onTap: () {
            if (o.value != value) onChanged(o.value);
          },
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            expand ? Expanded(child: parts[i]) : parts[i],
          ],
        ],
      ),
    );
  }
}

class _TogglePart<T> extends StatelessWidget {
  const _TogglePart({required this.option, required this.selected, required this.tall, required this.onTap});

  final HiveToggleOption<T> option;
  final bool selected;
  final bool tall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final color = selected ? look.selectedText : look.inkSoft;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        key: option.key,
        color: selected ? look.selectedFill : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          hoverColor: look.softer,
          onTap: onTap,
          child: Container(
            height: tall ? 38 : 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (option.icon != null) ...[Icon(option.icon, size: 17, color: color), const SizedBox(width: 6)],
                Flexible(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: tall ? 13 : 12.5, fontWeight: FontWeight.w600, color: color),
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

/// A red count (unread chats, rewards to claim).
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, this.color = HiveLook.red, this.border});

  final int count;
  final Color color;

  /// A ring around it, to lift it off a coloured background.
  final Color? border;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: border == null ? 18 : 20,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
        border: border == null ? null : Border.all(color: border!, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, height: 1),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Faces

const _facePairs = [
  (Color(0xFFFFE3A8), Color(0xFF8A5A10)),
  (Color(0xFFE7E2FB), Color(0xFF4F3FC4)),
  (Color(0xFFD7F0E3), Color(0xFF1E6E4A)),
  (Color(0xFFFBDCD5), Color(0xFFA63A28)),
  (Color(0xFFDAEAFB), Color(0xFF2B5C99)),
  (Color(0xFFF9DCE7), Color(0xFFA3285A)),
];

/// A person's own colours: the pastel behind their initials and the initials' colour. Each
/// person keeps theirs everywhere.
(Color, Color) facePair(String id) => _facePairs[id.codeUnits.fold<int>(7, (a, c) => (a * 31 + c) & 0x7fffffff) % _facePairs.length];

/// A person as the design draws them: initials on a pastel hexagon (each person keeps their
/// colour), or their photo once it has loaded, with a green dot when they're online.
class HexFace extends ConsumerWidget {
  const HexFace({
    super.key,
    required this.id,
    required this.initials,
    required this.name,
    this.avatarUrl,
    this.width = 40,
    this.online = false,
    this.initialsSize,
  });

  final String id;
  final String initials;
  final String name;
  final String? avatarUrl;
  final double width;
  final bool online;

  /// [width] × 0.32 unless given: a face as small as an icon needs bigger initials.
  final double? initialsSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final pair = facePair(id);
    final bg = look.dark ? Color.alphaBlend(pair.$2.withValues(alpha: 0.5), look.card) : pair.$1;
    final fg = look.dark ? pair.$1 : pair.$2;
    final url = avatarUrl;
    final signedIn = ref.watch(sessionProvider.select((s) => s.signedIn));
    final bytes = url != null && signedIn ? ref.watch(imageBytesProvider(url)).value : null;
    final height = width * 1.15;
    return Semantics(
      label: online ? '$name, online' : name,
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Hex(
              width: width,
              height: height,
              color: bg,
              image: bytes == null ? null : DecorationImage(image: MemoryImage(bytes), fit: BoxFit.cover),
              child: bytes == null
                  ? Text(initials.toUpperCase(), maxLines: 1, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: initialsSize ?? width * 0.32))
                  : null,
            ),
            if (online)
              Positioned(
                right: 0,
                bottom: 2,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(color: const Color(0xFF2E8A5A), shape: BoxShape.circle, border: Border.all(color: look.card, width: 2)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
