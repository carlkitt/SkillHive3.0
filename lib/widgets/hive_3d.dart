import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'hive_look.dart';

/// The design's 3D bee and hive. The design draws them with three.js; here the same shapes,
/// lights and motion are drawn by a small painter: meshes lit per vertex, sorted back to front,
/// drawn as triangles, and smoothed by drawing at twice the size on low-density screens.

// ---------------------------------------------------------------------------------------------
// Widgets

/// A bee flying across a honey bar every few seconds, behind what's on the bar (the wide bar,
/// and the honey headers on phones). Nothing while the system asks for less motion.
class BarBee extends StatelessWidget {
  const BarBee({super.key, this.phone = false});

  /// The phone headers' path: in pixels, a little lower and slower.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Ticking(
            builder: (context, seconds) => seconds == null
                ? const SizedBox.shrink()
                : CustomPaint(size: Size.infinite, painter: _BarBeePainter(seconds, phone: phone, dpr: dpr)),
          ),
        ),
      ),
    );
  }
}

/// The foot of the wide sidebar: a warm glow, twinkling specks, and a hive with a bee circling
/// above it. Holds still while the system asks for less motion.
class SidebarHive extends StatelessWidget {
  const SidebarHive({super.key});

  static const _specks = [
    (0.16, 0.60, 2.6, 0.0),
    (0.46, 0.66, 3.4, 0.7),
    (0.84, 0.72, 2.9, 1.3),
    (0.12, 0.88, 3.8, 0.3),
    (0.56, 0.90, 2.4, 1.9),
    (0.90, 0.56, 3.1, 2.4),
    (0.40, 0.48, 3.6, 1.1),
  ];

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: ClipRect(
            child: Ticking(
              builder: (context, seconds) => CustomPaint(
                size: Size.infinite,
                painter: _SidebarPainter(seconds, dpr: dpr),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The login page's hive on its stand with a bee circling it (the design's mountHive):
/// [across] world units fit the width, the bottom edge is at height [bottom] (below the floor
/// when negative), the bee circles [orbit] units out and climbs at most [span] units. Holds
/// still while the system asks for less motion.
class OrbitHive extends StatelessWidget {
  const OrbitHive({super.key, required this.across, required this.orbit, required this.bottom, required this.span});

  final double across;
  final double orbit;
  final double bottom;
  final double span;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Ticking(
            builder: (context, seconds) => CustomPaint(
              size: Size.infinite,
              painter: _OrbitHivePainter(seconds, across: across, orbit: orbit, bottom: bottom, span: span, dpr: dpr),
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbitHivePainter extends CustomPainter {
  _OrbitHivePainter(this.seconds, {required this.across, required this.orbit, required this.bottom, required this.span, required this.dpr})
    : super(repaint: seconds);

  final ValueListenable<double>? seconds;
  final double across;
  final double orbit;
  final double bottom;
  final double span;
  final double dpr;

  static final _scene = _Scene3D();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = seconds?.value ?? 2.5;
    final tall = across * size.height / size.width;
    final dist = (tall / 2) / math.tan(16 * math.pi / 180);
    final cy = bottom + tall / 2;
    final cam = _Camera.perspective(_V(0, cy + 0.35, dist), _V(0, cy, 0), fovDeg: 32);
    final climb = math.max(0.0, math.min(tall + bottom - 2.3, span));
    _V path(double s) {
      final a = s * 0.5;
      return _V(math.sin(a) * orbit, 1.3 + (0.5 + 0.5 * math.sin(s * 0.29)) * climb + math.sin(s * 2.3) * 0.05, math.cos(a) * 0.75);
    }

    // The bee flies above the hive's top, so the two never cross: the farther one goes first,
    // each smoothed on its own (two small images, not one the size of the whole flight).
    final (hive, bee, lights) = _hiveScene(t, path);
    final behind = path(t).z < 0;
    _scene.draw(canvas, size, cam, lights, behind ? bee : hive, dpr: dpr);
    _scene.draw(canvas, size, cam, lights, behind ? hive : bee, dpr: dpr);
  }

  @override
  bool shouldRepaint(_OrbitHivePainter old) =>
      old.seconds != seconds || old.across != across || old.orbit != orbit || old.bottom != bottom || old.span != span || old.dpr != dpr;
}

/// The hive at [t] seconds (swaying, its drop oozing, the glow in its door pulsing) and the bee
/// on [path]: the hive's meshes, the bee's and the lights.
(List<(_Mesh, _T)>, List<(_Mesh, _T)>, _Lights) _hiveScene(double t, _V Function(double s) path) {
  final hiveAt = _T(_M.euler(0, math.sin(t * 0.4) * 0.25, math.sin(t * 0.9) * 0.02), _V.zero);
  final at = path(t);
  final bee = _BeeModel.shared.pose(
    _T(_M.facing(path(t + 0.15) - at) * _M.scale(0.27, 0.27, 0.27), at),
    rig: _V(math.sin(t * 2.3) * 0.08, 0, math.cos(t * 0.5) * 0.35),
    flap: math.sin(t * 48),
  );
  final lights = _Lights(
    sky: const Color(0xFFFFF1D0),
    ground: const Color(0xFF3A2410),
    hemi: 1.3,
    dirs: [_Dir(const _V(3, 5, 5), Colors.white, 2.2), _Dir(const _V(-4, 2, -4), const Color(0xFFFFB938), 2.0)],
    point: _Point(hiveAt.apply(_HiveModel.glowAt), const Color(0xFFFFB938), 1 + 0.4 * math.sin(t * 2), 2.5),
  );
  return (_HiveModel.shared.pose(hiveAt, drip: 1 + 0.35 * (0.5 + 0.5 * math.sin(t * 1.6))), bee, lights);
}

class _BarBeePainter extends CustomPainter {
  _BarBeePainter(this.seconds, {required this.phone, required this.dpr}) : super(repaint: seconds);

  final ValueListenable<double> seconds;
  final bool phone;
  final double dpr;

  static final _scene = _Scene3D();

  static final _lights = _Lights(
    sky: const Color(0xFFFFF1D0),
    ground: const Color(0xFF3A2410),
    hemi: 1.3,
    dirs: [_Dir(const _V(3, 5, 5), Colors.white, 2.2), _Dir(const _V(-4, 2, -4), const Color(0xFFFFE7B0), 1.6)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = seconds.value;
    final _Camera cam;
    final _V Function(double u) path;
    final double u;
    final double scale;
    final double flap;
    if (phone) {
      // mountFlyer(px 30, ampPx 18, period 10, yPx 6): one unit is one pixel.
      final w = size.width;
      cam = _Camera.ortho(const _V(0, 60, 400), _V.zero, left: -w / 2, right: w / 2, top: size.height / 2, bottom: -size.height / 2);
      path = (u) => _V(-w / 2 - 40 + u * (w + 80), 6 + math.sin(u * math.pi * 4) * 18, math.sin(u * math.pi * 2) * 30);
      u = ((t + 1) % 10) / 10;
      scale = 30 / 3.3;
      flap = math.sin(t * 48);
    } else {
      // The wide bar: one unit is the bar's height.
      final w = size.width / size.height;
      cam = _Camera.ortho(const _V(0, 0.35, 5), _V.zero, left: -w / 2, right: w / 2, top: 0.5, bottom: -0.5);
      path = (u) => _V(-w / 2 - 0.4 + u * (w + 0.8), math.sin(u * math.pi * 4) * 0.2, math.sin(u * math.pi * 2) * 0.35);
      u = ((t + 1) % 9) / 9;
      scale = 0.13;
      flap = math.sin(t * 48 + 1);
    }
    final at = path(u);
    final ahead = path(u + 0.01);
    final bee = _BeeModel.shared.pose(
      _T(_M.facing(ahead - at) * _M.scale(scale, scale, scale), at),
      rig: _V(math.sin(t * 2.6) * 0.1, 0, math.cos(u * math.pi * 4) * 0.4),
      flap: flap,
    );
    _scene.draw(canvas, size, cam, _lights, bee, dpr: dpr);
  }

  @override
  bool shouldRepaint(_BarBeePainter old) => old.seconds != seconds || old.phone != phone || old.dpr != dpr;
}

class _SidebarPainter extends CustomPainter {
  _SidebarPainter(this.seconds, {required this.dpr}) : super(repaint: seconds);

  final ValueListenable<double>? seconds;
  final double dpr;

  static final _scene = _Scene3D();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final moving = seconds != null;
    final t = seconds?.value ?? 2.5;

    // The warm glow under the hive, breathing every 6 s.
    final breath = moving ? (1 - math.cos(2 * math.pi * (t % 6) / 6)) / 2 : 0.0;
    final glowRect = Rect.fromLTWH(-0.3 * size.width, size.height * 0.52, size.width * 1.6, size.height * 0.6);
    canvas.save();
    canvas.translate(glowRect.center.dx, glowRect.top + glowRect.height * 0.6);
    canvas.scale(1 + 0.12 * breath);
    canvas.translate(-glowRect.center.dx, -(glowRect.top + glowRect.height * 0.6));
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.2),
          radius: 0.5,
          colors: [HiveLook.honey.withValues(alpha: 0.24 * (0.55 + 0.45 * breath)), HiveLook.honey.withValues(alpha: 0)],
          stops: const [0, 0.7],
        ).createShader(glowRect),
    );
    canvas.restore();
    final topGlow = Rect.fromLTWH(-0.2 * size.width, -0.1 * size.height, size.width * 0.9, size.height * 0.3);
    canvas.drawRect(
      topGlow,
      Paint()
        ..shader = RadialGradient(
          colors: [HiveLook.honeyBright.withValues(alpha: 0.08), HiveLook.honeyBright.withValues(alpha: 0)],
          stops: const [0, 0.7],
        ).createShader(topGlow),
    );

    // Specks of pollen, twinkling.
    for (final (x, y, period, delay) in SidebarHive._specks) {
      final phase = moving ? (((t - delay) % period) + period) % period / period : 0.5;
      final k = (1 - math.cos(2 * math.pi * phase)) / 2;
      final c = Offset(x * size.width, y * size.height - 10 * k);
      final r = 1.5 * (0.6 + 0.4 * k);
      final opacity = 0.1 + 0.9 * k;
      canvas.drawCircle(c, r * 3, Paint()..color = HiveLook.honeyBright.withValues(alpha: 0.35 * opacity)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFE7B0).withValues(alpha: opacity));
    }

    // The hive and the bee (the design's camera: 2.7 units across, the floor at the bottom).
    const across = 2.7;
    final aspect = size.width / size.height;
    final tall = across / aspect;
    final half = math.tan(16 * math.pi / 180);
    final dist = (tall / 2) / half;
    final cy = -0.5 + tall / 2;
    final cam = _Camera.perspective(_V(0, cy + 0.35, dist), _V(0, cy, 0), fovDeg: 32);

    final span = math.max(0.0, tall - 2.1);
    _V path(double s) {
      final a = s * 0.5;
      return _V(math.sin(a) * 0.78, 1.3 + (0.5 + 0.5 * math.sin(s * 0.29)) * span + math.sin(s * 2.3) * 0.05, math.cos(a) * 0.75);
    }

    final (hive, bee, lights) = _hiveScene(t, path);
    _scene.draw(canvas, size, cam, lights, [...hive, ...bee], dpr: dpr);
  }

  @override
  bool shouldRepaint(_SidebarPainter old) => old.seconds != seconds || old.dpr != dpr;
}

// ---------------------------------------------------------------------------------------------
// The models (the design's makeBee and its skep hive, part for part)

class _Wing {
  const _Wing(this.mesh, this.pivot, this.side, this.amp);
  final _Mesh mesh;
  final _V pivot;
  final double side;
  final double amp;
}

class _BeeModel {
  _BeeModel._(this.body, this.wings);

