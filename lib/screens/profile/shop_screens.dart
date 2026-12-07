import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

IconData _kindIcon(String kind) => switch (kind) {
  'border' => Icons.hexagon_outlined,
  'badge' => Icons.military_tech_rounded,
  _ => Icons.local_offer_rounded,
};

/// Spend points on borders, badges and session vouchers.
class ShopScreen extends ConsumerWidget {
  const ShopScreen({super.key});

  Future<void> _buy(BuildContext context, WidgetRef ref, ShopItem item) async {
    final ok = await confirm(
      context,
      title: 'Buy ${item.name}?',
      body: '${HiveFormat.count(item.pricePoints)} points.${item.kind == 'voucher' ? ' Use it at checkout.' : ' You can equip it from your inventory.'}',
      confirmLabel: 'Buy',
      cancelLabel: 'Not now',
    );
    if (!ok) return;
    try {
      final res = await ref.read(apiProvider).post('/shop/${item.id}/buy', body: {'expectedPricePoints': item.pricePoints});
      ref.read(sessionProvider.notifier).setPoints(res.integer('points'));
      ref.invalidate(shopProvider);
      ref.invalidate(inventoryProvider);
      if (context.mounted) showMessage(context, 'Bought ${item.name}!');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Shop')),
      body: AsyncView(
        value: shop,
        onRetry: () => ref.invalidate(shopProvider),
        builder: (s) {
          final groups = {'border': 'Borders', 'badge': 'Badges', 'voucher': 'Vouchers'};
          return PageBody(
            onRefresh: () async => ref.invalidate(shopProvider),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: HiveColors.honeySoft, borderRadius: BorderRadius.circular(HiveTheme.cardRadius)),
                child: Row(
                  children: [
                    const Icon(Icons.stars_rounded, color: HiveColors.propolis),
                    const SizedBox(width: 8),
                    Text('${HiveFormat.count(s.points)} points', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: HiveColors.propolis)),
                    const Spacer(),
                    Text('Level ${s.level}', style: const TextStyle(color: HiveColors.propolis)),
                  ],
                ),
              ),
              for (final g in groups.entries) ...[
                if (s.items.any((i) => i.kind == g.key)) ...[
                  SectionTitle(g.value),
                  for (final item in s.items.where((i) => i.kind == g.key))
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            ItemPicture(url: item.imageUrl, fallback: _kindIcon(item.kind)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.name, style: Theme.of(context).textTheme.titleSmall),
                                  if (item.voucherTerms.isNotEmpty) Text(item.voucherTerms),
                                  if (item.description != null) Text(item.description!, style: Theme.of(context).textTheme.bodySmall),
                                  Text('${HiveFormat.count(item.pricePoints)} points', style: Theme.of(context).textTheme.labelLarge),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (item.owned)
                              const StatusChip('Owned', color: HiveColors.leaf)
                            else if (item.locked)
                              StatusChip('Level ${item.minLevel}', color: HiveColors.muted, icon: Icons.lock_rounded)
                            else
                              FilledButton.tonal(onPressed: item.affordable ? () => _buy(context, ref, item) : null, child: const Text('Buy')),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// What you own: equip a border and a badge; vouchers wait for checkout.
class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});

  Future<void> _toggle(BuildContext context, WidgetRef ref, InventoryItem item) async {
    try {
      if (item.equipped) {
        await ref.read(apiProvider).post('/inventory/unequip', body: {'kind': item.kind});
      } else {
        await ref.read(apiProvider).post('/inventory/${item.id}/equip');
      }
      ref.invalidate(inventoryProvider);
      await ref.read(sessionProvider.notifier).refreshMe();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inventory = ref.watch(inventoryProvider);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(title: const Text('Inventory'), bottom: const TabBar(tabs: [Tab(text: 'Borders'), Tab(text: 'Badges'), Tab(text: 'Vouchers')])),
        body: AsyncView(
          value: inventory,
          onRetry: () => ref.invalidate(inventoryProvider),
          builder: (inv) => TabBarView(
            children: [
              for (final list in [inv.borders, inv.badges, inv.vouchers])
                list.isEmpty
                    ? const EmptyView(icon: Icons.inventory_2_outlined, title: 'Nothing here yet', body: 'Buy things in the shop with your points.')
                    : PageBody(
                        children: [
                          for (final item in list)
                            Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: ItemPicture(url: item.imageUrl, fallback: _kindIcon(item.kind), size: 44),
                                title: Text(item.name),
                                subtitle: Text(
                                  item.kind == 'voucher'
                                      ? (item.status == 'used' ? 'Used ${HiveFormat.date(item.usedAt)}' : '${item.voucherTerms} · use it at checkout')
                                      : (item.equipped ? 'Equipped' : 'Got it ${HiveFormat.date(item.acquiredAt)}'),
                                ),
                                trailing: item.kind == 'voucher'
                                    ? null
                                    : item.equipped
                                    ? OutlinedButton(onPressed: () => _toggle(context, ref, item), child: const Text('Take off'))
                                    : FilledButton.tonal(onPressed: () => _toggle(context, ref, item), child: const Text('Equip')),
                              ),
                            ),
                        ],
                      ),
            ],
          ),
        ),
      ),
    );
  }
}
