import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// HiveCart: several sessions paid at once. Items that can't be booked are flagged and left out
/// of the total; checkout is all or nothing.
class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  Future<void> _remove(BuildContext context, WidgetRef ref, CartItem item) async {
    try {
      await ref.read(apiProvider).delete('/cart/items/${item.id}');
      ref.invalidate(cartProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _voucher(BuildContext context, WidgetRef ref, CartItem item) async {
    final vouchers = (await ref.read(inventoryProvider.future)).vouchers.where((v) => v.status == 'owned').toList();
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(leading: const Icon(Icons.close_rounded), title: const Text('No voucher'), onTap: () => Navigator.pop(sheet, '')),
            for (final v in vouchers)
              ListTile(
                leading: const Icon(Icons.local_offer_outlined),
                title: Text(v.name),
                subtitle: Text(v.voucherTerms),
                onTap: () => Navigator.pop(sheet, v.id),
              ),
            if (vouchers.isEmpty) const ListTile(title: Text('No vouchers. Buy them with points in the shop.')),
          ],
        ),
      ),
    );
    if (picked == null) return;
    try {
      await ref.read(apiProvider).patch('/cart/items/${item.id}', body: {'voucherItemId': picked.isEmpty ? null : picked});
      ref.invalidate(cartProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _checkout(BuildContext context, WidgetRef ref, Cart cart) async {
    try {
      final res = await ref.read(apiProvider).post(
        '/cart/checkout',
        body: {'itemIds': [for (final i in cart.payable) i.id], 'expectedTotalHoney': cart.payableTotalHoney},
      );
      ref.read(sessionProvider.notifier).setWallet(WalletState.fromJson(res.obj('wallet')));
      ref.invalidate(cartProvider);
      ref.invalidate(bookingsProvider);
      ref.invalidate(missionsProvider);
      final bookings = res.objs('bookings');
      if (!context.mounted) return;
      if (bookings.length == 1) {
        context.go('/booked/${bookings.first.str('id')}');
      } else {
        showMessage(context, 'You’re booked for ${bookings.length} sessions!');
        context.go('/bookings');
      }
    } catch (e) {
      ref.invalidate(cartProvider);
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('HiveCart')),
      bottomNavigationBar: cart.value == null || cart.value!.items.isEmpty ? null : _Total(cart: cart.value!, onPay: () => _checkout(context, ref, cart.value!)),
      body: AsyncView(
        value: cart,
        onRetry: () => ref.invalidate(cartProvider),
        builder: (c) => c.items.isEmpty
            ? EmptyView(
                icon: Icons.shopping_basket_outlined,
                title: 'Your HiveCart is empty',
                body: 'Add sessions from their page and pay for them together.',
                action: FilledButton(onPressed: () => context.go('/home'), child: const Text('Find sessions')),
              )
            : PageBody(
                onRefresh: () async => ref.invalidate(cartProvider),
                children: [
                  for (final item in c.items)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(item.sessionTitle ?? 'Session', style: Theme.of(context).textTheme.titleSmall)),
                                IconButton(tooltip: 'Remove', onPressed: () => _remove(context, ref, item), icon: const Icon(Icons.delete_outline_rounded)),
                              ],
                            ),
                            if (item.tutor != null) Text(item.tutor!.fullName, style: TextStyle(color: Theme.of(context).colorScheme.secondary)),
                            if (item.slot != null) Text('${item.slot!.when} · ${item.slot!.where}', style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 8),
                            if (item.problem != null)
                              InfoStrip(
                                text: '${item.problem!.message} It’s left out of the total.',
                                icon: Icons.block_rounded,
                                color: HiveColors.ember,
                                background: HiveColors.ember.withValues(alpha: 0.10),
                              )
                            else
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _voucher(context, ref, item),
                                    icon: const Icon(Icons.local_offer_outlined, size: 18),
                                    label: Text(item.voucher == null ? 'Add voucher' : '${item.voucher!.name} (−${HiveFormat.honey(item.discountHoney)})'),
                                  ),
                                  const Spacer(),
                                  if (item.discountHoney > 0)
                                    Text(
                                      HiveFormat.honey(item.priceHoney),
                                      style: const TextStyle(decoration: TextDecoration.lineThrough, color: HiveColors.muted),
                                    ),
                                  const SizedBox(width: 8),
                                  HoneyAmount(item.paidHoney),
                                ],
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

class _Total extends StatelessWidget {
  const _Total({required this.cart, required this.onPay});

  final Cart cart;
  final Future<void> Function() onPay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final after = cart.balance - cart.payableTotalHoney;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Total (${cart.payable.length} of ${cart.items.length})', style: theme.textTheme.titleMedium)),
                    HoneyAmount(cart.payableTotalHoney),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: Text('Balance after', style: theme.textTheme.bodyMedium)),
                    Text(HiveFormat.honey(after), style: theme.textTheme.bodyMedium),
                  ],
                ),
                const SizedBox(height: 10),
                if (cart.shortBy > 0)
                  FilledButton.icon(
                    onPressed: () => context.go('/wallet'),
                    icon: const Icon(Icons.add_rounded),
                    label: Text('Top up ${HiveFormat.honey(cart.shortBy)} more'),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: BusyButton(
                      key: const ValueKey('cart-pay'),
                      label: 'Pay ${HiveFormat.honey(cart.payableTotalHoney)}',
                      onPressed: cart.payable.isEmpty ? null : onPay,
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
