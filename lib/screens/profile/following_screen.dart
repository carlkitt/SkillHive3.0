import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../data/feed.dart';
import '../../models/feed.dart';
import '../../widgets/common.dart';

/// Profile → Following: the tutors I follow, each with its notifications switch and Unfollow.
/// Only you see this list (F4).
class FollowingScreen extends ConsumerWidget {
  const FollowingScreen({super.key});

  Future<void> _setNotify(BuildContext context, WidgetRef ref, FollowingEntry e, bool notify) async {
    try {
      await ref.read(socialActionsProvider).setNotify(e.tutor.id, notify);
    } catch (err) {
      if (context.mounted) showError(context, err);
    }
  }

  Future<void> _unfollow(BuildContext context, WidgetRef ref, FollowingEntry e) async {
    final ok = await confirm(
      context,
      title: 'Unfollow ${e.tutor.fullName}?',
      body: 'Their posts leave your Following tab, and you won’t be told when they post.',
      confirmLabel: 'Unfollow',
      cancelLabel: 'Keep following',
    );
    if (!ok) return;
    try {
      await ref.read(socialActionsProvider).setFollowing(e.tutor.id, false);
    } catch (err) {
      if (context.mounted) showError(context, err);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(followingProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Following')),
      body: AsyncView(
        value: list,
        onRetry: () => ref.invalidate(followingProvider),
        builder: (entries) => entries.isEmpty
            ? EmptyView(
                icon: Icons.people_alt_outlined,
                title: 'You don’t follow anyone yet',
                body: 'Follow tutors from their sessions or profile to hear when they post.',
                action: OutlinedButton(onPressed: () => context.go('/home'), child: const Text('Browse sessions')),
              )
            : PageBody(
                onRefresh: () async => ref.invalidate(followingProvider),
                children: [
                  Text('Only you see this list.', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  for (final e in entries)
                    Card(
                      key: ValueKey('following-${e.tutor.id}'),
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => context.push('/tutor/${e.tutor.id}'),
                        leading: PersonAvatar.tutor(e.tutor),
                        title: Text(e.tutor.fullName),
                        subtitle: Text(
                          [if (e.tutor.course != null) e.tutor.course!, if (e.followedAt != null) 'since ${HiveFormat.date(e.followedAt)}'].join(' · '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: e.notify ? 'Notifications on' : 'Muted',
                              child: Switch(
                                key: ValueKey('following-notify-${e.tutor.id}'),
                                value: e.notify,
                                onChanged: (v) => _setNotify(context, ref, e, v),
                              ),
                            ),
                            IconButton(
                              key: ValueKey('following-unfollow-${e.tutor.id}'),
                              tooltip: 'Unfollow',
                              onPressed: () => _unfollow(context, ref, e),
                              icon: const Icon(Icons.person_remove_outlined),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
