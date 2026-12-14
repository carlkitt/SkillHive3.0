import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'hive_look.dart';

/// The glow of the Home design: backgrounds layered as the design layers them (soft elliptical
/// glows over an angled gradient), hexagons floating, sparks twinkling and a sheen sweeping
/// across, and the hexagonal level badge. Everything holds still while the system asks for less
/// motion.

// ---------------------------------------------------------------------------------------------
// Shapes

/// A pointy-top hexagon filling [rect], the design's clip-path.
Path hexPath(Rect rect) => Path()
  ..moveTo(rect.left + rect.width / 2, rect.top)
  ..lineTo(rect.right, rect.top + rect.height * 0.25)
  ..lineTo(rect.right, rect.top + rect.height * 0.75)
  ..lineTo(rect.left + rect.width / 2, rect.bottom)
  ..lineTo(rect.left, rect.top + rect.height * 0.75)
  ..lineTo(rect.left, rect.top + rect.height * 0.25)
  ..close();

// ---------------------------------------------------------------------------------------------
// Backgrounds

/// An angled gradient across [rect], as CSS draws `linear-gradient(<degrees>deg, …)`: 0° runs
/// from the bottom up, 90° from left to right, and the line is long enough to reach the corners.
ui.Gradient angledGradient(Rect rect, double degrees, List<Color> colors, [List<double>? stops]) {
  final a = degrees * math.pi / 180;
  final dir = Offset(math.sin(a), -math.cos(a));
  final half = (rect.width * math.sin(a).abs() + rect.height * math.cos(a).abs()) / 2;
  return ui.Gradient.linear(rect.center - dir * half, rect.center + dir * half, colors, stops);
}

/// [angledGradient] for decorations and hexagons.
class AngledGradient extends LinearGradient {
  const AngledGradient(this.degrees, {required super.colors, super.stops});

  final double degrees;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) => angledGradient(rect, degrees, colors, stops);

  @override
  bool operator ==(Object other) => other is AngledGradient && other.degrees == degrees && super == other;

  @override
  int get hashCode => Object.hash(degrees, super.hashCode);
}

/// A soft elliptical glow, fading out 70% of the way to its edge. Every measure is a share of
/// the box: [x] and [y] place its centre, [rx] and [ry] are its radii.
@immutable
class Glow {
  const Glow(this.color, {required this.x, required this.y, required this.rx, required this.ry});

  final Color color;
  final double x;
  final double y;
  final double rx;
  final double ry;

  void paint(Canvas canvas, Rect rect) {
    final rx = this.rx * rect.width;
    final ry = this.ry * rect.height;
    if (rx <= 0 || ry <= 0) return;
    // A unit circle, stretched to the ellipse.
    final matrix = Float64List(16)
      ..[0] = rx
      ..[5] = ry
      ..[10] = 1
      ..[12] = rect.left + x * rect.width
      ..[13] = rect.top + y * rect.height
      ..[15] = 1;
    final shader = ui.Gradient.radial(Offset.zero, 1, [color, color.withValues(alpha: 0)], const [0, 0.7], TileMode.clamp, matrix);
    canvas.drawRect(rect, Paint()..shader = shader);
  }
}

/// A card's background: [glows] (the first on top) over an angled gradient.
@immutable
class Backdrop {
  const Backdrop({this.degrees = 180, required this.colors, this.stops, this.glows = const []});

  final double degrees;
  final List<Color> colors;
  final List<double>? stops;
  final List<Glow> glows;

  void paint(Canvas canvas, Rect rect) {
    canvas.drawRect(rect, Paint()..shader = angledGradient(rect, degrees, colors, stops));
    for (final g in glows.reversed) {
      g.paint(canvas, rect);
    }
  }

  static const _propolis = [Color(0xFF36271A), Color(0xFF261A0F), Color(0xFF1D140A)];
  static const _propolisStops = [0.0, 0.55, 1.0];
  static const _dark = [Color(0xFF36271A), Color(0xFF1D140A)];

