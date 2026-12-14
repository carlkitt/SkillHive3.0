import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/session.dart';
import '../../data/feed.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_look.dart';
import '../profile/missions.dart';
import 'feed.dart';
import 'home_frame.dart';
import 'home_sections.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

/// Home, laid out as the Home design: under the honey bar, the welcome card, the streak and
/// missions, the hives and the Queen bees, then "Fresh from the hive", whose All | Your swarm
/// switch sticks to the top while the feed scrolls. When the window leaves room, the missions,
/// the Queen bees and Your swarm move to a column on the right.
class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _scroll = ScrollController();
  final _introKey = GlobalKey();
  FeedTab _tab = FeedTab.all;

  /// The right-hand column, and the narrowest content area that has one.
  static const _asideWidth = 320.0;
  static const _asideGap = 24.0;
  static const _asideFrom = 960.0;

  /// The feed column is never wider than this.
  static const _mainMax = 800.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(categoriesProvider);
    ref.invalidate(featuredTutorsProvider);
    if (ref.read(meProvider) != null) {
      ref.invalidate(missionsProvider);
      ref.invalidate(followingProvider);
      ref.invalidate(conversationsProvider);
    }
    await ref.read(feedProvider(_tab).notifier).refresh();
  }

  /// Where the feed's header starts to stick: everything above it is one box.
  double? get _feedTop {
    final box = _introKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size.height : null;
  }

  /// "Browse sessions": down to the feed.
  void _browse() {
    final top = _feedTop;
    if (top == null || !_scroll.hasClients) return;
    final to = math.min(top, _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(to);
    } else {
      unawaited(_scroll.animateTo(to, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic));
    }
  }

  /// "New posts": back to the start of the feed, then the newest.
  Future<void> _showNew() async {
    final top = _feedTop;
    if (_scroll.hasClients && top != null && _scroll.offset > top) _scroll.jumpTo(top);
    await ref.read(feedProvider(_tab).notifier).refresh();
  }

  void _setTab(FeedTab tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    // The switch stays where it is; the other list starts just under it.
    final top = _feedTop;
    if (_scroll.hasClients && top != null && _scroll.offset > top) _scroll.jumpTo(top);
  }

  @override
  Widget build(BuildContext context) {
    final phone = !isWide(context);
    return HomeFrame(
      body: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          if (phone) return _oneColumn(side: math.max(16.0, (width - 640) / 2), wide: false);
          if (width < _asideFrom) return _oneColumn(side: math.max(28.0, (width - 720) / 2), wide: true);
          return _twoColumns(width);
        },
      ),
    );
  }

  /// Phones and narrower windows: one column, the streak, missions and Queen bees in it. On
  /// phones a tutor gets to Your hive from the welcome card.
  Widget _oneColumn({required double side, required bool wide}) {
    final me = ref.watch(meProvider);
    final tutor = me?.isTutor == true;
    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: HomeFrame.topGap(context)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: Entrance(delay: const Duration(milliseconds: 80), child: WelcomeCard(wide: wide, onBrowse: _browse)),
        ),
        if (me != null)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 22, side, 0),
            child: const Entrance(delay: Duration(milliseconds: 160), child: StreakMissionsRow()),
          ),
        const SizedBox(height: 22),
        Entrance(
          delay: const Duration(milliseconds: 240),
          child: wide
              ? Padding(padding: EdgeInsets.symmetric(horizontal: side), child: _hives(tutor: tutor))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      child: SectionHeading(
                        'Pick a hive',
                        icon: Icons.hive_outlined,
                        size: 16,
                        trailing: HiveLink('See all', onTap: () => showAllHives(context)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    HiveTiles(side: side),
                  ],
                ),
        ),
        Entrance(delay: const Duration(milliseconds: 320), child: QueenBeesRow(side: side, top: 22)),
        const SizedBox(height: 12),
      ],
    );
    // On phones the posts sit a little wider than the headings, as in the design.
    return _scroller(intro: intro, left: side, right: side, wide: wide, feedInset: wide ? 0 : 4);
  }

  /// Wide windows: the feed column, with the streak, the missions, Queen bees and Your swarm
  /// beside it.
  Widget _twoColumns(double width) {
    final me = ref.watch(meProvider);
    final main = math.min(_mainMax, width - 56 - _asideGap - _asideWidth);
    final side = math.max(28.0, (width - main - _asideGap - _asideWidth) / 2);
    final gap = HomeFrame.topGap(context);
    final intro = Padding(
      padding: EdgeInsets.only(left: side),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: gap),
          Entrance(delay: const Duration(milliseconds: 80), child: WelcomeCard(wide: true, onBrowse: _browse)),
          const SizedBox(height: 22),
          Entrance(delay: const Duration(milliseconds: 200), child: _hives(tutor: me?.isTutor == true)),
          const SizedBox(height: 12),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The column starts at the left edge, so the wheel scrolls it from the margin too.
        SizedBox(width: side + main, child: _scroller(intro: intro, left: side, right: 0, wide: true)),
        const SizedBox(width: _asideGap),
        SizedBox(
          width: _asideWidth,
          child: ListView(
            key: const ValueKey('home-aside'),
            primary: false,
            padding: EdgeInsets.only(top: gap, bottom: 24),
            children: [
              if (me != null) ...[
                const Entrance(delay: Duration(milliseconds: 150), child: StreakAside()),
                const Entrance(delay: Duration(milliseconds: 200), child: MissionsPanel()),
                const SizedBox(height: 18),
              ],
              const Entrance(delay: Duration(milliseconds: 250), child: QueenBeesAside()),
              if (me != null) ...[
                const SizedBox(height: 18),
                const Entrance(delay: Duration(milliseconds: 350), child: SwarmCard()),
              ],
            ],
          ),
        ),
        SizedBox(width: side),
      ],
    );
  }

  /// "Pick a hive" over the hives as hexagons; tutors also get Learn | Your hive on the same line.
  Widget _hives({required bool tutor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading('Pick a hive', icon: Icons.hive_outlined, trailing: tutor ? const LearnHiveToggle(hive: false) : null),
        const SizedBox(height: 12),
        const HiveGrid(),
      ],
    );
  }

  /// The scrolling column: [intro], then the posts under their sticky header.
  Widget _scroller({required Widget intro, required double left, required double right, required bool wide, double feedInset = 0}) {
    final newPosts = ref.watch(feedProvider(_tab).select((s) => s.newPosts));
    return Stack(
      children: [
        Positioned.fill(
          child: RefreshIndicator(
            color: HiveLook.propolis,
            backgroundColor: HiveLook.honey,
            onRefresh: _refresh,
            child: CustomScrollView(
              key: const ValueKey('home-scroll'),
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(child: KeyedSubtree(key: _introKey, child: intro)),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: FeedHeader(tab: _tab, onChanged: _setTab, left: left, right: right, wide: wide),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(left - feedInset, 8, right - feedInset, 24),
                  sliver: FeedSliver(key: ValueKey('feed-${_tab.name}'), tab: _tab),
                ),
              ],
            ),
          ),
        ),
        if (newPosts)
          Positioned(top: 76, left: left, right: right, child: Center(child: NewPostsPill(onTap: _showNew))),
      ],
    );
  }
}
