import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/feed.dart';
import '../../data/providers.dart';
import '../../models/feed.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/follow_button.dart';
import '../../widgets/hive_glow.dart';
import '../../widgets/hive_look.dart';
import '../../widgets/pictures.dart';
import '../../widgets/reactions.dart';
import '../booking/session_screen.dart';

/// The feed on Home (FEED_PLAN §3, drawn as the Home design's "Fresh from the hive"): sessions
/// as posts, newest first, in two tabs.

// ---------------------------------------------------------------------------------------------
// Tabs

/// "Fresh from the hive" with All | Your swarm, sticking to the top while the feed scrolls.
class FeedHeader extends SliverPersistentHeaderDelegate {
  const FeedHeader({required this.tab, required this.onChanged, required this.left, required this.right, required this.wide});

  final FeedTab tab;
  final ValueChanged<FeedTab> onChanged;

  /// The feed column's margins.
  final double left;
  final double right;
  final bool wide;

  double get _height => wide ? 60 : 64;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final look = HiveLook.of(context);
    final stuck = overlapsContent || shrinkOffset > 0;
    // The header must fill its whole extent, or the sliver's geometry is invalid.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.page,
        boxShadow: stuck ? [BoxShadow(color: HiveLook.propolis.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 4))] : null,
      ),
      child: SizedBox.expand(
        child: Padding(
          padding: EdgeInsets.fromLTRB(left, 10, right, 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Fresh from the hive', maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveTitle(wide ? 17 : 16, color: look.ink)),
                ),
              ),
              const SizedBox(width: 10),
              HiveToggle<FeedTab>(
                value: tab,
                tall: !wide,
                onChanged: onChanged,
                options: [
                  HiveToggleOption(FeedTab.all, 'All', icon: wide ? Icons.dynamic_feed_rounded : null, key: const ValueKey('feed-tab-all')),
                  HiveToggleOption(
                    FeedTab.following,
                    wide ? 'Your swarm' : 'Swarm',
                    icon: wide ? Icons.group_outlined : null,
                    key: const ValueKey('feed-tab-following'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(FeedHeader old) => old.tab != tab || old.left != left || old.right != right || old.wide != wide;
}

/// "New posts ↑": a followed tutor posted while Home was open.
class NewPostsPill extends StatelessWidget {
  const NewPostsPill({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const ValueKey('feed-new-posts'),
      style: FilledButton.styleFrom(
        backgroundColor: HiveLook.propolis,
        foregroundColor: HiveLook.honeyBright,
        shape: const StadiumBorder(),
        elevation: 3,
        textStyle: hiveText(13, weight: FontWeight.w700),
      ),
      onPressed: onTap,
      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
      label: const Text('New posts'),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The list

/// The posts of one tab as a sliver; the next page loads as its end comes into view.
class FeedSliver extends ConsumerWidget {
  const FeedSliver({super.key, required this.tab});

  final FeedTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(sessionProvider.select((s) => s.signedIn));
    if (tab == FeedTab.following && !signedIn) {
      return SliverToBoxAdapter(
        child: EmptyView(
          icon: Icons.group_outlined,
          title: 'Follow tutors to hear when they post',
          body: 'Log in, then follow tutors from their sessions or profile.',
          action: FilledButton(onPressed: () => ref.read(sessionProvider.notifier).showLogin(), child: const Text('Log in')),
        ),
      );
    }
    final state = ref.watch(feedProvider(tab));
    final controller = ref.read(feedProvider(tab).notifier);
    if (state.items.isEmpty) {
      final Widget child;
      if (state.error != null) {
        child = ErrorView(error: state.error!, onRetry: controller.refresh);
      } else if (state.loading) {
        child = const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
      } else if (tab == FeedTab.following) {
        child = const _NoFollows();
      } else {
        child = const EmptyView(icon: Icons.dynamic_feed_rounded, title: 'No sessions yet', body: 'New sessions show up here as tutors post them.');
      }
      return SliverToBoxAdapter(child: child);
    }
    final items = state.items;
    return SliverList.builder(
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == items.length) return _FeedEnd(state: state, onRetry: controller.retryMore);
        if (i >= items.length - 3 && state.hasMore && !state.loadingMore && state.moreError == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => controller.loadMore());
        }
        return FeedCard(key: ValueKey('feed-card-${items[i].id}'), item: items[i]);
      },
    );
  }
}

class _FeedEnd extends StatelessWidget {
  const _FeedEnd({required this.state, required this.onRetry});

  final FeedState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (state.moreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Text(errorText(state.moreError!), textAlign: TextAlign.center),
            TextButton(key: const ValueKey('feed-retry-more'), onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (state.hasMore || state.loadingMore) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final look = HiveLook.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
      child: Column(
        children: [
          const ExcludeSemantics(child: Bobbing(child: Icon(Icons.emoji_nature_rounded, size: 28, color: HiveLook.honeyDeep))),
          const SizedBox(height: 6),
          Text('You’re all caught up with the hive', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: look.muted)),
        ],
      ),
    );
  }
}

/// Your swarm, before following anyone: featured tutors to follow.
class _NoFollows extends ConsumerWidget {
  const _NoFollows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final featured = ref.watch(featuredTutorsProvider).value ?? const <TutorCard>[];
    final me = ref.watch(meProvider);
    final look = HiveLook.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EmptyView(
          icon: Icons.group_outlined,
          title: 'Follow tutors to see their sessions here',
          body: 'You’ll also be told when they post a new session or open new times.',
        ),
        for (final t in featured.where((t) => t.id != me?.id))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            // Its own Material, so the tap ripple shows on the card.
            child: ListTile(
              tileColor: look.card,
              shape: RoundedRectangleBorder(side: BorderSide(color: look.line), borderRadius: BorderRadius.circular(16)),
              onTap: () => context.push('/tutor/${t.id}'),
              leading: HexFace(id: t.id, initials: t.initials, name: t.fullName, avatarUrl: t.avatarUrl),
              title: Text(t.fullName, style: TextStyle(fontWeight: FontWeight.w600, color: look.ink)),
              subtitle: Text(
                [if (t.course != null) t.course!, '${HiveFormat.count(t.followerCount)} followers'].join(' · '),
                style: TextStyle(color: look.muted),
              ),
              trailing: FollowButton(tutorId: t.id, tutorName: t.fullName, following: false, compact: true),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// A post

class FeedCard extends ConsumerWidget {
  const FeedCard({super.key, required this.item});

  final FeedItem item;

  void _openSession(BuildContext context) => context.push('/session/${item.id}');

  Future<void> _book(BuildContext context, WidgetRef ref, Slot slot) async {
    if (!requireAccount(context, ref, 'Log in to book a session.')) return;
    await showCheckoutSheet(context, slot.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final own = me != null && me.id == item.tutor.id;
    final look = HiveLook.of(context);
    final wide = isWide(context);
    final s = item.session;
    final pad = wide ? 20.0 : 14.0;

    return _CardFrame(
      wide: wide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Cover(item: item, own: own, wide: wide, onOpenSession: () => _openSession(context)),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, wide ? 16 : 12, pad - 8, 0),
            child: _PostHeader(item: item, own: own, wide: wide),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, wide ? 12 : 10, pad, wide ? 14 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openSession(context),
                  child: Text(s.title, style: hiveTitle(wide ? 21 : 18, color: look.ink, height: 1.25)),
                ),
                if (item.description.isNotEmpty) ...[
                  SizedBox(height: wide ? 8 : 7),
                  InkWell(
                    onTap: item.descriptionTruncated ? () => _openSession(context) : null,
                    child: Text.rich(
                      TextSpan(
                        text: item.description,
                        children: [
                          if (item.descriptionTruncated) TextSpan(text: '… See more', style: TextStyle(fontWeight: FontWeight.w700, color: look.ink)),
                        ],
                      ),
                      style: TextStyle(fontSize: wide ? 14 : 13, color: look.inkSoft, height: wide ? 1.55 : 1.5),
                    ),
                  ),
                ],
                if (s.skills.isNotEmpty) ...[
                  SizedBox(height: wide ? 8 : 7),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final k in s.skills.take(6)) _Tag(k, wide: wide)]),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 12),
            child: _NextTime(item: item, own: own, wide: wide, onBook: (slot) => _book(context, ref, slot)),
          ),
          if (item.reactions.total > 0)
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 22 : 16, wide ? 10 : 8, wide ? 22 : 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ReactionSummaryRow(sessionId: item.id, summary: item.reactions, size: wide ? 20 : 18),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(wide ? 14 : 10, wide ? 10 : 8, wide ? 14 : 10, wide ? 14 : 10),
            child: Row(
              children: [
                Expanded(
                  child: ReactionButton(
                    key: ValueKey('react-${item.id}'),
                    summary: item.reactions,
                    enabled: !own,
                    block: true,
                    disabledReason: 'You can’t react to your own session',
                    onPick: (kind) => ref.read(socialActionsProvider).react(item.id, item.reactions, kind),
                  ),
                ),
                SizedBox(width: wide ? 8 : 6),
                Expanded(child: _CardAction(icon: Icons.star_outline_rounded, label: 'Reviews', wide: wide, onTap: () => _openSession(context))),
                SizedBox(width: wide ? 8 : 6),
                Expanded(
                  child: own
                      ? _CardAction(
                          icon: Icons.add_rounded,
                          label: 'Add times',
                          dashed: true,
                          wide: wide,
                          onTap: () => context.push('/hive/session/${item.id}/slots'),
                        )
                      : _BookButton(key: ValueKey('feed-book-${item.id}'), label: wide ? 'Book session' : 'Book', wide: wide, onTap: () => _openSession(context)),
                ),
              ],
            ),
          ),
          if (item.topReview != null)
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: look.lineSoft))),
              child: _ReviewPreview(item: item, review: item.topReview!, pad: pad, onSeeAll: () => _openSession(context)),
            ),
        ],
      ),
    );
  }
}