  /// The welcome card on phones.
  static const heroPhone = Backdrop(
    degrees: 160,
    colors: _propolis,
    stops: _propolisStops,
    glows: [
      Glow(Color(0x52FFC24A), x: 0, y: 0, rx: 0.6, ry: 0.7),
      Glow(Color(0x33F5A524), x: 1, y: 0.3, rx: 0.55, ry: 0.6),
      Glow(Color(0x40E8890C), x: 0.9, y: 1.1, rx: 0.7, ry: 0.5),
    ],
  );

  /// The welcome card on wide windows.
  static const heroWide = Backdrop(
    degrees: 160,
    colors: _propolis,
    stops: _propolisStops,
    glows: [
      Glow(Color(0x52FFC24A), x: 0.08, y: 0, rx: 0.45, ry: 1.1),
      Glow(Color(0x38F5A524), x: 0.82, y: 0.5, rx: 0.38, ry: 0.8),
      Glow(Color(0x40E8890C), x: 1, y: 1.1, rx: 0.5, ry: 0.7),
    ],
  );

  /// The missions card on phones.
  static const missions = Backdrop(
    degrees: 160,
    colors: _dark,
    glows: [
      Glow(Color(0x4DFFC24A), x: 0, y: 0, rx: 0.7, ry: 0.6),
      Glow(Color(0x40E8890C), x: 1, y: 1, rx: 0.7, ry: 0.7),
    ],
  );

  /// The top of the missions panel.
  static const missionsTop = Backdrop(
    degrees: 160,
    colors: _dark,
    glows: [
      Glow(Color(0x4DFFC24A), x: 0, y: 0, rx: 0.7, ry: 0.9),
      Glow(Color(0x40E8890C), x: 1, y: 1, rx: 0.7, ry: 0.9),
    ],
  );

  /// The first of the Queen bees.
  static const queen = Backdrop(
    degrees: 160,
    colors: _dark,
    glows: [
      Glow(Color(0x59FFC24A), x: 0, y: 0, rx: 0.6, ry: 0.9),
      Glow(Color(0x40E8890C), x: 1, y: 1, rx: 0.6, ry: 0.8),
    ],
  );

  /// The streak card.
  static Backdrop streak(HiveLook look) => look.dark
      ? const Backdrop(
          degrees: 150,
          colors: [Color(0xFF3D2C12), Color(0xFF4A3412)],
          glows: [
            Glow(Color(0x14FFFFFF), x: 0.15, y: 0.1, rx: 0.7, ry: 0.6),
            Glow(Color(0x40F5A524), x: 1, y: 1, rx: 0.8, ry: 0.7),
          ],
        )
      : const Backdrop(
          degrees: 150,
          colors: [Color(0xFFFFF4DC), Color(0xFFFFE2A3)],
          glows: [
            Glow(Color(0xB3FFFFFF), x: 0.15, y: 0.1, rx: 0.7, ry: 0.6),
            Glow(Color(0x59F5A524), x: 1, y: 1, rx: 0.8, ry: 0.7),
          ],
        );

  /// A Queen bee in their own colours: [pastel] and [accent] are their face's.
  static Backdrop tinted(HiveLook look, Color pastel, Color accent) => Backdrop(
    degrees: 150,
    colors: look.dark
        ? [Color.lerp(look.card, accent, 0.12)!, Color.lerp(look.card, accent, 0.26)!]
        : [Color.lerp(Colors.white, pastel, 0.25)!, Color.lerp(Colors.white, pastel, 0.85)!],
    glows: [
      Glow(Colors.white.withValues(alpha: look.dark ? 0.06 : 0.8), x: 0, y: 0, rx: 0.6, ry: 0.9),
      Glow(accent.withValues(alpha: look.dark ? 0.24 : 0.16), x: 1, y: 1, rx: 0.6, ry: 0.8),
    ],
  );

  /// The "Next session" strip on a post.
  static Backdrop nextSlot(HiveLook look, {required bool wide}) => Backdrop(
    degrees: 150,
    colors: look.dark ? [look.softer, look.soft] : const [Color(0xFFFFF8EA), Color(0xFFFFEFCB)],
    glows: [Glow(const Color(0x38F5A524), x: 1, y: 0.5, rx: wide ? 0.5 : 0.6, ry: 1.2)],
  );
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter(this.backdrop);

  final Backdrop backdrop;

  @override
  void paint(Canvas canvas, Size size) => backdrop.paint(canvas, Offset.zero & size);