  /// Everything but the wings, in the rig's space.
  final List<_Mesh> body;
  final List<_Wing> wings;

  static final shared = _build();

  /// The bee at [world] (its place, heading and size), the rig tilted by [rig] (Euler angles),
  /// the wings at [flap] (−1 to 1).
  List<(_Mesh, _T)> pose(_T world, {required _V rig, required double flap}) {
    final rigAt = world * _T(_M.euler(rig.x, rig.y, rig.z), _V.zero);
    return [
      for (final m in body) (m, rigAt),
      for (final w in wings) (w.mesh, rigAt * _T(_M.euler(0.15 * flap, 0, w.side * (0.25 + 0.8 * flap * w.amp)), w.pivot)),
    ];
  }

  static _BeeModel _build() {
    const yellow = Color(0xFFFFC93C);
    const brown = Color(0xFF3A2410);
    final eye = _Mat(const Color(0xFF120A04), rough: 0.08, clear: 1);
    final white = _Mat(Colors.white, basic: true);
    final pink = _Mat(const Color(0xFFFF7E8E), rough: 0.6);
    final tip = _Mat(const Color(0xFFFFC24A), rough: 0.2, clear: 1, emissive: const Color(0xFF7A4A05), emissiveStrength: 0.6);
    final wing = _Mat(const Color(0xFFE8F6FF), rough: 0.1, opacity: 0.55, twoSided: true, emissive: const Color(0xFF9FD4FF), emissiveStrength: 0.15);

    final body = <_Mesh>[];
    // The abdomen: a stretched sphere turned to lie along z, its stripes running round it,
    // yellow at the thorax end.
    final abdomen = _T.of(position: const _V(0, 0, -0.55), scale: const _V(0.82, 0.8, 1.1)) * _T(_M.rotX(math.pi / 2), _V.zero);
    const stripes = [(0.0, 0.2, yellow), (0.2, 0.33, brown), (0.33, 0.5, yellow), (0.5, 0.64, brown), (0.64, 0.8, yellow), (0.8, 1.0, brown)];
    for (final (from, to, color) in stripes) {
      final rows = math.max(2, ((to - from) * 14).round());
      body.add(_sphere(_Mat(color, rough: 0.35, clear: 0.7), 18, rows, theta0: from * math.pi, theta1: to * math.pi).moved(abdomen));
    }
    body.add(
      _sphere(_Mat(const Color(0xFFE9A21C), rough: 0.9, sheen: 1, sheenColor: const Color(0xFFFFE29A)), 14, 10, radius: 0.6)
          .moved(_T.of(position: const _V(0, 0.08, 0.55))),
    );
    final head = _T.of(position: const _V(0, 0.22, 1.25));
    body.add(_sphere(_Mat(yellow, rough: 0.3, clear: 0.8), 16, 12, radius: 0.64).moved(head));
    for (final s in const [-1.0, 1.0]) {
      body
        ..add(_sphere(eye, 10, 8, radius: 0.19).moved(head * _T.of(position: _V(0.24 * s, 0.1, 0.55), scale: const _V(0.85, 1.1, 0.6))))
        ..add(_sphere(white, 6, 4, radius: 0.055).moved(head * _T.of(position: _V(0.24 * s - 0.05, 0.19, 0.66))))
        ..add(_sphere(white, 5, 3, radius: 0.025).moved(head * _T.of(position: _V(0.24 * s + 0.06, 0.03, 0.67))))
        ..add(_sphere(pink, 8, 6, radius: 0.1).moved(head * _T.of(position: _V(0.4 * s, -0.12, 0.45), scale: const _V(1, 0.55, 0.4))));
      final antenna = head * _T.of(position: _V(0.2 * s, 0.5, 0.2), rotation: _V(0.5, 0, -0.35 * s));
      body
        ..add(_cylinder(eye, 0.025, 0.03, 0.55, 6).moved(antenna * _T.of(position: const _V(0, 0.27, 0))))
        ..add(_sphere(tip, 8, 6, radius: 0.08).moved(antenna * _T.of(position: const _V(0, 0.58, 0))));
      for (var k = 0; k < 3; k++) {
        body.add(_cylinder(eye, 0.035, 0.03, 0.42, 6).moved(_T.of(position: _V(0.32 * s, -0.48, 0.75 - k * 0.32), rotation: _V(0.35, 0, 0.35 * s))));
      }
    }
    body
      ..add(_torus(eye, 0.1, 0.022, 5, 10, math.pi).moved(head * _T.of(position: const _V(0, -0.1, 0.62), rotation: const _V(0, 0, math.pi))))
      ..add(_cylinder(eye, 0, 0.1, 0.32, 10).moved(_T.of(position: const _V(0, -0.02, -1.78), rotation: const _V(-math.pi / 2, 0, 0))));

    final wings = <_Wing>[];
    for (final s in const [-1.0, 1.0]) {
      for (final (length, width, sweep, z, amp) in const [(1.25, 0.62, -0.45, 0.62, 1.0), (0.85, 0.42, -0.85, 0.35, 0.92)]) {
        // CircleGeometry scaled, moved out to its root, laid flat, swept back; mirrored on the left.
        final shape = _T(_M.scale(s < 0 ? -1 : 1, 1, 1), _V.zero) *
            _T(_M.rotY(sweep), _V.zero) *
            _T(_M.rotX(-math.pi / 2), _V.zero) *
            _T(_M.identity, _V(length / 2, 0, 0)) *
            _T(_M.scale(length / 2, width / 2, 1), _V.zero);
        wings.add(_Wing(_disc(wing, 20).moved(shape), _V(0.22 * s, 0.6, z), s, amp));
      }
    }
    return _BeeModel._(body, wings);
  }
}

class _HiveModel {
  _HiveModel._(this.parts, this.drip);