/// The card's frame: white and rounded over a soft honey shadow; on wide windows it rises a
/// little under the pointer.
class _CardFrame extends StatefulWidget {
  const _CardFrame({required this.wide, required this.child});

  final bool wide;
  final Widget child;

  @override
  State<_CardFrame> createState() => _CardFrameState();
}

class _CardFrameState extends State<_CardFrame> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final lift = _hover && widget.wide && !MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, lift ? -3 : 0, 0),
          decoration: BoxDecoration(
            color: look.card,
            borderRadius: BorderRadius.circular(widget.wide ? 26 : 24),
            border: look.dark ? Border.all(color: look.line) : null,
            boxShadow: look.dark
                ? null
                : [
                    const BoxShadow(color: Color(0x1FE8890C), offset: Offset(0, 1)),
                    BoxShadow(
                      color: const Color(0xFF8A5A10).withValues(alpha: lift ? 0.16 : (widget.wide ? 0.1 : 0.12)),
                      blurRadius: lift ? 40 : 28,
                      offset: Offset(0, lift ? 18 : 10),
                    ),
                  ],
          ),
          clipBehavior: Clip.antiAlias,
          child: widget.child,
        ),
      ),
    );
  }
}

/// White text that stays readable over a picture.
const _onPicture = [Shadow(color: Color(0x662A1E0E), blurRadius: 6)];

