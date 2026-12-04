import 'package:flutter/widgets.dart';

/// Brand images carried over from SkillHive v1.
abstract final class HiveBrand {
  static const _package = 'skillhive_core';

  /// The hexagon mark: hands holding a light bulb among bees.
  static Image logoMark({double size = 64}) =>
      Image.asset('assets/images/logo_hex.png', package: _package, width: size, height: size, semanticLabel: 'SkillHive');

  /// The full logo with the "SkillHive" wordmark.
  static Image logoFull({double width = 200}) =>
      Image.asset('assets/images/logo_full.png', package: _package, width: width, semanticLabel: 'SkillHive');
}
