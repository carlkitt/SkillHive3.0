import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_look.dart';
import '../home/home_frame.dart';
import 'missions.dart';
import 'profile_parts.dart';

/// Profile (the Profile design): you on a dark card, your level on a honey bar with your points
/// and sessions, the way to the wallet, bookings, following, shop, inventory and Your hive (or
/// Become a tutor), your referral code, and the missions with Claim.
///
/// Phones get a honey title bar with Back, your Honey and Settings. Wide windows keep Home's
/// honey bar, with the missions in a column beside the page once there is room for it.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  static const _asideWidth = 380.0;
  static const _asideGap = 24.0;

  /// The page column beside the missions: the design's 1,120 px less the side column.
  static const _mainMax = 716.0;

  /// From here the missions get their own column.
  static const _asideFrom = 1000.0;

  Future<void> _photo(BuildContext context, WidgetRef ref) async {
    try {
      final picked = await ref.read(imagesProvider).pick();
      if (picked == null) return;
      final res = await ref.read(apiProvider).upload('/me/avatar', fileField: 'avatar', fileBytes: picked.bytes, filename: picked.name);
      final me = Me.fromJson(res.obj('user'));
      ref.read(sessionProvider.notifier).setMe(me);
      if (context.mounted) showMessage(context, 'Profile photo updated.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _refresh(WidgetRef ref) async {
    await ref.read(sessionProvider.notifier).refreshMe();
    ref.invalidate(missionsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null) return const SizedBox.shrink();
    final overview = ref.watch(missionsProvider).value;
    // This week's Refer a friend, while a referral would still count for it.
    final refer = overview?.missions.where((m) => m.event == 'friend_referred' && !m.completed).firstOrNull;
    final parts = _Parts(
      context: context,
      me: me,
      progress: overview?.progress,
      referralReward: refer?.rewardPoints,
      onPhoto: () => _photo(context, ref),
    );

    return HomeFrame(
      phoneHeader: HoneyPageBar(
        title: 'Profile',
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(me.isTutor ? '/hive' : '/home');
          }
        },
        actions: [
          const HoneyBalance(height: 34),
          const SizedBox(width: 8),
          HoneyBarButton(tooltip: 'Settings', icon: Icons.settings_outlined, solid: true, onPressed: () => context.push('/settings')),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          if (!isWide(context)) return _onPhone(context, ref, parts, width);
          if (width < _asideFrom) return _oneColumn(context, ref, parts, width);
          return _twoColumns(context, ref, parts, width);
        },
      ),
    );
  }

  /// Phones: one column under the honey, as the phone design stacks it.
  Widget _onPhone(BuildContext context, WidgetRef ref, _Parts parts, double width) {
    final side = math.max(14.0, (width - 640) / 2);
    final referral = parts.referral(wide: false);
    return _scroller(
      ref,
      padding: EdgeInsets.fromLTRB(side, HomeFrame.topGap(context) + 4, side, 24),
      gap: 16,
      blocks: [
        Entrance(delay: const Duration(milliseconds: 100), child: parts.hero(wide: false)),
        Entrance(delay: const Duration(milliseconds: 200), child: parts.level(wide: false)),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: Entrance(delay: const Duration(milliseconds: 300), child: parts.wallet(wide: false))),
              const SizedBox(width: 10),
              Expanded(child: Entrance(delay: const Duration(milliseconds: 340), child: parts.hive(wide: false))),
            ],
          ),
        ),
        Entrance(delay: const Duration(milliseconds: 380), child: ProfileMenu(items: parts.menu())),
        if (referral != null) Entrance(delay: const Duration(milliseconds: 420), child: referral),
        const Entrance(delay: Duration(milliseconds: 460), child: MissionsList()),
      ],
    );
  }

  /// Wide windows without room beside the page: the missions come last.
  Widget _oneColumn(BuildContext context, WidgetRef ref, _Parts parts, double width) {
    final side = math.max(28.0, (width - 760) / 2);
    return _scroller(
      ref,
      padding: EdgeInsets.fromLTRB(side, HomeFrame.topGap(context) + 10, side, 40),
      gap: 18,
      blocks: [
        ..._mainBlocks(parts, columns: width - 2 * side >= 600 ? 3 : 2),
        const Entrance(delay: Duration(milliseconds: 650), child: MissionsList(wide: true)),
      ],
    );
  }

  /// Wide windows: the page, and the missions in their own column beside it.
  Widget _twoColumns(BuildContext context, WidgetRef ref, _Parts parts, double width) {
    final main = math.min(_mainMax, width - 64 - _asideGap - _asideWidth);
    final side = math.max(32.0, (width - main - _asideGap - _asideWidth) / 2);
    final top = HomeFrame.topGap(context) + 10;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The column starts at the left edge, so the wheel scrolls it from the margin too.
        SizedBox(
          width: side + main,
          child: _scroller(ref, padding: EdgeInsets.fromLTRB(side, top, 0, 40), gap: 18, blocks: _mainBlocks(parts, columns: 3)),
        ),
        const SizedBox(width: _asideGap),
        SizedBox(
          width: _asideWidth,
          child: ListView(
            key: const ValueKey('profile-aside'),
            primary: false,
            padding: EdgeInsets.only(top: top, bottom: 40),
            children: const [Entrance(delay: Duration(milliseconds: 250), child: MissionsList(wide: true))],
          ),
        ),
        SizedBox(width: side),
      ],
    );
  }

  /// The desktop design's page column: you, your level, the places as tiles, your code.
  List<Widget> _mainBlocks(_Parts parts, {required int columns}) {
    final tiles = parts.tiles();
    final referral = parts.referral(wide: true);
    return [
      Entrance(delay: const Duration(milliseconds: 100), child: parts.hero(wide: true)),
      Entrance(delay: const Duration(milliseconds: 200), child: parts.level(wide: true)),
      ProfilePlaceGrid(
        columns: columns,
        children: [
          for (var i = 0; i < tiles.length; i++) Entrance(delay: Duration(milliseconds: 300 + 50 * i), child: tiles[i]),
        ],
      ),
      if (referral != null) Entrance(delay: const Duration(milliseconds: 600), child: referral),
    ];
  }

  Widget _scroller(WidgetRef ref, {required EdgeInsets padding, required double gap, required List<Widget> blocks}) {
    return RefreshIndicator(
      color: HiveLook.propolis,
      backgroundColor: HiveLook.honey,
      onRefresh: () => _refresh(ref),
      child: ListView(
        key: const ValueKey('profile-scroll'),
        padding: padding,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            blocks[i],
          ],
        ],
      ),
    );
  }
}