/// The top of a post: its first picture, or a cover in its hive's colours, with the hive and
/// the price above and the next time and the rating below. A tap opens the pictures (or the
/// session, when there are none).
class _Cover extends StatelessWidget {
  const _Cover({required this.item, required this.own, required this.wide, required this.onOpenSession});

  final FeedItem item;
  final bool own;
  final bool wide;
  final VoidCallback onOpenSession;

  @override
  Widget build(BuildContext context) {
    final s = item.session;
    final c = s.category;
    final tint = categoryTint(context, c.color);
    final pictures = item.images;
    final next = item.openSlots.firstOrNull;
    // Each topic has its own price: the card shows the cheapest, "from" it when they differ.
    final prices = {for (final t in item.openSlots) t.priceOr(s.priceHoney)};
    final rated = s.ratingCount > 0 && s.ratingAvg != null;
    final inset = wide ? 16.0 : 12.0;
    final reviews = rated
        ? '${s.ratingAvg!.toStringAsFixed(1)} (${s.ratingCount}${wide ? ' ${s.ratingCount == 1 ? 'review' : 'reviews'}' : ''})'
        : 'No reviews yet';
    return LayoutBuilder(
      builder: (context, box) {
        final height = wide ? (box.maxWidth * 0.47).clamp(220.0, 340.0) : (box.maxWidth * 0.52).clamp(170.0, 300.0);
        return SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (pictures.isEmpty) CategoryCover(category: c, wide: wide) else SessionPictureView(pictures.first),
              Positioned.fill(
                child: Semantics(
                  button: true,
                  label: pictures.isEmpty ? 'Open ${s.title}' : 'See the pictures of ${s.title}',
                  excludeSemantics: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: ValueKey('feed-cover-${item.id}'),
                      onTap: pictures.isEmpty
                          ? onOpenSession
                          : () => openPictureViewer(context, pictures: pictures, index: 0, title: s.title, onBook: own ? null : onOpenSession),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: wide ? 90 : 70,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [const Color(0x002A1E0E), HiveLook.propolis.withValues(alpha: pictures.isEmpty ? 0.55 : 0.45)],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: inset,
                top: inset,
                right: inset + 90,
                child: Row(
                  children: [
                    Flexible(child: _CategoryChip(category: c, tint: tint, wide: wide)),
                    if (pictures.length > 1) ...[const SizedBox(width: 6), IgnorePointer(child: _PhotosChip(pictures.length))],
                  ],
                ),
              ),
              if (s.priceHoney > 0)
                Positioned(right: inset, top: inset, child: IgnorePointer(child: _PricePill(s.priceHoney, from: prices.length > 1, wide: wide))),
              Positioned(
                left: inset,
                right: inset,
                bottom: wide ? 14 : 12,
                child: IgnorePointer(
                  child: Row(
                    children: [
                      // The time takes all the room the rating leaves.
                      if (next != null) ...[
                        Icon(next.online ? Icons.videocam_rounded : Icons.location_on_rounded, size: wide ? 17 : 16, color: HiveLook.honeyBright),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${next.hours} · ${next.where}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w600, color: Colors.white, shadows: _onPicture),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ] else
                        const Spacer(),
                      Icon(Icons.star_rounded, size: wide ? 16 : 15, color: HiveLook.honeyBright),
                      const SizedBox(width: 4),
                      Text(
                        reviews,
                        style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w700, color: Colors.white, shadows: _onPicture),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The hive, on the cover: opens it.
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.category, required this.tint, required this.wide});

  final CategoryRef category;
  final ({Color bg, Color fg, Color icon}) tint;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(wide ? 10 : 9);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [BoxShadow(color: Color(0x262A1E0E), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Material(
        color: tint.bg,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => context.push('/category/${category.id}'),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 11 : 9, vertical: wide ? 6 : 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(categoryIcon(category.icon), size: wide ? 15 : 14, color: tint.icon),
                SizedBox(width: wide ? 5 : 4),
                Flexible(
                  child: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w700, color: tint.fg),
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

/// How many pictures there are, beside the hive.
class _PhotosChip extends StatelessWidget {
  const _PhotosChip(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: HiveLook.propolis.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(9)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.photo_library_rounded, size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Text('$count', semanticsLabel: '$count pictures', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
        ],
      ),
    );
  }
}

/// The price in Honey, on a dark pill.
class _PricePill extends StatelessWidget {
  const _PricePill(this.amount, {this.from = false, required this.wide});

  final int amount;

  /// The cheapest of the session's topics, which cost different amounts.
  final bool from;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${from ? 'From ' : ''}${HiveFormat.count(amount)} Honey',
      excludeSemantics: true,
      child: Container(
        height: wide ? 34 : 30,
        padding: EdgeInsets.symmetric(horizontal: wide ? 13 : 11),
        decoration: BoxDecoration(
          color: HiveLook.propolis,
          borderRadius: BorderRadius.circular(wide ? 17 : 15),
          boxShadow: const [BoxShadow(color: Color(0x4D2A1E0E), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (from) ...[
              Text('from', style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: const Color(0xFFC9BBA0))),
              SizedBox(width: wide ? 6 : 5),
            ],
            Hex(width: wide ? 12 : 11, height: wide ? 14 : 13, color: HiveLook.honey),
            SizedBox(width: wide ? 6 : 5),
            Text(HiveFormat.count(amount), style: TextStyle(fontSize: wide ? 15 : 14, fontWeight: FontWeight.w800, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

class _PostHeader extends StatelessWidget {
  const _PostHeader({required this.item, required this.own, required this.wide});

  final FeedItem item;
  final bool own;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final t = item.tutor;
    final face = wide ? 46.0 : 40.0;
    return Row(
      children: [
        InkResponse(
          onTap: () => context.push('/tutor/${t.id}'),
          radius: 30,
          child: Hex(
            width: face,
            height: face * 1.15,
            gradient: const AngledGradient(160, colors: [HiveLook.honeyBright, HiveLook.honeyDeep]),
            child: HexFace(id: t.id, initials: t.initials, name: t.fullName, avatarUrl: t.avatarUrl, width: wide ? 40 : 35, initialsSize: wide ? 13 : 12),
          ),
        ),
        SizedBox(width: wide ? 12 : 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: wide ? 8 : 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    onTap: () => context.push('/tutor/${t.id}'),
                    child: Text(t.fullName, style: TextStyle(fontSize: wide ? 15 : 14, fontWeight: FontWeight.w700, color: look.ink)),
                  ),
                  if (own)
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: wide ? 7 : 6, vertical: 2),
                      decoration: BoxDecoration(color: HiveLook.propolis, borderRadius: BorderRadius.circular(wide ? 6 : 5)),
                      child: Text(
                        wide ? 'Your session' : 'You',
                        style: TextStyle(fontSize: wide ? 11 : 10, fontWeight: FontWeight.w700, color: HiveLook.honeyBright, height: 1.2),
                      ),
                    )
                  else
                    FollowButton(
                      tutorId: t.id,
                      tutorName: t.fullName,
                      following: item.following,
                      compact: true,
                      chip: SwarmChip(wide ? 'In your swarm' : 'Swarm', size: wide ? 11 : 10),
                    ),
                ],
              ),
              SizedBox(height: wide ? 2 : 1),
              Text(
                // Phones say "posted a session", as in the design; "16 h ago" kept
                // on one line (no-break spaces).
                [
                  if (t.course != null) t.course!,
                  item.post.isNew && !wide ? 'posted a session' : item.post.label,
                  HiveFormat.ago(item.post.at).replaceAll(' ', ' '),
                ].join(' · '),
                style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted, height: 1.35),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        _MoreMenu(item: item, own: own),
      ],
    );
  }
}

class _MoreMenu extends StatelessWidget {
  const _MoreMenu({required this.item, required this.own});

  final FeedItem item;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final first = item.tutor.fullName.split(' ').first;
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_horiz_rounded, size: 22, color: look.muted),
      onSelected: (choice) {
        switch (choice) {
          case 'session':
            context.push('/session/${item.id}');
          case 'tutor':
            context.push('/tutor/${item.tutor.id}');
          case 'times':
            context.push('/hive/session/${item.id}/slots');
          case 'pictures':
            context.push('/hive/session/${item.id}/pictures');
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'session', child: ListTile(leading: Icon(Icons.open_in_new_rounded), title: Text('Open session'))),
        if (own) ...[
          const PopupMenuItem(value: 'times', child: ListTile(leading: Icon(Icons.add_rounded), title: Text('Add times'))),
          const PopupMenuItem(value: 'pictures', child: ListTile(leading: Icon(Icons.photo_library_outlined), title: Text('Pictures'))),
        ] else
          PopupMenuItem(value: 'tutor', child: ListTile(leading: const Icon(Icons.person_outline_rounded), title: Text('See $first’s profile'))),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.wide});

  final String text;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 9, vertical: 4),
      decoration: BoxDecoration(color: look.softer, borderRadius: BorderRadius.circular(12)),
      child: Text(
        '#$text',
        style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: look.dark ? look.link : const Color(0xFF8A5A10)),
      ),
    );
  }
}

/// The next open time on a honey strip: its day, "Next session" and how many more there are,
/// and its seats as hexagons. A tap books it, or opens it on your own session.
class _NextTime extends StatelessWidget {
  const _NextTime({required this.item, required this.own, required this.wide, required this.onBook});

  final FeedItem item;
  final bool own;
  final bool wide;
  final ValueChanged<Slot> onBook;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final slot = item.openSlots.firstOrNull;
    final more = item.openSlots.length - 1 + item.moreOpenSlots;
    final brown = look.dark ? look.link : const Color(0xFF8A5A10);
    final body = Row(
      children: [
        Hex(
          width: wide ? 40 : 36,
          height: wide ? 46 : 41,
          color: look.dark ? HiveLook.honey : HiveLook.propolis,
          child: Icon(
            slot == null ? Icons.event_busy_rounded : Icons.calendar_month_rounded,
            size: wide ? 20 : 18,
            color: look.dark ? HiveLook.propolis : HiveLook.honeyBright,
          ),
        ),
        SizedBox(width: wide ? 12 : 10),
        Expanded(
          child: slot == null
              ? Text('No open times right now', style: TextStyle(fontSize: wide ? 14 : 13, fontWeight: FontWeight.w600, color: look.inkSoft))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      HiveFormat.calendarDay(HiveFormat.manilaYmd(slot.startsAt)),
                      style: TextStyle(fontSize: wide ? 14 : 13, fontWeight: FontWeight.w700, color: look.ink),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      more > 0 ? 'Next session · $more more ${more == 1 ? 'time' : 'times'}' : 'Next session',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w500, color: brown),
                    ),
                  ],
                ),
        ),
        if (slot != null) ...[const SizedBox(width: 8), if (slot.live) const LiveBadge() else _Seats(slot: slot, wide: wide)],
      ],
    );
    final strip = GlowCard(
      backdrop: Backdrop.nextSlot(look, wide: wide),
      radius: wide ? 18 : 16,
      padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 12, vertical: wide ? 12 : 10),
      onTap: slot == null ? null : (own ? () => context.push('/hive/slot/${slot.id}') : () => onBook(slot)),
      child: body,
    );
    return slot == null ? strip : KeyedSubtree(key: ValueKey('feed-slot-${slot.id}'), child: strip);
  }
}

