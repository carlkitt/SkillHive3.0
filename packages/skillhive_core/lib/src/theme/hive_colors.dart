import 'package:flutter/widgets.dart';

/// SkillHive 2.0 colour tokens (proposal page 11).
///
/// Honey is also the name of the money, so its colour always means value.
/// GCash blue appears only on the top-up button.
abstract final class HiveColors {
  /// Main buttons, active tab, rewards, Honey amounts.
  static const honey = Color(0xFFF7A21B);

  /// Text, dark headers, sidebar.
  static const propolis = Color(0xFF22180F);

  /// Links, chips, tutor info.
  static const lavender = Color(0xFF6E5BD8);

  /// Badges, highlights.
  static const pollen = Color(0xFFFFE07A);

  /// App background.
  static const cloud = Color(0xFFF4F4F8);

  /// Only the "Pay ₱… with GCash" top-up button.
  static const gcashBlue = Color(0xFF0A6CFF);

  // Supporting colours seen in the mockups.
  static const white = Color(0xFFFFFFFF);
  static const leaf = Color(0xFF2E9E62); // Go live, Honey added, seats left
  static const ember = Color(0xFFE5484D); // live badge, unread count, reject
  static const honeySoft = Color(0xFFFFF3DC); // selected pack, balance strip
  static const lavenderSoft = Color(0xFFEEEBFB); // info strips, chips
  static const line = Color(0xFFE4E4EC); // borders, dividers
  static const muted = Color(0xFF6F6A75); // secondary text on light (≥ 4.5:1 on white)

  // Dark mode surfaces derived from Propolis.
  static const nightSurface = Color(0xFF1C140C);
  static const nightCard = Color(0xFF2A2017);
  static const nightLine = Color(0xFF3A2E23);
  static const nightMuted = Color(0xFFB9B2AA);
}
