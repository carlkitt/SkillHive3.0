import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/hive_colors.dart';

/// A pointy-top hexagon path that fits [size], with slightly rounded corners.
Path hexagonPath(Size size, {double cornerRadius = 0}) {
  final w = size.width;
  final h = size.height;
  final points = <Offset>[
    Offset(w / 2, 0),
    Offset(w, h * 0.25),
    Offset(w, h * 0.75),
    Offset(w / 2, h),
    Offset(0, h * 0.75),
    Offset(0, h * 0.25),
  ];
  if (cornerRadius <= 0) return Path()..addPolygon(points, true);

  final path = Path();
  for (var i = 0; i < points.length; i++) {
    final prev = points[(i - 1 + points.length) % points.length];
    final curr = points[i];
    final next = points[(i + 1) % points.length];
    final toPrev = _towards(curr, prev, cornerRadius);
    final toNext = _towards(curr, next, cornerRadius);
    if (i == 0) {
      path.moveTo(toPrev.dx, toPrev.dy);
    } else {
      path.lineTo(toPrev.dx, toPrev.dy);
    }
    path.quadraticBezierTo(curr.dx, curr.dy, toNext.dx, toNext.dy);
  }
  return path..close();
}

Offset _towards(Offset from, Offset to, double distance) {
  final d = to - from;
  final length = d.distance;
  if (length == 0) return from;
  final t = math.min(distance, length / 2) / length;
  return from + d * t;
}

class HexagonClipper extends CustomClipper<Path> {
  const HexagonClipper({this.cornerRadius = 4});

  final double cornerRadius;

  @override
  Path getClip(Size size) => hexagonPath(size, cornerRadius: cornerRadius);

  @override
  bool shouldReclip(HexagonClipper oldClipper) => oldClipper.cornerRadius != cornerRadius;
}

/// The hexagon avatar from the mockups: initials (or a photo) inside a hexagon, with the
/// border colour and badge the user equipped from the shop, and an optional online dot.
class HexAvatar extends StatelessWidget {
  const HexAvatar({
    super.key,
    required this.initials,
    this.color = HiveColors.lavender,
    this.size = 48,
    this.borderColor = HiveColors.honey,
    this.image,
    this.showBadge = false,
    this.online = false,
    this.semanticLabel,
  });

  final String initials;
  final Color color;
  final double size;

  /// The equipped border; null means no border.
  final Color? borderColor;
  final ImageProvider? image;
  final bool showBadge;
  final bool online;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final height = size * 1.1;
    final border = borderColor == null ? 0.0 : math.max(2.0, size * 0.06);
    final inner = ClipPath(
      clipper: const HexagonClipper(),
      child: Container(
        width: size - border * 2,
        height: height - border * 2,
        decoration: BoxDecoration(
          color: color,
          image: image == null ? null : DecorationImage(image: image!, fit: BoxFit.cover),
        ),
        alignment: Alignment.center,
        child: image == null
            ? Text(
                initials.toUpperCase(),
                maxLines: 1,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: HiveColors.white,
                  fontSize: size * 0.32,
                  fontWeight: FontWeight.w800,
                ),
              )
            : null,
      ),
    );

    // Screen readers hear the person's name once, not the initials too.
    return Semantics(
      label: semanticLabel ?? initials,
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (borderColor != null)
              ClipPath(
                clipper: const HexagonClipper(cornerRadius: 5),
                child: ColoredBox(color: borderColor!, child: SizedBox(width: size, height: height)),
              ),
            inner,
            if (showBadge)
              Positioned(
                right: -size * 0.04,
                bottom: 0,
                child: _Dot(size: size * 0.34, color: HiveColors.pollen, child: Icon(Icons.star_rounded, size: size * 0.24, color: HiveColors.propolis)),
              ),
            if (online)
              Positioned(
                right: 0,
                bottom: size * 0.04,
                child: _Dot(size: size * 0.26, color: HiveColors.leaf),
              ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.size, required this.color, this.child});

  final double size;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}
