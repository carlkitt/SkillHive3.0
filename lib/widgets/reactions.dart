import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/feed.dart';
import '../models/feed.dart';
import 'common.dart';
import 'hive_look.dart';

/// Reactions (FEED_PLAN F3): the Like button and its picker, the summary on a card, and "Who
/// reacted".

bool get _hoverPlatform => switch (defaultTargetPlatform) {
  TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
  _ => false,
};

/// Like: a tap adds a Like or takes your reaction away; a long press (phones) or hovering
/// (Windows) opens the picker with all five. Shows your reaction once you've chosen one.
class ReactionButton extends ConsumerStatefulWidget {
  const ReactionButton({super.key, required this.summary, required this.onPick, this.enabled = true, this.disabledReason, this.block = false});

  final ReactionSummary summary;

  /// The new reaction, or null to remove yours. Guests are asked to log in before this is called.
  final Future<void> Function(ReactionKind? kind) onPick;
  final bool enabled;
  final String? disabledReason;

  /// The Home design's feed button: full width, honey-tinted and "Liked" once you've reacted.
  final bool block;

  @override
  ConsumerState<ReactionButton> createState() => _ReactionButtonState();
}

class _ReactionButtonState extends ConsumerState<ReactionButton> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  final _group = Object();
  Timer? _hoverTimer;
  bool _openedByHover = false;

  @override
  void dispose() {
    _hoverTimer?.cancel();
    super.dispose();
  }

  bool _allowed() => requireAccount(context, ref, 'Log in to react to sessions.');

  void _show({required bool hover}) {
    _hoverTimer?.cancel();
    if (!widget.enabled) return;
    if (!hover && !_allowed()) return;
    _openedByHover = hover;
    _portal.show();
  }

  void _hide() {
    _hoverTimer?.cancel();
    if (_portal.isShowing) _portal.hide();
  }

  void _hoverIn() {
    if (!_hoverPlatform || !widget.enabled || !ref.read(sessionProvider).signedIn) return;
    _hoverTimer?.cancel();
    if (!_portal.isShowing) _hoverTimer = Timer(const Duration(milliseconds: 450), () => _show(hover: true));
  }

  void _hoverOut() {
    _hoverTimer?.cancel();
    if (_portal.isShowing && _openedByHover) _hoverTimer = Timer(const Duration(milliseconds: 350), _hide);
  }

  Future<void> _pick(ReactionKind? kind) async {
    _hide();
    if (!_allowed()) return;
    try {
      await widget.onPick(kind);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.summary.mine;
    final theme = Theme.of(context);
    final look = HiveLook.of(context);
    final block = widget.block;
    // On the honey tint, a reaction's colour darkens until it reads.
    final mineColor = mine == null ? null : (block ? readableOn(mine == ReactionKind.like ? look.link : mine.color, look.soft) : mine.color);
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mine == null)
          Icon(block ? Icons.thumb_up_outlined : Icons.thumb_up_alt_outlined, size: block ? 19 : 18)
        else if (block && mine == ReactionKind.like)
          Entrance(pop: true, child: Icon(Icons.thumb_up_rounded, size: 19, color: mineColor))
        else
          Text(mine.emoji, style: const TextStyle(fontSize: 17)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            mine == null ? 'Like' : (block && mine == ReactionKind.like ? 'Liked' : mine.label),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: TextStyle(fontWeight: FontWeight.w700, color: mineColor),
          ),
        ),
      ],
    );
    final button = TextButton(
      style: block
          ? TextButton.styleFrom(
              backgroundColor: mine == null ? look.quiet : look.soft,
              foregroundColor: look.inkSoft,
              minimumSize: const Size.fromHeight(44),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: hiveText(13),
            )
          : TextButton.styleFrom(foregroundColor: theme.colorScheme.onSurfaceVariant),
      onPressed: widget.enabled ? () => _pick(mine == null ? ReactionKind.like : null) : null,
      onLongPress: widget.enabled ? () => _show(hover: false) : null,
      child: label,
    );
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.topCenter,
          followerAnchor: Alignment.bottomCenter,
          offset: const Offset(0, -4),
          child: Align(
            alignment: Alignment.bottomCenter,
            widthFactor: 1,
            heightFactor: 1,
            child: TapRegion(
              groupId: _group,
              onTapOutside: (_) => _hide(),
              child: MouseRegion(
                onEnter: (_) => _hoverTimer?.cancel(),
                onExit: (_) => _hoverOut(),
                child: _Picker(mine: mine, onPick: _pick),
              ),
            ),
          ),
        ),
        child: TapRegion(
          groupId: _group,
          child: MouseRegion(
            onEnter: (_) => _hoverIn(),
            onExit: (_) => _hoverOut(),
            child: widget.enabled || widget.disabledReason == null ? button : Tooltip(message: widget.disabledReason, child: button),
          ),
        ),
      ),
    );
  }
}

