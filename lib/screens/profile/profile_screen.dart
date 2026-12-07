import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import 'missions.dart';

/// Profile: level, XP and points, missions with Claim, and the way to the wallet, bookings,
/// shop, inventory, Your hive (or Apply as tutor) and settings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    if (me == null) return const SizedBox.shrink();
    final progress = ref.watch(missionsProvider).value?.progress;
    final theme = Theme.of(context);
    final application = me.tutorApplication;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [IconButton(tooltip: 'Settings', onPressed: () => context.push('/settings'), icon: const Icon(Icons.settings_outlined))],
      ),
      body: PageBody(
        onRefresh: () async {
          await ref.read(sessionProvider.notifier).refreshMe();
          ref.invalidate(missionsProvider);
        },
        children: [
          Row(
            children: [
              Stack(
                children: [
                  PersonAvatar.of(me.person, size: 84),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: IconButton.filledTonal(
                      tooltip: 'Change photo',
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _photo(context, ref),
                      icon: const Icon(Icons.photo_camera_rounded),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(me.person.fullName, style: theme.textTheme.headlineSmall),
                    Text('@${me.person.username}${me.person.schoolLine.isEmpty ? '' : ' · ${me.person.schoolLine}'}', style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusChip(me.person.beeType == 'forager' ? 'Forager Bee' : 'Apprentice Bee', color: HiveColors.honey),
                        if (me.isTutor) const StatusChip('Tutor', color: HiveColors.lavender),
                        if (me.person.badge != null) StatusChip(me.person.badge!.name, color: HiveColors.pollen, icon: Icons.military_tech_rounded),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text('Level ${progress?.level ?? me.person.level}', style: theme.textTheme.titleLarge),
                      const Spacer(),
                      Text(progress?.label ?? '${HiveFormat.count(me.xp)} XP', style: theme.textTheme.bodyMedium),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: progress?.fraction ?? 0,
                    minHeight: 10,
                    borderRadius: BorderRadius.circular(5),
                    color: HiveColors.honey,
                    backgroundColor: HiveColors.honeySoft,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _Figure(label: 'Points', value: HiveFormat.count(me.points)),
                      _Figure(label: 'Sessions attended', value: HiveFormat.count(me.sessionsAttended)),
                      if (me.isTutor) _Figure(label: 'Sessions taught', value: HiveFormat.count(me.person.tutor?.sessionsDone ?? 0)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const HoneyIcon(size: 24),
                  title: const Text('Honey wallet'),
                  subtitle: Text(HiveFormat.honey(me.wallet.balance)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.go('/wallet'),
                ),
                ListTile(
                  leading: const Icon(Icons.event_note_rounded),
                  title: const Text('My bookings'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.go('/bookings'),
                ),
                ListTile(
                  leading: const Icon(Icons.storefront_rounded),
                  title: const Text('Shop'),
                  subtitle: const Text('Borders, badges and vouchers for points'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/shop'),
                ),
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: const Text('Inventory'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/inventory'),
                ),
                if (me.isTutor)
                  ListTile(
                    leading: const Icon(Icons.hive_rounded, color: HiveColors.honey),
                    title: const Text('Your hive'),
                    subtitle: const Text('Sessions, slots, earnings and cash-outs'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.go('/hive'),
                  )
                else
                  ListTile(
                    leading: const Icon(Icons.school_rounded, color: HiveColors.lavender),
                    title: const Text('Become a tutor'),
                    subtitle: Text(switch (application?.status) {
                      'pending' => 'Application sent ${HiveFormat.date(application?.submittedAt)}; waiting for review',
                      'rejected' => 'Not approved${application?.note != null ? ': ${application!.note}' : ''}. You can apply again.',
                      _ => 'Teach what you know and earn Honey',
                    }),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: application?.status == 'pending' ? null : () => context.push('/apply-tutor'),
                  ),
              ],
            ),
          ),
          if (me.referralCode != null) ...[
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.card_giftcard_rounded, color: HiveColors.honey),
                title: Text('Your referral code: ${me.referralCode}'),
                subtitle: const Text('Friends who sign up with it bring you points'),
                trailing: IconButton(
                  tooltip: 'Copy',
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: me.referralCode!));
                    showMessage(context, 'Referral code copied.');
                  },
                ),
              ),
            ),
          ],
          const SectionTitle('Missions'),
          const MissionsList(),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: Theme.of(context).textTheme.titleLarge),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