/// Profile's pieces for one person, in either design.
class _Parts {
  const _Parts({required this.context, required this.me, required this.progress, required this.referralReward, required this.onPhoto});

  final BuildContext context;
  final Me me;
  final LevelProgress? progress;
  final int? referralReward;
  final VoidCallback onPhoto;

  Widget hero({required bool wide}) =>
      ProfileHero(me: me, wide: wide, onPhoto: onPhoto, onSettings: wide ? () => context.push('/settings') : null);

  Widget level({required bool wide}) => ProfileLevelCard(me: me, progress: progress, wide: wide);

  Widget? referral({required bool wide}) {
    final code = me.referralCode;
    return code == null ? null : ProfileReferral(code: code, wide: wide, rewardPoints: referralReward);
  }

  Widget wallet({required bool wide}) => ProfilePlaceTile(
    key: const ValueKey('profile-wallet'),
    title: 'Honey wallet',
    icon: Icons.account_balance_wallet_rounded,
    tone: PlaceTone.honey,
    honey: me.wallet.balance,
    wide: wide,
    onTap: () => context.go('/wallet'),
  );

  /// Your hive for tutors; for everyone else, Become a tutor and how their application stands.
  Widget hive({required bool wide}) {
    if (me.isTutor) {
      return ProfilePlaceTile(
        key: const ValueKey('profile-hive'),
        title: 'Your hive',
        subtitle: 'Sessions, slots, earnings and cash-outs',
        icon: Icons.hive_rounded,
        tone: PlaceTone.dark,
        wide: wide,
        onTap: () => context.go('/hive'),
      );
    }
    final application = me.tutorApplication;
    return ProfilePlaceTile(
      key: const ValueKey('profile-apply-tutor'),
      title: 'Become a tutor',
      subtitle: switch (application?.status) {
        'pending' => 'Application sent ${HiveFormat.date(application?.submittedAt)}; waiting for review',
        'rejected' => 'Not approved${application?.note != null ? ': ${application!.note}' : ''}. You can apply again.',
        _ => 'Teach what you know and earn Honey',
      },
      icon: Icons.school_rounded,
      tone: PlaceTone.dark,
      wide: wide,
      onTap: application?.status == 'pending' ? null : () => context.push('/apply-tutor'),
    );
  }

  /// The places other than the wallet and the hive: (key, title, phone line, desktop line, icon,
  /// tint, open).
  List<(String, String, String?, String, IconData, PlaceTint, VoidCallback)> _places() => [
    ('profile-bookings', 'My bookings', null, 'Upcoming and past sessions', Icons.event_outlined, PlaceTint.honey, () => context.go('/bookings')),
    (
      'profile-following',
      'Following',
      'Tutors you follow, and their notifications',
      'Tutors you follow, and their notifications',
      Icons.group_outlined,
      PlaceTint.lavender,
      () => context.push('/profile/following'),
    ),
    (
      'profile-shop',
      'Shop',
      'Borders, badges and vouchers for points',
      'Borders, badges and vouchers for points',
      Icons.storefront_outlined,
      PlaceTint.rose,
      () => context.push('/shop'),
    ),
    ('profile-inventory', 'Inventory', null, 'Items you own and have equipped', Icons.inventory_2_outlined, PlaceTint.mint, () => context.push('/inventory')),
  ];

  /// Phones: the places as rows in one card.
  List<ProfileMenuItem> menu() => [
    for (final (key, title, line, _, icon, tint, open) in _places())
      ProfileMenuItem(key: ValueKey(key), title: title, subtitle: line, icon: icon, tint: tint, onTap: open),
  ];

  /// Wide windows: every place as a tile, the wallet first and the hive last.
  List<Widget> tiles() => [
    wallet(wide: true),
    for (final (key, title, _, line, icon, tint, open) in _places())
      ProfilePlaceTile(key: ValueKey(key), title: title, subtitle: line, icon: icon, tone: PlaceTone.plain, tint: tint, wide: true, onTap: open),
    hive(wide: true),
  ];
}