  @override
  bool shouldRepaint(_BackdropPainter old) => old.backdrop != backdrop;
}

/// A thin line just inside a rounded box (the design's inset shadow).
class _InsetLinePainter extends CustomPainter {
  const _InsetLinePainter(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), Radius.circular(math.max(0, radius - 0.5))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_InsetLinePainter old) => old.color != color || old.radius != radius;
}

/// A dashed line just inside a rounded box (Add times on a post, an empty Bookings list).
class DashedOutlinePainter extends CustomPainter {
  const DashedOutlinePainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 4, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedOutlinePainter old) => old.color != color || old.radius != radius;
}

// ---------------------------------------------------------------------------------------------
// Things that move

/// How far a loop of [period] seconds has gone at [s] seconds (0–1), starting after [delay].
double loopPhase(double s, double period, [double delay = 0]) => s < delay ? 0 : ((s - delay) % period) / period;

/// Out and back over one loop, eased each way (the design's 0%, 50%, 100% keyframes).
double swing(double phase) => Curves.easeInOut.transform(phase < 0.5 ? phase * 2 : 2 - phase * 2);

/// A hexagon floating up and turning a little, then back. Its top left corner is at [x], [y]
/// (shares of the box) plus [dx], [dy] pixels.
@immutable
class FloatingHex {
  const FloatingHex({
    this.x = 0,
    this.y = 0,
    this.dx = 0,
    this.dy = 0,
    required this.width,
    required this.height,
    required this.color,
    required this.period,
    this.delay = 0,
  });

  final double x;
  final double y;
  final double dx;
  final double dy;
  final double width;
  final double height;
  final Color color;
  final double period;
  final double delay;

  void paint(Canvas canvas, Size size, double? s) {
    final f = s == null ? 0.0 : swing(loopPhase(s, period, delay));
    final rect = Rect.fromLTWH(x * size.width + dx, y * size.height + dy - 12 * f, width, height);
    canvas.save();
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.rotate(12 * f * math.pi / 180);
    canvas.translate(-rect.center.dx, -rect.center.dy);
    canvas.drawPath(hexPath(rect), Paint()..color = color);
    canvas.restore();
  }
}

/// A spark that brightens and grows, then fades. Its top left corner is at [x], [y] (shares of
/// the box) plus [dx], [dy] pixels.
@immutable
class Twinkle {
  const Twinkle({
    this.x = 0,
    this.y = 0,
    this.dx = 0,
    this.dy = 0,
    this.size = 3,
    this.color = const Color(0xFFFFE7B0),
    required this.period,
    this.delay = 0,
    this.glow = 6,
  });

  final double x;
  final double y;
  final double dx;
  final double dy;
  final double size;
  final Color color;
  final double period;
  final double delay;

  /// How far its honey glow reaches.
  final double glow;

  void paint(Canvas canvas, Size box, double? s) {
    // Held at a soft glow when nothing may move.
    final f = s == null ? 0.6 : swing(loopPhase(s, period, delay));
    final opacity = 0.15 + 0.85 * f;
    final scale = 0.6 + 0.4 * f;
    final c = Offset(x * box.width + dx + size / 2, y * box.height + dy + size / 2);
    final r = size / 2 * scale;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = HiveLook.honeyBright.withValues(alpha: opacity)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, glow / 2 * scale),
    );
    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: opacity));
  }
}

/// A band of light sweeping across from left to right, then resting off to the right until the
/// next sweep. [width] is a share of the box; [color] is the band's middle.
@immutable
class Sheen {
  const Sheen({required this.width, required this.color, required this.period, this.delay = 0});

  final double width;
  final Color color;
  final double period;
  final double delay;

  void paint(Canvas canvas, Size size, double? s) {
    if (s == null) return;
    final p = loopPhase(s, period, delay);
    final k = p >= 0.6 ? 1.0 : Curves.easeInOut.transform(p / 0.6);
    final band = width * size.width;
    final left = band * (-1.2 + 5.4 * k);
    final rect = Rect.fromLTWH(-band / 2, -size.height / 2, band, size.height);
    canvas.save();
    canvas.translate(left + band / 2, size.height / 2);
    // Leaning like the design's skewX(-18deg).
    canvas.skew(math.tan(-18 * math.pi / 180), 0);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.centerLeft, rect.centerRight, [color.withValues(alpha: 0), color, color.withValues(alpha: 0)], const [
          0,
          0.5,
          1,
        ]),
    );
    canvas.restore();
  }
}