/// Seats as hexagons (honey ones are taken) over "3 seats left".
class _Seats extends StatelessWidget {
  const _Seats({required this.slot, required this.wide});

  final Slot slot;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final cap = slot.capacity;
    final left = slot.seatsLeft.clamp(0, cap);
    final taken = cap - left;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Ten seats at most fit the row; bigger rooms just say how many are left.
        if (cap <= 10)
          ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < cap; i++) ...[
                  if (i > 0) SizedBox(width: wide ? 3 : 2),
                  Entrance(
                    pop: true,
                    delay: const Duration(milliseconds: 600),
                    child: Hex(width: wide ? 13 : 11, height: wide ? 15 : 13, color: i < taken ? HiveLook.honey : look.seatOpen),
                  ),
                ],
              ],
            ),
          ),
        SizedBox(height: wide ? 5 : 4),
        Text(
          wide ? '$left of $cap seats left' : '$left ${left == 1 ? 'seat' : 'seats'} left',
          style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w700, color: look.green),
        ),
      ],
    );
  }
}

/// Reviews and Add times at the foot of a card: quiet, or (Add times) on a dashed honey line.
class _CardAction extends StatelessWidget {
  const _CardAction({required this.icon, required this.label, required this.onTap, required this.wide, this.dashed = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool wide;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final radius = dashed ? 10.0 : 12.0;
    final button = TextButton(
      style: TextButton.styleFrom(
        backgroundColor: dashed ? Colors.transparent : look.quiet,
        foregroundColor: dashed ? look.ink : look.inkSoft,
        minimumSize: const Size.fromHeight(44),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        textStyle: hiveText(13),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: wide ? 19 : 18),
          SizedBox(width: wide ? 6 : 5),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    if (!dashed) return button;
    return CustomPaint(
      foregroundPainter: DashedOutlinePainter(color: look.dark ? look.softBorder : const Color(0xFFE3C98F), radius: radius),
      child: button,
    );
  }
}

/// Book: honey, with a sheen sweeping across now and then.
class _BookButton extends StatelessWidget {
  const _BookButton({super.key, required this.label, required this.wide, required this.onTap});

  final String label;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlowCard(
      backdrop: const Backdrop(degrees: 160, colors: [HiveLook.honeyBright, HiveLook.honey, HiveLook.honeyDeep], stops: [0, 0.55, 1]),
      sparkles: const Sparkles(sheen: Sheen(width: 0.4, color: Color(0x80FFFFFF), period: 3.5, delay: 1)),
      radius: 12,
      shadows: const [BoxShadow(color: Color(0x59E8890C), blurRadius: 12, offset: Offset(0, 4))],
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_available_rounded, size: wide ? 19 : 18, color: HiveLook.propolis),
                SizedBox(width: wide ? 6 : 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hiveText(13, weight: FontWeight.w700, color: HiveLook.propolis),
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

class _ReviewPreview extends ConsumerWidget {
  const _ReviewPreview({required this.item, required this.review, required this.pad, required this.onSeeAll});

  final FeedItem item;
  final Review review;
  final double pad;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final r = review;
    final count = item.session.ratingCount;
    final learner = r.learner;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 12, pad - 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (learner != null)
                HexFace(id: learner.id, initials: learner.initials, name: learner.fullName, avatarUrl: learner.avatarUrl, width: 32)
              else
                const SizedBox(width: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            learner?.fullName ?? 'A learner',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: look.ink),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          label: '${r.rating} of 5 stars',
                          excludeSemantics: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 1; i <= 5; i++)
                                Icon(i <= r.rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 14, color: HiveLook.honey),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (r.comment.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '“${r.comment}”',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: look.inkSoft, height: 1.45),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            children: [
              TextButton.icon(
                key: ValueKey('feed-helpful-${r.id}'),
                style: TextButton.styleFrom(foregroundColor: look.inkSoft, textStyle: hiveText(12)),
                onPressed: () async {
                  if (!requireAccount(context, ref, 'Log in to mark reviews helpful.')) return;
                  try {
                    await ref.read(socialActionsProvider).toggleHelpful(item.id, r);
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                  }
                },
                icon: const Icon(Icons.thumb_up_alt_outlined, size: 16),
                label: Text('Helpful (${r.helpfulCount})'),
              ),
              const Spacer(),
              if (count > 1)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: look.link, textStyle: hiveText(12)),
                  onPressed: onSeeAll,
                  child: Text('See all $count reviews'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
