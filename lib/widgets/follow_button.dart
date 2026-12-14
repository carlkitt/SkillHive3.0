import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/feed.dart';
import 'common.dart';
import 'hive_look.dart';

/// Follow a tutor, or "✓ Following" with a menu: mute (or unmute) notifications, or unfollow.
/// Guests get the log-in prompt. Every card from the tutor changes with it.
class FollowButton extends ConsumerStatefulWidget {
  const FollowButton({
    super.key,
    required this.tutorId,
    required this.tutorName,
    required this.following,
    this.compact = false,
    this.keyPrefix = 'follow',
    this.followingLabel = 'In your swarm',
    this.chip,
    this.honey = false,
    this.propolis = false,
  });

  final String tutorId;
  final String tutorName;

  /// Null for guests (shown as Follow).
  final bool? following;

  /// The Home design's small pill and "✓ In your swarm" (feed cards, Queen bees) instead of a
  /// full button (tutor and session pages).
  final bool compact;

  /// The button's key is "[keyPrefix]-[tutorId]".
  final String keyPrefix;

  /// What the compact button says once you follow.
  final String followingLabel;

  /// Once you follow, the compact button shows this instead of "✓ [followingLabel]" (posts,
  /// Queen bees).
  final SwarmChip? chip;

  /// The compact Follow in honey (the first of the Queen bees).
  final bool honey;

  /// The session page's: "Follow" with a person icon on propolis, then a green "Following".
  final bool propolis;

  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  bool _busy = false;

  /// What the server said last, until the page catches up.
  bool? _override;

  @override
  void didUpdateWidget(FollowButton old) {
    super.didUpdateWidget(old);
    if (old.following != widget.following) _override = null;
  }

  bool get _following => _override ?? widget.following ?? false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _follow(bool follow) => _run(() async {
    final state = await ref.read(socialActionsProvider).setFollowing(widget.tutorId, follow);
    if (!mounted) return;
    setState(() => _override = state.following);
    if (!follow) showMessage(context, 'You unfollowed ${widget.tutorName}.');
  });

  Future<void> _notify(bool notify) => _run(() async {
    await ref.read(socialActionsProvider).setNotify(widget.tutorId, notify);
    if (!mounted) return;
    showMessage(context, notify ? 'You’ll be told when ${widget.tutorName} posts.' : 'Muted. Their posts still show in Your swarm.');
  });

  @override
  Widget build(BuildContext context) {
    final key = ValueKey('${widget.keyPrefix}-${widget.tutorId}');
    final look = HiveLook.of(context);
    if (_busy) {
      return SizedBox(
        key: key,
        height: widget.compact ? 30 : 40,
        width: widget.compact ? 30 : 40,
        child: const Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (!_following) {
      void onPressed() {
        if (requireAccount(context, ref, 'Log in to follow tutors and hear when they post.')) _follow(true);
      }

      if (widget.propolis) {
        return FilledButton.icon(
          key: key,
          style: FilledButton.styleFrom(
            backgroundColor: look.selectedFill,
            foregroundColor: look.selectedText,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: hiveText(12, weight: FontWeight.w600),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
          label: const Text('Follow'),
        );
      }
      if (widget.compact && widget.honey) {
        return FilledButton(
          key: key,
          style: FilledButton.styleFrom(
            backgroundColor: HiveLook.honey,
            foregroundColor: HiveLook.propolis,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            textStyle: hiveText(12, weight: FontWeight.w700),
          ).copyWith(overlayColor: const WidgetStatePropertyAll(Color(0x1FFFFFFF))),
          onPressed: onPressed,
          child: const Text('Follow'),
        );
      }
      return widget.compact
          ? OutlinedButton(
              key: key,
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) ? HiveLook.honey : look.card),
                foregroundColor: WidgetStatePropertyAll(look.ink),
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                side: WidgetStateProperty.resolveWith((s) => BorderSide(color: s.contains(WidgetState.hovered) ? HiveLook.honey : look.line)),
                shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
                padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 11)),
                minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStatePropertyAll(hiveText(12, weight: FontWeight.w600)),
              ),
              onPressed: onPressed,
              child: const Text('Follow'),
            )
          : FilledButton.tonalIcon(key: key, onPressed: onPressed, icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('Follow'));
    }
    return PopupMenuButton<String>(
      key: key,
      tooltip: 'Following: mute or unfollow',
      onSelected: (choice) => switch (choice) {
        'mute' => _notify(false),
        'unmute' => _notify(true),
        _ => _follow(false),
      },
      itemBuilder: (_) {
        // Known once the Following list has loaded; muting twice is harmless.
        final entry = ref.read(followingProvider).value?.where((e) => e.tutor.id == widget.tutorId).firstOrNull;
        final muted = entry != null && !entry.notify;
        return [
          PopupMenuItem(
            value: muted ? 'unmute' : 'mute',
            child: ListTile(
              leading: Icon(muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
              title: Text(muted ? 'Turn notifications on' : 'Mute notifications'),
            ),
          ),
          const PopupMenuItem(
            value: 'unfollow',
            child: ListTile(leading: Icon(Icons.person_remove_outlined), title: Text('Unfollow')),
          ),
        ];
      },
      child: widget.propolis
          ? Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: look.greenSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: look.dark ? look.green.withValues(alpha: 0.4) : const Color(0xFFCBE9D7)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_circle_rounded, size: 17, color: look.green),
                  const SizedBox(width: 4),
                  Text('Following', style: hiveText(12, color: look.green)),
                ],
              ),
            )
          : widget.compact && widget.chip != null
          ? Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: widget.chip)
          : widget.compact
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_rounded, size: 15, color: look.green),
                  const SizedBox(width: 2),
                  Text(widget.followingLabel, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: look.green)),
                ],
              ),
            )
          : IgnorePointer(child: OutlinedButton.icon(onPressed: () {}, icon: const Icon(Icons.check_rounded), label: const Text('Following'))),
    );
  }
}

/// "✓ In your swarm" in green on a light green chip.
class SwarmChip extends StatelessWidget {
  const SwarmChip(this.label, {super.key, this.size = 11, this.roomy = false});

  final String label;

  /// The text's size; the check and the padding follow it.
  final double size;

  /// A taller chip (beside a Queen bee).
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: roomy ? 8 : (size <= 10 ? 6 : 7), vertical: roomy ? 4 : 2),
      decoration: BoxDecoration(color: look.greenSoft, borderRadius: BorderRadius.circular(roomy ? 8 : (size <= 10 ? 5 : 6))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: roomy ? 14 : size + 2, color: look.green),
          const SizedBox(width: 2),
          Text(label, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: look.green, height: 1.2)),
        ],
      ),
    );
  }
}