  final List<_Mesh> parts;

  /// The drop under the door, stretched as it oozes.
  final _Mesh drip;

  static const _radius = 0.62;
  static const _height = 0.98;
  static const _doorY = 0.24;
  static const _doorZ = _radius * 0.93;

  /// Where the glow inside the door shines from.
  static const glowAt = _V(0, _doorY, _doorZ + 0.4);

  static final shared = _build();

  List<(_Mesh, _T)> pose(_T at, {required double drip}) => [
    for (final m in parts) (m, at),
    (this.drip, at * _T(_M.scale(1, drip, 1), const _V(0.1, _doorY - 0.2, _doorZ + 0.06))),
  ];

  static _HiveModel _build() {
    // The skep: a lathe of a rounded dome with five bulging bands.
    final profile = <(double, double)>[(_radius * 0.82, -0.02)];
    for (var i = 0; i <= 80; i += 2) {
      final t = i / 80;
      var r = _radius * math.pow(math.max(0, 1 - math.pow(t, 2.2)), 0.55);
      r *= 0.9 + 0.1 * math.pow(math.sin(t * math.pi * 5.5 + 0.3).abs(), 0.5);
      profile.add((math.max(r, 0.0001), t * _height));
    }
    final straw = _Mat(const Color(0xFFF2A52A), rough: 0.55, clear: 0.25, sheen: 0.6, sheenColor: const Color(0xFFFFE08A));
    final door = _T.of(position: const _V(0, _doorY, _doorZ + 0.03), scale: const _V(1, 1.15, 1));
    return _HiveModel._(
      [
        _lathe(straw, profile, 26),
        _sphere(straw, 10, 7, radius: 0.09).moved(_T.of(position: const _V(0, _height + 0.02, 0))),
        _disc(_Mat(const Color(0xFF140A03), basic: true), 20, radius: 0.15).moved(door).onTop(0.2),
        _torus(_Mat(const Color(0xFFFFC24A), rough: 0.35, clear: 0.6), 0.16, 0.035, 7, 22, 2 * math.pi).moved(door).onTop(0.2),
        _cylinder(_Mat(const Color(0xFF6B4220), rough: 0.8), 0.88, 0.92, 0.08, 30, caps: true).moved(_T.of(position: const _V(0, -0.06, 0))),
      ],
      _sphere(_Mat(const Color(0xFFF5A524), rough: 0.1, clear: 1), 10, 7, radius: 0.05).onTop(0.2),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Vectors and transforms

@immutable
class _V {
  const _V(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;

  static const zero = _V(0, 0, 0);

  _V operator +(_V o) => _V(x + o.x, y + o.y, z + o.z);
  _V operator -(_V o) => _V(x - o.x, y - o.y, z - o.z);
  _V operator *(double s) => _V(x * s, y * s, z * s);
  double dot(_V o) => x * o.x + y * o.y + z * o.z;
  _V cross(_V o) => _V(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(x * x + y * y + z * z);

  _V get unit {
    final l = length;
    return l < 1e-12 ? this : this * (1 / l);
  }
}

/// A 3 × 3 matrix, row by row.
@immutable
class _M {
  const _M(this.a, this.b, this.c, this.d, this.e, this.f, this.g, this.h, this.i);
  final double a, b, c;
  final double d, e, f;
  final double g, h, i;

  static const identity = _M(1, 0, 0, 0, 1, 0, 0, 0, 1);

  factory _M.rotX(double t) {
    final c = math.cos(t), s = math.sin(t);
    return _M(1, 0, 0, 0, c, -s, 0, s, c);
  }

  factory _M.rotY(double t) {
    final c = math.cos(t), s = math.sin(t);
    return _M(c, 0, s, 0, 1, 0, -s, 0, c);
  }

  factory _M.rotZ(double t) {
    final c = math.cos(t), s = math.sin(t);
    return _M(c, -s, 0, s, c, 0, 0, 0, 1);
  }

  factory _M.scale(double x, double y, double z) => _M(x, 0, 0, 0, y, 0, 0, 0, z);

  /// three.js Euler angles, order XYZ.
  factory _M.euler(double x, double y, double z) => _M.rotX(x) * _M.rotY(y) * _M.rotZ(z);

  /// Turns an object's +z toward [dir], keeping it upright (three.js lookAt for objects).
  factory _M.facing(_V dir) {
    final z = dir.unit;
    var x = const _V(0, 1, 0).cross(z);
    x = x.length < 1e-6 ? const _V(1, 0, 0) : x.unit;
    final y = z.cross(x);
    return _M(x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z);
  }

  _M operator *(_M o) => _M(
    a * o.a + b * o.d + c * o.g,
    a * o.b + b * o.e + c * o.h,
    a * o.c + b * o.f + c * o.i,
    d * o.a + e * o.d + f * o.g,
    d * o.b + e * o.e + f * o.h,
    d * o.c + e * o.f + f * o.i,
    g * o.a + h * o.d + i * o.g,
    g * o.b + h * o.e + i * o.h,
    g * o.c + h * o.f + i * o.i,
  );

  _V apply(_V v) => _V(a * v.x + b * v.y + c * v.z, d * v.x + e * v.y + f * v.z, g * v.x + h * v.y + i * v.z);

  /// What normals go through: the inverse, transposed (the cofactors over the determinant).
  _M get normals {
    final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    final k = det.abs() < 1e-12 ? 0.0 : 1 / det;
    return _M(
      (e * i - f * h) * k,
      -(d * i - f * g) * k,
      (d * h - e * g) * k,
      -(b * i - c * h) * k,
      (a * i - c * g) * k,
      -(a * h - b * g) * k,
      (b * f - c * e) * k,
      -(a * f - c * d) * k,
      (a * e - b * d) * k,
    );
  }
}

/// A placement: [m] (turn and size), then a move by [t].
@immutable
class _T {
  const _T(this.m, this.t);
  final _M m;
  final _V t;

  /// A three.js Object3D's position, rotation (Euler XYZ) and scale.
  factory _T.of({_V position = _V.zero, _V rotation = _V.zero, _V scale = const _V(1, 1, 1)}) =>
      _T(_M.euler(rotation.x, rotation.y, rotation.z) * _M.scale(scale.x, scale.y, scale.z), position);

  /// [child] placed inside this.
  _T operator *(_T child) => _T(m * child.m, m.apply(child.t) + t);

  _V apply(_V p) => m.apply(p) + t;
}

// ---------------------------------------------------------------------------------------------
// Meshes (three.js geometries: same vertices, normals and faces)

class _Mat {
  _Mat(
    Color color, {
    this.rough = 0.5,
    double clear = 0,
    this.sheen = 0,
    Color sheenColor = Colors.white,
    Color? emissive,
    double emissiveStrength = 1,
    this.basic = false,
    this.opacity = 1,
    this.twoSided = false,
  }) : albedo = _linear(color),
       sheenTint = _linear(sheenColor),
       glow = emissive == null ? _V.zero : _linear(emissive) * emissiveStrength,
       coat = clear * 0.35,
       flat = _argb(_linear(color), opacity) {
    // A GGX highlight's peak and spread, widened for per-vertex light.
    final alpha = rough * rough;
    spec = math.min(0.01 / (math.pi * alpha * alpha), 0.45);
    shine = (2 / (alpha * alpha) - 2).clamp(6.0, 64.0);
  }

  final double rough;
  final double sheen;
  final bool basic;
  final double opacity;
  final bool twoSided;
  final _V albedo;
  final _V sheenTint;
  final _V glow;
  final double coat;

  /// Unlit (MeshBasicMaterial).
  final int flat;
  late final double spec;
  late final double shine;
}

class _Mesh {
  _Mesh(this.points, this.normals, this.faces, this.mat, {this.nearer = 0});

  final List<_V> points;
  final List<_V> normals;
  final List<int> faces;
  final _Mat mat;

  /// Sorted as if this much closer to the camera: for parts lying on a bigger surface (the
  /// hive's door), whose faces would otherwise lose to the large faces of the wall they sit on.
  final double nearer;

  _Mesh moved(_T t) {
    final n = t.m.normals;
    return _Mesh([for (final p in points) t.apply(p)], [for (final v in normals) n.apply(v).unit], faces, mat, nearer: nearer);
  }

  _Mesh onTop(double by) => _Mesh(points, normals, faces, mat, nearer: by);
}

/// SphereGeometry, optionally a band of it from [theta0] to [theta1] (down from the +y pole).
_Mesh _sphere(_Mat mat, int across, int down, {double radius = 1, double theta0 = 0, double theta1 = math.pi}) {
  final points = <_V>[];
  final normals = <_V>[];
  for (var iy = 0; iy <= down; iy++) {
    final theta = theta0 + (theta1 - theta0) * iy / down;
    for (var ix = 0; ix <= across; ix++) {
      final phi = 2 * math.pi * ix / across;
      final n = _V(-math.cos(phi) * math.sin(theta), math.cos(theta), math.sin(phi) * math.sin(theta));
      normals.add(n);
      points.add(n * radius);
    }
  }
  final faces = <int>[];
  for (var iy = 0; iy < down; iy++) {
    for (var ix = 0; ix < across; ix++) {
      final a = iy * (across + 1) + ix + 1;
      final b = iy * (across + 1) + ix;
      final c = (iy + 1) * (across + 1) + ix;
      final d = (iy + 1) * (across + 1) + ix + 1;
      faces.addAll([a, b, d, b, c, d]);
    }
  }
  return _Mesh(points, normals, faces, mat);
}

/// CylinderGeometry along y (a cone when [top] is 0); [caps] closes its ends.
_Mesh _cylinder(_Mat mat, double top, double bottom, double height, int around, {bool caps = false}) {
  final points = <_V>[];
  final normals = <_V>[];
  final faces = <int>[];
  final slope = (bottom - top) / height;
  for (var row = 0; row <= 1; row++) {
    final r = row == 0 ? top : bottom;
    final y = row == 0 ? height / 2 : -height / 2;
    for (var i = 0; i <= around; i++) {
      final theta = 2 * math.pi * i / around;
      points.add(_V(r * math.sin(theta), y, r * math.cos(theta)));
      normals.add(_V(math.sin(theta), slope, math.cos(theta)).unit);
    }
  }
  for (var i = 0; i < around; i++) {
    final a = i, b = around + 1 + i, c = around + 2 + i, d = i + 1;
    faces.addAll([a, b, d, b, c, d]);
  }
  if (caps) {
    for (final (r, y, up) in [(top, height / 2, 1.0), (bottom, -height / 2, -1.0)]) {
      final center = points.length;
      points.add(_V(0, y, 0));
      normals.add(_V(0, up, 0));
      for (var i = 0; i <= around; i++) {
        final theta = 2 * math.pi * i / around;
        points.add(_V(r * math.sin(theta), y, r * math.cos(theta)));
        normals.add(_V(0, up, 0));
      }
      for (var i = 0; i < around; i++) {
        faces.addAll([center, center + 1 + i, center + 2 + i]);
      }
    }
  }
  return _Mesh(points, normals, faces, mat);
}

/// TorusGeometry in the xy plane, [arc] of the way round.
_Mesh _torus(_Mat mat, double radius, double tube, int radial, int tubular, double arc) {
  final points = <_V>[];
  final normals = <_V>[];
  for (var j = 0; j <= radial; j++) {
    final v = 2 * math.pi * j / radial;
    for (var i = 0; i <= tubular; i++) {
      final u = arc * i / tubular;
      final p = _V((radius + tube * math.cos(v)) * math.cos(u), (radius + tube * math.cos(v)) * math.sin(u), tube * math.sin(v));
      points.add(p);
      normals.add((p - _V(radius * math.cos(u), radius * math.sin(u), 0)).unit);
    }
  }
  final faces = <int>[];
  for (var j = 1; j <= radial; j++) {
    for (var i = 1; i <= tubular; i++) {
      final a = (tubular + 1) * j + i - 1;
      final b = (tubular + 1) * (j - 1) + i - 1;
      final c = (tubular + 1) * (j - 1) + i;
      final d = (tubular + 1) * j + i;
      faces.addAll([a, b, d, b, c, d]);
    }
  }
  return _Mesh(points, normals, faces, mat);
}

/// CircleGeometry: a flat disc facing +z.
_Mesh _disc(_Mat mat, int around, {double radius = 1}) {
  final points = <_V>[_V.zero];
  final normals = <_V>[const _V(0, 0, 1)];
  final faces = <int>[];
  for (var i = 0; i <= around; i++) {
    final theta = 2 * math.pi * i / around;
    points.add(_V(radius * math.cos(theta), radius * math.sin(theta), 0));
    normals.add(const _V(0, 0, 1));
  }
  for (var i = 1; i <= around; i++) {
    faces.addAll([i, i + 1, 0]);
  }
  return _Mesh(points, normals, faces, mat);
}

/// LatheGeometry: [profile] (radius, height) turned round the y axis.
_Mesh _lathe(_Mat mat, List<(double, double)> profile, int around) {
  final points = <_V>[];
  final normals = <_V>[];
  final n = profile.length;
  for (var i = 0; i <= around; i++) {
    final phi = 2 * math.pi * i / around;
    final s = math.sin(phi), c = math.cos(phi);
    for (var j = 0; j < n; j++) {
      final (r, y) = profile[j];
      points.add(_V(r * s, y, r * c));
      final (r0, y0) = profile[math.max(0, j - 1)];
      final (r1, y1) = profile[math.min(n - 1, j + 1)];
      final out = _V(y1 - y0, -(r1 - r0), 0).unit;
      normals.add(_V(out.x * s, out.y, out.x * c));
    }
  }
  final faces = <int>[];
  for (var i = 0; i < around; i++) {
    for (var j = 0; j < n - 1; j++) {
      final a = i * n + j;
      final b = a + n;
      faces.addAll([a, b, a + 1, b, b + 1, a + 1]);
    }
  }
  return _Mesh(points, normals, faces, mat);
}

// ---------------------------------------------------------------------------------------------
// Light, camera and drawing

double _toLinear(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
double _toSrgb(double c) => c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;

_V _linear(Color c) => _V(_toLinear(c.r), _toLinear(c.g), _toLinear(c.b));

int _argb(_V linear, double opacity) {
  int ch(double v) => (_toSrgb(v.clamp(0.0, 1.0)) * 255).round();
  return ((opacity * 255).round() << 24) | (ch(linear.x) << 16) | (ch(linear.y) << 8) | ch(linear.z);
}

class _Dir {
  _Dir(_V from, Color color, this.intensity) : dir = from.unit, color = _linear(color);
  final _V dir;
  final _V color;
  final double intensity;
}

class _Point {
  _Point(this.at, Color color, this.intensity, this.distance) : color = _linear(color);
  final _V at;
  final _V color;
  final double intensity;
  final double distance;
}

class _Lights {
  _Lights({required Color sky, required Color ground, required this.hemi, required this.dirs, this.point})
    : sky = _linear(sky),
      ground = _linear(ground);
  final _V sky;
  final _V ground;
  final double hemi;
  final List<_Dir> dirs;
  final _Point? point;
}

class _Camera {
  _Camera.ortho(this.eye, _V target, {required this.left, required this.right, required this.top, required this.bottom}) : fov = 0 {
    _aim(target);
  }

  _Camera.perspective(this.eye, _V target, {required double fovDeg}) : fov = fovDeg * math.pi / 180, left = 0, right = 0, top = 0, bottom = 0 {
    _aim(target);
  }

  final _V eye;
  final double fov;
  final double left;
  final double right;
  final double top;
  final double bottom;
  late final _V forward;
  late final _V side;
  late final _V up;

  void _aim(_V target) {
    forward = (target - eye).unit;
    side = forward.cross(const _V(0, 1, 0)).unit;
    up = side.cross(forward);
  }
}

/// Lights, projects, sorts and draws meshes. Keeps its buffers from frame to frame.
class _Scene3D {
  Float32List _xy = Float32List(0);
  Int32List _colors = Int32List(0);
  Float64List _depth = Float64List(0);
  Float64List _normals = Float64List(0);
  Float64List _faceDepth = Float64List(0);

  void draw(Canvas canvas, Size size, _Camera cam, _Lights lights, List<(_Mesh, _T)> items, {required double dpr}) {
    var count = 0;
    var faceCount = 0;
    for (final (mesh, _) in items) {
      count += mesh.points.length;
      faceCount += mesh.faces.length ~/ 3;
    }
    if (_xy.length < count * 2) {
      _xy = Float32List(count * 2);
      _colors = Int32List(count);
      _depth = Float64List(count);
      _normals = Float64List(count * 3);
    }
    if (_faceDepth.length < faceCount) _faceDepth = Float64List(faceCount);

    final w = size.width, h = size.height;
    final perspective = cam.fov > 0;
    final tanHalf = perspective ? math.tan(cam.fov / 2) : 0.0;
    final aspect = w / h;
    var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;

    final faces = <int>[];
    final faceIndex = <int>[];
    var base = 0;
    for (final (mesh, place) in items) {
      final m = place.m;
      final nm = m.normals;
      final mat = mesh.mat;
      for (var k = 0; k < mesh.points.length; k++) {
        final p = place.apply(mesh.points[k]);
        final n = nm.apply(mesh.normals[k]).unit;
        final rel = p - cam.eye;
        final z = rel.dot(cam.forward);
        final x = rel.dot(cam.side);
        final y = rel.dot(cam.up);
        double sx, sy;
        if (perspective) {
          final zz = math.max(z, 1e-3);
          sx = (x / (zz * tanHalf * aspect) + 1) / 2 * w;
          sy = (1 - y / (zz * tanHalf)) / 2 * h;
        } else {
          sx = (x - cam.left) / (cam.right - cam.left) * w;
          sy = (cam.top - y) / (cam.top - cam.bottom) * h;
        }
        final v = base + k;
        _xy[v * 2] = sx;
        _xy[v * 2 + 1] = sy;
        _depth[v] = z;
        _normals[v * 3] = n.x;
        _normals[v * 3 + 1] = n.y;
        _normals[v * 3 + 2] = n.z;
        final toEye = perspective ? (cam.eye - p).unit : cam.forward * -1;
        _colors[v] = mat.basic ? mat.flat : _shade(mat, p, n, toEye, lights);
        if (sx < minX) minX = sx;
        if (sx > maxX) maxX = sx;
        if (sy < minY) minY = sy;
        if (sy > maxY) maxY = sy;
      }
      final f = mesh.faces;
      for (var i = 0; i < f.length; i += 3) {
        final a = base + f[i], b = base + f[i + 1], c = base + f[i + 2];
        if (!mat.twoSided) {
          // Faces turned away from the camera are hidden behind the front ones.
          final nx = _normals[a * 3] + _normals[b * 3] + _normals[c * 3];
          final ny = _normals[a * 3 + 1] + _normals[b * 3 + 1] + _normals[c * 3 + 1];
          final nz = _normals[a * 3 + 2] + _normals[b * 3 + 2] + _normals[c * 3 + 2];
          double facing;
          if (perspective) {
            final p = mesh.points;
            final centre = place.apply((p[f[i]] + p[f[i + 1]] + p[f[i + 2]]) * (1 / 3));
            final toEye = cam.eye - centre;
            facing = nx * toEye.x + ny * toEye.y + nz * toEye.z;
          } else {
            facing = -(nx * cam.forward.x + ny * cam.forward.y + nz * cam.forward.z);
          }
          if (facing < 0) continue;
        }
        _faceDepth[faceIndex.length] = (_depth[a] + _depth[b] + _depth[c]) / 3 - mesh.nearer;
        faceIndex.add(faceIndex.length);
        faces.addAll([a, b, c]);
      }
      base += mesh.points.length;
    }
    if (faceIndex.isEmpty || maxX < 0 || maxY < 0 || minX > w || minY > h) return;

    // Far faces first.
    faceIndex.sort((p, q) => _faceDepth[q].compareTo(_faceDepth[p]));
    final indices = Uint16List(faceIndex.length * 3);
    for (var i = 0; i < faceIndex.length; i++) {
      final from = faceIndex[i] * 3;
      indices[i * 3] = faces[from];
      indices[i * 3 + 1] = faces[from + 1];
      indices[i * 3 + 2] = faces[from + 2];
    }
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_xy, 0, count * 2),
      colors: Int32List.sublistView(_colors, 0, count),
      indices: indices,
    );

    // Triangles have hard edges: on low-density screens, draw at twice the size and shrink.
    if (dpr >= 2) {
      canvas.drawVertices(vertices, BlendMode.modulate, Paint()..color = const Color(0xFFFFFFFF));
    } else {
      final bounds = Rect.fromLTRB(minX - 2, minY - 2, maxX + 2, maxY + 2).intersect(Offset.zero & size);
      if (bounds.isEmpty) {
        vertices.dispose();
        return;
      }
      final k = (2 * dpr).ceilToDouble();
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..scale(k)
        ..translate(-bounds.left, -bounds.top)
        ..drawVertices(vertices, BlendMode.modulate, Paint()..color = const Color(0xFFFFFFFF));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(math.max(1, (bounds.width * k).ceil()), math.max(1, (bounds.height * k).ceil()));
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, bounds.width * k, bounds.height * k),
        bounds,
        Paint()..filterQuality = FilterQuality.medium,
      );
      image.dispose();
      picture.dispose();
    }
    vertices.dispose();
  }

  /// three.js physical lighting, roughly: a hemisphere light, directional lights and a point
  /// light; Lambert diffuse, a widened GGX-like highlight, the clear coat and the sheen.
  static int _shade(_Mat m, _V p, _V normal, _V toEye, _Lights l) {
    var n = normal;
    if (m.twoSided && n.dot(toEye) < 0) n = n * -1;
    final up = 0.5 * n.y + 0.5;
    var dr = (l.ground.x + (l.sky.x - l.ground.x) * up) * l.hemi;
    var dg = (l.ground.y + (l.sky.y - l.ground.y) * up) * l.hemi;
    var db = (l.ground.z + (l.sky.z - l.ground.z) * up) * l.hemi;
    var sr = 0.0, sg = 0.0, sb = 0.0;

    void light(_V dir, _V color, double intensity) {
      final ndl = n.dot(dir);
      if (ndl <= 0) return;
      final k = intensity * ndl;
      dr += color.x * k;
      dg += color.y * k;
      db += color.z * k;
      final half = (dir + toEye).unit;
      final ndh = math.max(0.0, n.dot(half));
      final s = (m.spec * math.pow(ndh, m.shine) + m.coat * math.pow(ndh, 64)) * k;
      sr += color.x * s;
      sg += color.y * s;
      sb += color.z * s;
    }

    for (final d in l.dirs) {
      light(d.dir, d.color, d.intensity);
    }
    final point = l.point;
    if (point != null) {
      final to = point.at - p;
      final dist = to.length;
      final fade = math.pow((1 - math.pow(dist / point.distance, 4)).clamp(0.0, 1.0), 2) / math.max(dist * dist, 0.01);
      if (fade > 0) light(to * (1 / dist), point.color, point.intensity * fade);
    }

    const k = 1 / math.pi;
    var r = m.albedo.x * dr * k + sr + m.glow.x;
    var g = m.albedo.y * dg * k + sg + m.glow.y;
    var b = m.albedo.z * db * k + sb + m.glow.z;
    if (m.sheen > 0) {
      final rim = math.pow(1 - math.max(0.0, n.dot(toEye)), 2) * m.sheen * 0.35;
      r += m.sheenTint.x * rim;
      g += m.sheenTint.y * rim;
      b += m.sheenTint.z * rim;
    }
    return _argb(_V(r, g, b), m.opacity);
  }
}
