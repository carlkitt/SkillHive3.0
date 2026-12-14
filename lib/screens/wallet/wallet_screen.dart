import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_look.dart';
import '../home/home_frame.dart';
import 'wallet_parts.dart';

/// The Honey wallet (the Honey wallet design): your Honey in a jar on a dark card (with what a
/// tutor can cash out), the GCash top-up, and the recent activity with All · In · Out.
///
/// Phones get a honey title bar with Back and a bee. Wide windows keep Home's honey bar, with
/// Back to Profile over the page, and the activity in a column of its own once there is room.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  /// The desktop design's page.
  static const _pageMax = 1120.0;
  static const _columnGap = 20.0;

  /// From here (the page's width) the activity gets its own column.
  static const _twoColumnsFrom = 940.0;

  /// One column on a wide window, when there's no room for two.
  static const _oneColumnMax = 720.0;

  Future<void> _refresh(WidgetRef ref) async {
    try {
      await Future.wait([
        ref.refresh(walletProvider.future),
        ref.refresh(transactionsProvider.future),
        ref.read(sessionProvider.notifier).refreshMe(),
      ]);
    } catch (_) {
      // Whatever didn't load shows its own error.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(walletProvider);
    final me = ref.watch(meProvider);
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/profile');
      }
    }

    return HomeFrame(
      phoneHeader: HoneyPageBar(
        title: 'Honey wallet',
        onBack: back,
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 6),
            child: ExcludeSemantics(
              child: Bobbing(height: 4, child: Icon(Icons.emoji_nature_rounded, size: 24, color: HiveLook.propolis)),
            ),
          ),
        ],
      ),
      body: AsyncView(
        value: page,
        onRetry: () => ref.invalidate(walletProvider),
        builder: (w) {
          // The session's wallet follows live events; the page's may be a moment older.
          final wallet = me?.wallet ?? w.wallet;
          final tutor = me?.isTutor == true;
          final parts = _Parts(
            wallet: wallet,
            tutor: tutor,
            page: w,
            onCashOut: tutor && wallet.cashable > 0 ? () => context.push('/hive/cashout') : null,
          );
          return LayoutBuilder(
            builder: (context, box) =>
                isWide(context) ? _onWide(context, ref, parts, box.maxWidth, back) : _onPhone(context, ref, parts, box.maxWidth),
          );
        },
      ),
    );
  }

  /// Phones: one column under the honey, as the phone design stacks it.
  Widget _onPhone(BuildContext context, WidgetRef ref, _Parts parts, double width) {
    final side = math.max(14.0, (width - 640) / 2);
    return _scroller(
      ref,
      padding: EdgeInsets.fromLTRB(side, HomeFrame.topGap(context) + 4, side, 24),
      gap: 16,
      blocks: [
        Entrance(delay: const Duration(milliseconds: 100), child: parts.hero(wide: false)),
        Entrance(delay: const Duration(milliseconds: 200), child: parts.topup(wide: false)),
        Entrance(delay: const Duration(milliseconds: 300), child: parts.activity(wide: false)),
      ],
    );
  }

  /// Wide windows: Back to Profile, then the jar and the top-up beside the activity.
  Widget _onWide(BuildContext context, WidgetRef ref, _Parts parts, double width, VoidCallback back) {
    final two = width - 64 >= _twoColumnsFrom;
    final content = two ? math.min(_pageMax, width - 64) : math.min(_oneColumnMax, width - 56);
    final side = (width - content) / 2;
    final hero = Entrance(delay: const Duration(milliseconds: 150), child: parts.hero(wide: true));
    final topup = Entrance(delay: const Duration(milliseconds: 250), child: parts.topup(wide: true));
    final activity = Entrance(delay: const Duration(milliseconds: 300), child: parts.activity(wide: true));
    return _scroller(
      ref,
      padding: EdgeInsets.fromLTRB(side, HomeFrame.topGap(context) + 10, side, 40),
      gap: _columnGap,
      blocks: [
        Entrance(delay: const Duration(milliseconds: 100), child: _WideTitle(onBack: back)),
        if (two)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Column(children: [hero, const SizedBox(height: _columnGap), topup])),
              const SizedBox(width: _columnGap),
              Expanded(child: activity),
            ],
          )
        else ...[
          hero,
          topup,
          activity,
        ],
      ],
    );
  }

  Widget _scroller(WidgetRef ref, {required EdgeInsets padding, required double gap, required List<Widget> blocks}) {
    return RefreshIndicator(
      color: HiveLook.propolis,
      backgroundColor: HiveLook.honey,
      onRefresh: () => _refresh(ref),
      child: ListView(
        key: const ValueKey('wallet-scroll'),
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

/// The wallet's pieces, in either design.
class _Parts {
  const _Parts({required this.wallet, required this.tutor, required this.page, required this.onCashOut});

  final WalletState wallet;
  final bool tutor;
  final WalletPage page;
  final VoidCallback? onCashOut;

  Widget hero({required bool wide}) => WalletHero(wallet: wallet, tutor: tutor, wide: wide, onCashOut: onCashOut);

  Widget topup({required bool wide}) => TopupCard(options: page.options, pending: page.pending, wide: wide);

  Widget activity({required bool wide}) => ActivityCard(wide: wide);
}

/// Wide windows: Back, and "Honey wallet" under "Profile".
class _WideTitle extends StatelessWidget {
  const _WideTitle({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Row(
      children: [
        IconButton(
          tooltip: 'Back to Profile',
          onPressed: onBack,
          style: IconButton.styleFrom(
            backgroundColor: look.card,
            foregroundColor: look.ink,
            fixedSize: const Size(40, 40),
            minimumSize: const Size(40, 40),
            padding: EdgeInsets.zero,
            side: BorderSide(color: look.line),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.arrow_back_rounded, size: 21),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Profile', style: TextStyle(fontSize: 12, color: look.muted)),
              Semantics(header: true, child: Text('Honey wallet', style: hiveTitle(26, color: look.ink, height: 1.1))),
            ],
          ),
        ),
      ],
    );
  }
}