class _Picker extends StatelessWidget {
  const _Picker({required this.mine, required this.onPick});

  final ReactionKind? mine;
  final ValueChanged<ReactionKind?> onPick;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('reaction-picker'),
      elevation: 6,
      shape: const StadiumBorder(),
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final k in ReactionKind.values)
              Tooltip(
                message: k.label,
                child: InkResponse(
                  key: ValueKey('reaction-pick-${k.name}'),
                  radius: 24,
                  // Picking the one you have takes it away.
                  onTap: () => onPick(k == mine ? null : k),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: k == mine ? HiveColors.honeySoft : null),
                    child: Text(k.emoji, style: const TextStyle(fontSize: 26), semanticsLabel: k.label),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "👍❤️ 24": the most-used reactions as overlapping circles (a honey thumb for Like, a red
/// heart for Love) and the total; a tap shows who reacted.
class ReactionSummaryRow extends ConsumerWidget {
  const ReactionSummaryRow({super.key, required this.sessionId, required this.summary, this.size = 18});

  final String sessionId;
  final ReactionSummary summary;

  /// Each circle's width.
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = summary.total;
    if (total == 0) return const SizedBox.shrink();
    final look = HiveLook.of(context);
    final top = summary.top;
    final step = size - (size >= 20 ? 7 : 6);
    final glyph = size * 0.56;
    Widget circle(ReactionKind k) {
      final (Color fill, Widget inside) = switch (k) {
        ReactionKind.like => (HiveLook.honey, Icon(Icons.thumb_up_rounded, size: glyph, color: HiveLook.propolis)),
        ReactionKind.love => (HiveLook.red, Icon(Icons.favorite_rounded, size: glyph, color: Colors.white)),
        _ => (look.soft, Text(k.emoji, style: TextStyle(fontSize: glyph, height: 1))),
      };
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: fill, border: Border.all(color: look.card, width: 2)),
        child: inside,
      );
    }

    return InkWell(
      key: ValueKey('reactions-$sessionId'),
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        if (!requireAccount(context, ref, 'Log in to see who reacted.')) return;
        showWhoReacted(context, sessionId: sessionId, summary: summary);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                width: size + step * (top.length - 1),
                height: size,
                child: Stack(
                  children: [
                    for (var i = 0; i < top.length; i++) Positioned(left: step * i, child: circle(top[i])),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              HiveFormat.count(total),
              semanticsLabel: '${HiveFormat.count(total)} ${total == 1 ? 'reaction' : 'reactions'}',
              style: TextStyle(fontSize: 12, color: look.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Who reacted, with a tab for each reaction used (signed-in users only: F4).
Future<void> showWhoReacted(BuildContext context, {required String sessionId, required ReactionSummary summary}) {
  // Every reaction used, most used first.
  int count(ReactionKind k) => summary.counts[k] ?? 0;
  final kinds = [for (final k in ReactionKind.values) if (count(k) > 0) k]..sort((a, b) => count(b).compareTo(count(a)));
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (sheet) => SizedBox(
      height: MediaQuery.sizeOf(sheet).height * 0.6,
      child: DefaultTabController(
        length: kinds.length + 1,
        child: Column(
          children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'All ${HiveFormat.count(summary.total)}'),
                for (final k in kinds) Tab(text: '${k.emoji} ${HiveFormat.count(summary.counts[k] ?? 0)}'),
              ],
            ),
            Expanded(
              child: TabBarView(children: [_Reactors(sessionId: sessionId), for (final k in kinds) _Reactors(sessionId: sessionId, kind: k)]),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Reactors extends ConsumerWidget {
  const _Reactors({required this.sessionId, this.kind});

  final String sessionId;
  final ReactionKind? kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(reactorsProvider((sessionId, kind)));
    return AsyncView(
      value: list,
      onRetry: () => ref.invalidate(reactorsProvider((sessionId, kind))),
      builder: (r) => r.people.isEmpty
          ? const EmptyView(icon: Icons.emoji_emotions_outlined, title: 'No reactions yet')
          : ListView(
              children: [
                for (final p in r.people)
                  ListTile(
                    leading: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        PersonAvatar.of(p.user, size: 40),
                        Positioned(right: -4, bottom: -4, child: Text(p.kind.emoji, style: const TextStyle(fontSize: 16))),
                      ],
                    ),
                    title: Text(p.user.fullName),
                    subtitle: p.user.schoolLine.isEmpty ? null : Text(p.user.schoolLine),
                  ),
                if (r.hasMore)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('And more', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                  ),
              ],
            ),
    );
  }
}