/// What moves on a card: a sheen under floating hexagons under twinkling sparks.
@immutable
class Sparkles {
  const Sparkles({this.sheen, this.hexes = const [], this.twinkles = const []});

  final Sheen? sheen;
  final List<FloatingHex> hexes;
  final List<Twinkle> twinkles;

  void paint(Canvas canvas, Size size, double? s) {
    sheen?.paint(canvas, size, s);
    for (final h in hexes) {
      h.paint(canvas, size, s);
    }
    for (final t in twinkles) {
      t.paint(canvas, size, s);
    }
  }
}

/// [sparkles] over the whole box, moving while motion is allowed.
class SparkleLayer extends StatelessWidget {
  const SparkleLayer(this.sparkles, {super.key});

  final Sparkles sparkles;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: Ticking(
          builder: (context, seconds) => CustomPaint(size: Size.infinite, painter: _SparklesPainter(sparkles, seconds)),
        ),
      ),
    );
  }
}

class _SparklesPainter extends CustomPainter {
  _SparklesPainter(this.sparkles, this.seconds) : super(repaint: seconds);

  final Sparkles sparkles;
  final ValueListenable<double>? seconds;

  @override
  void paint(Canvas canvas, Size size) => sparkles.paint(canvas, size, seconds?.value);

  @override
  bool shouldRepaint(_SparklesPainter old) => old.sparkles != sparkles || old.seconds != seconds;
}

/// Shrinks a little while pressed (the design's :active scale).
class Squish extends StatefulWidget {
  const Squish({super.key, required this.child, this.scale = 0.97});

  final Widget child;
  final double scale;

  @override
  State<Squish> createState() => _SquishState();
}

class _SquishState extends State<Squish> {
  bool _down = false;

  void _set(bool down) {
    if (down != _down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !MediaQuery.disableAnimationsOf(context) ? widget.scale : 1,
        duration: const Duration(milliseconds: 150),
        child: widget.child,
      ),
    );
  }
}

/// Rises a little under the pointer (wide windows).
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child, this.lift = 3});

  final Widget child;
  final double lift;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _hover && !MediaQuery.disableAnimationsOf(context) ? -widget.lift : 0),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        child: widget.child,
        builder: (context, y, child) => Transform.translate(offset: Offset(0, y), child: child),
      ),
    );
  }
}

/// A card as the design paints its glowing ones: [backdrop], then [sparkles], then [child];
/// rounded by [radius], with [shadows] under it and an optional [border] just inside.
class GlowCard extends StatelessWidget {
  const GlowCard({
    super.key,
    required this.backdrop,
    this.sparkles,
    this.radius = 20,
    this.shadows,
    this.border,
    this.padding = EdgeInsets.zero,
    this.onTap,
    this.squish = false,
    required this.child,
  });

  final Backdrop backdrop;
  final Sparkles? sparkles;
  final double radius;
  final List<BoxShadow>? shadows;
  final Color? border;
  final EdgeInsetsGeometry padding;

  /// Makes the whole card a button, with the ripple over the background.
  final VoidCallback? onTap;

  /// Shrinks a little while pressed.
  final bool squish;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final round = BorderRadius.circular(radius);
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Material(
        type: MaterialType.transparency,
        child: InkWell(borderRadius: round, onTap: onTap, child: content),
      );
    }
    final Widget card = DecoratedBox(
      decoration: BoxDecoration(borderRadius: round, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: round,
        child: CustomPaint(
          painter: _BackdropPainter(backdrop),
          foregroundPainter: border == null ? null : _InsetLinePainter(border!, radius),
          child: Stack(
            children: [
              if (sparkles != null) Positioned.fill(child: SparkleLayer(sparkles!)),
              content,
            ],
          ),
        ),
      ),
    );
    return squish ? Squish(child: card) : card;
  }
}

/// A honey ring spreading out from [child] and fading, again and again (the design's nowPulse).
/// Round when [circle], else following [radius].
class PulseRing extends StatelessWidget {
  const PulseRing({
    super.key,
    required this.child,
    this.circle = false,
    this.radius = 9,
    this.period = 1.6,
    this.delay = 0,
    this.spread = 8,
  });

  final Widget child;
  final bool circle;
  final double radius;
  final double period;
  final double delay;
  final double spread;

  @override
  Widget build(BuildContext context) {
    return Ticking(
      builder: (context, seconds) => seconds == null
          ? child
          : CustomPaint(
              painter: _PulsePainter(seconds, circle: circle, radius: radius, period: period, delay: delay, spread: spread),
              child: child,
            ),
    );
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.seconds, {required this.circle, required this.radius, required this.period, required this.delay, required this.spread})
    : super(repaint: seconds);

  final ValueListenable<double> seconds;
  final bool circle;
  final double radius;
  final double period;
  final double delay;
  final double spread;

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds.value;
    if (s < delay) return;
    final p = Curves.easeOut.transform(loopPhase(s, period, delay));
    final grow = spread * p;
    final paint = Paint()..color = HiveLook.honey.withValues(alpha: 0.6 * (1 - p));
    if (circle) {
      canvas.drawCircle(size.center(Offset.zero), size.shortestSide / 2 + grow, paint);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius((Offset.zero & size).inflate(grow), Radius.circular(radius + grow)), paint);
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) =>
      old.seconds != seconds || old.circle != circle || old.radius != radius || old.period != period || old.spread != spread;
}

/// The streak's fire: a warm glow breathing behind a flickering flame.
class FireHalo extends StatelessWidget {
  const FireHalo({super.key, this.size = 34, this.icon = 26});

  final double size;
  final double icon;

  @override
  Widget build(BuildContext context) {
    const halo = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // Out to the corners of the box, as CSS sizes a circle gradient (√2/2).
        gradient: RadialGradient(radius: 0.7071, colors: [Color(0x8CFF961E), Color(0x00FF961E)], stops: [0, 0.7]),
      ),
      child: SizedBox.expand(),
    );
    final flame = Icon(Icons.local_fire_department_rounded, size: icon, color: const Color(0xFFE8650C));
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Ticking(
          builder: (context, seconds) {
            if (seconds == null) return Stack(alignment: Alignment.center, children: [halo, flame]);
            return ValueListenableBuilder<double>(
              valueListenable: seconds,
              builder: (context, s, _) {
                final h = swing(loopPhase(s, 1.8));
                final f = swing(loopPhase(s, 1.2));
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Opacity(opacity: 0.5 + 0.5 * h, child: Transform.scale(scale: 0.9 + 0.25 * h, child: halo)),
                    Transform.rotate(
                      angle: (-3 + 6 * f) * math.pi / 180,
                      child: Transform.scale(scale: 1 + 0.12 * f, child: flame),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The level badge

/// Your level on a honey hexagon inside a hexagonal track that fills toward the next level,
/// with a glow breathing behind it, a dotted ring slowly turning around it and sparks.
class HexLevelBadge extends StatelessWidget {
  const HexLevelBadge({super.key, required this.level, required this.fraction, this.size = 150});

  final int level;

  /// Of the way to the next level, 0–1.
  final double fraction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final big = size >= 120;
    final hexW = size * 0.56;
    final track = size / 150 * (big ? 9 : 11);
    final still = MediaQuery.disableAnimationsOf(context);
    const delay = 450;
    const length = 1400;
    return Semantics(
      label: 'Level $level, ${(fraction.clamp(0, 1) * 100).round()}% of the way to the next',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: Ticking(builder: (context, seconds) => CustomPaint(painter: _BadgeGlowPainter(seconds, big: big))),
                ),
              ),
            ),
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: fraction.clamp(0, 1).toDouble()),
                duration: still ? Duration.zero : const Duration(milliseconds: delay + length),
                curve: const Interval(delay / (delay + length), 1, curve: Cubic(0.2, 0.7, 0.2, 1)),
                builder: (context, f, _) => CustomPaint(painter: _HexTrackPainter(f, stroke: track)),
              ),
            ),
            Entrance(
              pop: true,
              delay: const Duration(milliseconds: 300),
              child: SizedBox(
                width: hexW,
                height: hexW * 1.15,
                child: ClipPath(
                  clipper: const HexagonClipper(cornerRadius: 0),
                  child: CustomPaint(
                    painter: const _BackdropPainter(
                      Backdrop(
                        colors: [HiveLook.honey, HiveLook.honey],
                        glows: [Glow(Color(0x2EFFFFFF), x: 0.5, y: 0.05, rx: 0.9, ry: 0.45)],
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'LEVEL',
                          style: TextStyle(
                            fontSize: big ? 8 : 6,
                            fontWeight: FontWeight.w700,
                            letterSpacing: big ? 1.3 : 0.85,
                            height: 1.2,
                            color: HiveLook.propolis.withValues(alpha: 0.75),
                          ),
                        ),
                        Text('$level', style: hiveTitle(big ? 36 : 24, weight: FontWeight.w800, height: 0.95, color: HiveLook.propolis)),
                        SizedBox(height: big ? 2 : 1),
                        Icon(Icons.emoji_nature_rounded, size: big ? 14 : 10, color: HiveLook.propolis),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgeGlowPainter extends CustomPainter {
  _BadgeGlowPainter(this.seconds, {required this.big}) : super(repaint: seconds);

  final ValueListenable<double>? seconds;
  final bool big;

  static const _bigSparks = [
    Twinkle(dx: 14, dy: 30, size: 4, period: 2.4, glow: 8),
    Twinkle(x: 1, dx: -13, dy: 58, period: 3, delay: 0.8),
    Twinkle(dx: 30, y: 1, dy: -13, color: Color(0xFFFFD27A), period: 2.8, delay: 1.5),
  ];
  static const _smallSparks = [
    Twinkle(dx: 6, dy: 18, period: 2.4),
    Twinkle(x: 1, dx: -7, y: 1, dy: -25, color: Color(0xFFFFD27A), period: 3, delay: 0.8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds?.value;
    final c = size.center(Offset.zero);

    // The glow behind, breathing.
    final g = s == null ? 0.5 : swing(loopPhase(s, 3));
    final r = size.width * 0.38 * (0.92 + 0.14 * g);
    canvas.drawCircle(
      c,
      r,
      Paint()
        // CSS sizes a circle gradient to the box's farthest corner: r·√2.
        ..shader = ui.Gradient.radial(c, r * math.sqrt2, [Color.fromRGBO(255, 180, 50, 0.45 * (0.55 + 0.45 * g)), const Color.fromRGBO(255, 180, 50, 0)], const [
          0,
          0.68,
        ]),
    );

    // The dotted ring, turning once every 30 seconds.
    final ring = size.width * 72 / 150;
    final dash = big ? 2.0 : 1.3;
    final gap = big ? 8.0 : 5.8;
    final count = (2 * math.pi * ring / (dash + gap)).floor();
    final dots = Paint()
      ..color = HiveLook.honeyBright.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = big ? 1.5 : 1.3
      ..strokeCap = StrokeCap.round;
    final turn = s == null ? 0.0 : loopPhase(s, 30) * 2 * math.pi;
    final sweep = dash / ring;
    final box = Rect.fromCircle(center: c, radius: ring);
    for (var i = 0; i < count; i++) {
      canvas.drawArc(box, turn + i * 2 * math.pi / count, sweep, false, dots);
    }

    for (final t in big ? _bigSparks : _smallSparks) {
      t.paint(canvas, size, s);
    }
  }

  @override
  bool shouldRepaint(_BadgeGlowPainter old) => old.seconds != seconds || old.big != big;
}

/// The hexagonal track around the badge, drawn clockwise from the top as far as [fraction].
class _HexTrackPainter extends CustomPainter {
  const _HexTrackPainter(this.fraction, {required this.stroke});

  final double fraction;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 62 / 150;
    final path = Path()..moveTo(c.dx, c.dy - r);
    for (var i = 1; i <= 6; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      path.lineTo(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
    }
    path.close();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, line..color = HiveLook.honeyBright.withValues(alpha: 0.14));
    if (fraction <= 0) return;
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * fraction.clamp(0, 1)),
      line
        ..color = HiveLook.honey
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_HexTrackPainter old) => old.fraction != fraction || old.stroke != stroke;
}
