import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_look.dart';
import '../profile/profile_parts.dart';

/// The parts of the Honey wallet (the Honey wallet design, phone and desktop): the dark card with
/// the honey jar, the GCash top-up, and the recent activity.

/// Amounts that line up.
const _tabular = [FontFeature.tabularFigures()];

const _honeyEase = Cubic(0.2, 0.8, 0.2, 1);

// ---------------------------------------------------------------------------------------------
// The dark card

/// Your Honey: the jar filling with it, the balance, and on a tutor's wallet what is ready to
/// cash out, what is on its way to GCash, and Cash out.
class WalletHero extends StatelessWidget {
  const WalletHero({super.key, required this.wallet, required this.tutor, required this.wide, this.onCashOut});

  final WalletState wallet;

  /// Tutors earn Honey they can cash out.
  final bool tutor;
  final bool wide;

  /// Shown while there is Honey ready to cash out.
  final VoidCallback? onCashOut;

  static const List<CardGlow> _phoneGlows = [(0.2, 0, 0.7, 0.8, Color(0x52FFC24A), 0.7)];
  static const List<CardGlow> _wideGlows = [(0.2, 0, 0.6, 0.9, Color(0x52FFC24A), 0.7)];
  static const List<CardDrift> _phoneDrifts = [
    (0.78, 0.08, 30, 35, Color(0x1FF5A524), 9, 0),
    (0.88, 0.44, 40, 46, Color(0x12F5A524), 11, 2),
  ];
  static const List<CardDrift> _wideDrifts = [
    (0.72, 0.10, 34, 39, Color(0x1FF5A524), 9, 0),
    (0.90, 0.56, 52, 60, Color(0x12F5A524), 11, 2),
  ];
  static const List<CardSpark> _phoneSparks = [(0.62, 0.30, 3, Color(0xFFFFE7B0), 3.2, 0.6)];
  static const List<CardSpark> _wideSparks = [
    (0.60, 0.80, 4, Color(0xFFFFD27A), 2.6, 0),
    (0.84, 0.26, 3, Color(0xFFFFE7B0), 3.2, 0.6),
  ];

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final jar = Entrance(
      pop: true,
      delay: const Duration(milliseconds: 250),
      child: HoneyJar(balance: wallet.balance, width: wide ? 120 : 88),
    );
    final label = Text(
      'Your Honey',
      style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w500, color: HiveLook.honeyBright),
    );
    final amount = Row(
      children: [
        Hex(width: wide ? 26 : 20, height: wide ? 30 : 23, color: HiveLook.honey),
        SizedBox(width: wide ? 10 : 8),
        Flexible(child: _PoppingBalance(balance: wallet.balance, size: wide ? 46 : 40)),
      ],
    );
    final stats = !tutor
        ? null
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _HeroStat(label: 'Ready to cash out', honey: wallet.cashable)),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeroStat(
                    label: wide ? 'On the way to GCash' : 'To GCash',
                    honey: wallet.cashoutHeld,
                    moving: wallet.cashoutHeld > 0,
                  ),
                ),
              ],
            ),
          );
    final cashOut = onCashOut == null ? null : _CashOutButton(honey: wallet.cashable, wide: wide, onPressed: onCashOut!);

    final content = wide
        ? Row(
            children: [
              jar,
              const SizedBox(width: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label,
                    const SizedBox(height: 8),
                    amount,
                    if (stats != null) ...[const SizedBox(height: 14), stats],
                    if (cashOut != null) ...[const SizedBox(height: 12), cashOut],
                  ],
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  jar,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, const SizedBox(height: 4), amount]),
                  ),
                ],
              ),
              if (stats != null) ...[const SizedBox(height: 14), stats],
              if (cashOut != null) ...[const SizedBox(height: 14), cashOut],
            ],
          );

    return Container(
      decoration: darkCardDecoration(look, wide: wide),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: DarkCardBackdrop(
              glows: wide ? _wideGlows : _phoneGlows,
              drifts: wide ? _wideDrifts : _phoneDrifts,
              sparks: wide ? _wideSparks : _phoneSparks,
            ),
          ),
          Padding(padding: wide ? const EdgeInsets.all(24) : const EdgeInsets.symmetric(horizontal: 18, vertical: 20), child: content),
        ],
      ),
    );
  }
}

/// The balance, which swells for a moment when it changes.
class _PoppingBalance extends StatefulWidget {
  const _PoppingBalance({required this.balance, required this.size});

  final int balance;
  final double size;

  @override
  State<_PoppingBalance> createState() => _PoppingBalanceState();
}

class _PoppingBalanceState extends State<_PoppingBalance> with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));

  @override
  void didUpdateWidget(_PoppingBalance old) {
    super.didUpdateWidget(old);
    if (old.balance != widget.balance && !MediaQuery.disableAnimationsOf(context)) _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        HiveFormat.count(widget.balance),
        key: const ValueKey('wallet-balance'),
        semanticsLabel: HiveFormat.honey(widget.balance),
        maxLines: 1,
        style: hiveTitle(widget.size, color: Colors.white, height: 1).copyWith(fontFeatures: _tabular),
      ),
    );
    return AnimatedBuilder(
      animation: _pop,
      child: text,
      builder: (context, child) => Transform.scale(
        scale: _pop.isAnimating ? keyframes(_pop.value, const [0, 0.4, 1], const [1, 1.12, 1], Curves.easeInOut) : 1,
        child: child,
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.honey, this.moving = false});

  final String label;
  final int honey;

  /// Something is on its way: the arc beside the label turns.
  final bool moving;

  static const _labelColor = Color(0xFFC9BBA0);

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                if (moving) ...[const SpinnerArc(size: 11, color: _labelColor, period: 3), const SizedBox(width: 4)],
                Flexible(child: Text(label, style: const TextStyle(fontSize: 11, color: _labelColor, height: 1.3))),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              HiveFormat.honey(honey),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white, fontFeatures: _tabular),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashOutButton extends StatelessWidget {
  const _CashOutButton({required this.honey, required this.wide, required this.onPressed});

  final int honey;
  final bool wide;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const ValueKey('wallet-cashout'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: HiveLook.honeyBright,
        side: BorderSide(color: HiveLook.honeyBright.withValues(alpha: 0.4)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        minimumSize: Size(0, wide ? 40 : 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
      icon: const Icon(Icons.north_east_rounded, size: 18),
      label: Text('Cash out ${HiveFormat.honey(honey)}'),
    );
  }
}

/// A turning arc: something on its way.
class SpinnerArc extends StatelessWidget {
  const SpinnerArc({super.key, required this.size, required this.color, this.period = 1});

  final double size;
  final Color color;

  /// Seconds a turn takes.
  final double period;

  @override
  Widget build(BuildContext context) {
    final arc = CustomPaint(size: Size.square(size), painter: _ArcPainter(color));
    return ExcludeSemantics(
      child: Ticking(
        builder: (context, seconds) => seconds == null
            ? arc
            : ValueListenableBuilder<double>(
                valueListenable: seconds,
                child: arc,
                builder: (context, s, child) => Transform.rotate(angle: 2 * math.pi * (s % period) / period, child: child),
              ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.14;
    canvas.drawArc(
      (Offset.zero & size).deflate(stroke / 2 + size.width * 0.06),
      -math.pi / 2,
      math.pi * 1.5,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.color != color;
}

// ---------------------------------------------------------------------------------------------
// The honey jar

/// A honey hexagon filled with honey to your balance (full at 600), its surface turning slowly,
/// bubbles rising through it. It fills up when it appears and rises or sinks as the balance
/// changes; still when the system asks for less motion.
class HoneyJar extends StatefulWidget {
  const HoneyJar({super.key, required this.balance, required this.width});

  final int balance;
  final double width;

  /// The balance that fills the jar to the top.
  static const fullAt = 600;

  @override
  State<HoneyJar> createState() => _HoneyJarState();
}

class _HoneyJarState extends State<HoneyJar> with SingleTickerProviderStateMixin {
  /// The first fill: after 0.4 s, 1.6 s long (the back wave starts 0.1 s later).
  late final AnimationController _fill = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _fill.value = 1;
    } else if (_fill.status == AnimationStatus.dismissed) {
      _fill.forward();
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final big = widget.width >= 100;
    final level = (widget.balance / HoneyJar.fullAt).clamp(0.08, 0.92);
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        height: widget.width * 1.15,
        child: RepaintBoundary(
          child: Ticking(
            builder: (context, seconds) => TweenAnimationBuilder<double>(
              tween: Tween(end: level),
              duration: const Duration(milliseconds: 900),
              curve: _honeyEase,
              builder: (context, level, _) => CustomPaint(
                painter: _JarPainter(seconds: seconds, fill: _fill, level: level, big: big),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A bubble: across (share of the jar), up from the bottom (px), size, period and delay.
typedef _Bubble = (double x, double bottom, double size, double period, double delay, double alpha);

class _JarPainter extends CustomPainter {
  _JarPainter({required this.seconds, required this.fill, required this.level, required this.big})
    : super(repaint: Listenable.merge([fill, ?seconds]));

  final ValueListenable<double>? seconds;
  final Animation<double> fill;

  /// How full (0–1).
  final double level;
  final bool big;

  static const _inside = Color(0xFF3A2B1C);
  static const _front = Color(0xFFF7AE2E);
  static const _phoneBubbles = <_Bubble>[(0.30, 6, 5, 3, 1.2, 0.6), (0.58, 5, 4, 3.6, 2, 0.6)];
  static const _wideBubbles = <_Bubble>[(0.30, 8, 6, 3, 1.2, 0.6), (0.58, 6, 4, 3.6, 2, 0.6), (0.44, 10, 5, 2.8, 2.6, 0.5)];

  /// The first fill's progress for a wave that starts [delay] seconds in.
  double _filled(double delay) => _honeyEase.transform(((fill.value * 2.1 - delay) / 1.6).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(hexagonPath(size), Paint()..color = HiveLook.honey);
    final inset = big ? 5.0 : 4.0;
    final inner = Size(size.width - 2 * inset, size.height - 2 * inset);
    final w = inner.width;
    final h = inner.height;
    final s = seconds?.value ?? 0;

    canvas.save();
    canvas.translate(inset, inset);
    canvas.clipPath(hexagonPath(inner));
    canvas.drawRect(Offset.zero & inner, Paint()..color = _inside);

    // Each wave is a huge rounded square (twice the jar) turning about its centre; its top edge
    // is the surface.
    final box = Rect.fromCenter(center: Offset.zero, width: 2 * w, height: 2 * h);
    void wave(double top, double turns, Paint paint) {
      canvas.save();
      canvas.translate(w / 2, top + h);
      canvas.rotate(2 * math.pi * turns);
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.elliptical(0.84 * w, 0.84 * h)), paint);
      canvas.restore();
    }

    wave(h - h * level * _filled(0.4), s / 7, Paint()..color = _front);
    wave(
      h - h * (level - 0.04) * _filled(0.5),
      -s / 9,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xE6FFC24A), Color(0xE6E8890C)],
          stops: [0, 0.4],
        ).createShader(box),
    );

    if (seconds != null) {
      final rise = big ? 70.0 : 60.0;
      for (final (x, bottom, d, period, delay, alpha) in big ? _wideBubbles : _phoneBubbles) {
        if (s < delay) continue;
        final p = ((s - delay) % period) / period;
        final eased = Curves.easeOut.transform(p);
        final opacity = keyframes(p, const [0, 0.2, 1], const [0, 0.8, 0], Curves.easeOut);
        canvas.drawCircle(
          Offset(w * x + d / 2, h - bottom - d / 2 - rise * eased),
          d / 2 * (0.5 + 0.5 * eased),
          Paint()..color = Colors.white.withValues(alpha: alpha * opacity),
        );
      }
    }

    // The glint on the glass.
    final glint = Size(big ? 12 : 9, big ? 38 : 28);
    canvas.save();
    canvas.translate(w * 0.18 + glint.width / 2, h * 0.18 + glint.height / 2);
    canvas.rotate(18 * math.pi / 180);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: glint.width, height: glint.height), Radius.circular(big ? 8 : 6)),
      Paint()..color = Colors.white.withValues(alpha: 0.18),
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_JarPainter old) => old.level != level || old.big != big || old.seconds != seconds || old.fill != fill;
}

// ---------------------------------------------------------------------------------------------
// Cards

/// A white card of the wallet.
class _WalletCard extends StatelessWidget {
  const _WalletCard({required this.wide, required this.gap, required this.children});

  final bool wide;
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: EdgeInsets.all(wide ? 20 : 16),
      decoration: BoxDecoration(color: look.card, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            children[i],
          ],
        ],
      ),
    );
  }
}

TextStyle _cardTitle(HiveLook look, bool wide) => hiveTitle(wide ? 17 : 16, color: look.ink);

TextStyle _small(HiveLook look, bool wide, {Color? color}) => TextStyle(fontSize: wide ? 12 : 11, color: color ?? look.muted, height: 1.35);

// ---------------------------------------------------------------------------------------------
// Top up

enum _PayStep { choosing, starting, waiting, added }

/// Top up with GCash: the packs, another amount, what you get, and Pay. Paying opens GCash;
/// the card then waits for GCash (asking the server every few seconds, and as soon as the app
/// comes back), and says how much Honey was added. A top-up still waiting from before is picked
/// up again when the wallet opens.
class TopupCard extends ConsumerStatefulWidget {
  const TopupCard({super.key, required this.options, required this.pending, required this.wide});

  final TopupOptions options;

  /// Top-ups still waiting for GCash.
  final List<Topup> pending;
  final bool wide;

  @override
  ConsumerState<TopupCard> createState() => _TopupCardState();
}

class _TopupCardState extends ConsumerState<TopupCard> {
  static const _checkEvery = Duration(seconds: 4);
  static const _addedFor = Duration(milliseconds: 2600);

  late int _pack = math.min(1, widget.options.packs.length - 1);
  final _other = TextEditingController();
  _PayStep _step = _PayStep.choosing;

  /// The top-up waiting for GCash.
  Topup? _topup;
  int _added = 0;

  /// Every top-up this card has waited for: it never picks one up twice.
  final _followed = <String>{};
  Timer? _poll;
  Timer? _done;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _check);
    _pickUp();
  }

  @override
  void didUpdateWidget(TopupCard old) {
    super.didUpdateWidget(old);
    if (old.pending != widget.pending) _pickUp();
    if (_pack >= widget.options.packs.length) _pack = widget.options.packs.length - 1;
  }

  @override
  void dispose() {
    _poll?.cancel();
    _done?.cancel();
    _life.dispose();
    _other.dispose();
    super.dispose();
  }

  /// The newest top-up still waiting that this card hasn't waited for yet. Called where a build
  /// follows anyway (initState, didUpdateWidget).
  void _pickUp() {
    if (_step != _PayStep.choosing) return;
    final waiting = widget.pending.where((t) => t.waiting && !_followed.contains(t.reference)).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    if (waiting.isNotEmpty) _follow(waiting.first);
  }

  /// Waits for [topup]; the caller rebuilds.
  void _follow(Topup topup) {
    _followed.add(topup.reference);
    _done?.cancel();
    _poll?.cancel();
    _poll = Timer.periodic(_checkEvery, (_) => _check());
    _step = _PayStep.waiting;
    _topup = topup;
  }

  Future<void> _check() async {
    final waiting = _topup;
    if (waiting == null || _step != _PayStep.waiting) return;
    try {
      final res = await ref.read(apiProvider).get('/wallet/topups/${waiting.reference}');
      final topup = Topup.fromJson(res.obj('topup'));
      if (!mounted || _topup?.reference != topup.reference) return;
      if (topup.paid) {
        _honeyAdded(topup);
      } else if (topup.waiting) {
        setState(() => _topup = topup);
      } else {
        _stopWaiting();
        showMessage(
          context,
          topup.status == 'expired'
              ? 'That GCash checkout timed out. No money was taken.'
              : topup.failureReason ?? 'The GCash payment didn’t go through. No money was taken.',
        );
      }
    } catch (_) {
      // The next check tries again.
    }
  }

  void _honeyAdded(Topup topup) {
    _poll?.cancel();
    setState(() {
      _step = _PayStep.added;
      _added = topup.honey;
      _topup = null;
    });
    unawaited(ref.read(sessionProvider.notifier).refreshMe());
    ref.invalidate(walletProvider);
    ref.invalidate(transactionsProvider);
    _done = Timer(_addedFor, () {
      if (mounted) setState(() => _step = _PayStep.choosing);
    });
  }

  void _stopWaiting() {
    _poll?.cancel();
    setState(() {
      _step = _PayStep.choosing;
      _topup = null;
    });
  }

  Future<void> _pay(int pesos) async {
    setState(() => _step = _PayStep.starting);
    try {
      final res = await ref.read(apiProvider).post('/wallet/topups', body: {'pesos': pesos});
      final topup = Topup.fromJson(res.obj('topup'));
      if (!mounted) return;
      setState(() => _follow(topup));
      await _openGcash(topup);
    } catch (e) {
      if (!mounted) return;
      setState(() => _step = _PayStep.choosing);
      showError(context, e);
    }
  }

  Future<void> _openGcash(Topup topup) async {
    final url = topup.checkoutUrl;
    if (url == null) return;
    final opened = await ref.read(urlOpenerProvider)(Uri.parse(url));
    if (!opened && mounted) showMessage(context, 'Couldn’t open GCash. Use Open GCash again.');
  }

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final o = widget.options;
    final wide = widget.wide;
    final typed = _other.text.isNotEmpty;
    final pesos = typed ? int.tryParse(_other.text) ?? 0 : (_pack >= 0 ? o.packs[_pack].pesos : 0);
    final ok = pesos > 0 && o.problemWith(pesos) == null;
    final header = _TopupHeader(rate: o.honeyPer100Pesos, wide: wide);
    if (!o.available) {
      return _WalletCard(
        wide: wide,
        gap: 14,
        children: [
          header,
          const InfoStrip(text: 'GCash top-ups aren’t available right now. Please try again later.', icon: Icons.cloud_off_rounded),
        ],
      );
    }

    String whole(int p) => '₱${HiveFormat.count(p)}';
    final wrong = typed && !ok;
    final hint = wrong
        ? wide
              ? 'Enter ${HiveFormat.pesos(o.minPesos)} to ${HiveFormat.pesos(o.maxPesos)}, in steps of ${HiveFormat.pesos(o.stepPesos)}'
              : 'Enter ${whole(o.minPesos)} to ${whole(o.maxPesos)}, in steps of ${whole(o.stepPesos)}'
        : 'From ${HiveFormat.pesos(o.minPesos)} to ${HiveFormat.pesos(o.maxPesos)}, in steps of ${HiveFormat.pesos(o.stepPesos)}';

    final action = switch (_step) {
      _PayStep.choosing => _PayButton(
        key: const ValueKey('topup-pay'),
        label: ok ? 'Pay ${HiveFormat.pesos(pesos)} with GCash' : 'Choose an amount',
        onPressed: ok ? () => _pay(pesos) : null,
      ),
      _PayStep.starting || _PayStep.waiting => Entrance(key: const ValueKey('topup-waiting'), child: _WaitingBox(wide: wide)),
      _PayStep.added => Entrance(
        key: const ValueKey('topup-added'),
        pop: true,
        child: _AddedBox(text: wide ? '+${HiveFormat.honey(_added)} added to your wallet' : '+${HiveFormat.honey(_added)} added'),
      ),
    };

    return _WalletCard(
      wide: wide,
      gap: wide ? 14 : 12,
      children: [
        header,
        _Packs(
          packs: o.packs,
          selected: typed ? -1 : _pack,
          onSelect: (i) => setState(() {
            _pack = i;
            _other.clear();
          }),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _AmountField(controller: _other, border: typed ? (ok ? HiveLook.honey : HiveLook.red) : look.line, onChanged: () => setState(() {})),
            const SizedBox(height: 6),
            Semantics(
              liveRegion: wrong,
              child: Text(hint, style: _small(look, wide, color: wrong ? readableOn(HiveLook.bellRed, look.card) : null)),
            ),
          ],
        ),
        _YouGet(honey: ok ? o.honeyFor(pesos) : 0, wide: wide),
        action,
        if (_step == _PayStep.waiting && _topup != null)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              if (_topup!.checkoutUrl != null)
                TextButton(
                  key: const ValueKey('topup-reopen'),
                  style: TextButton.styleFrom(foregroundColor: look.link),
                  onPressed: () => _openGcash(_topup!),
                  child: const Text('Open GCash again'),
                ),
              TextButton(
                key: const ValueKey('topup-restart'),
                style: TextButton.styleFrom(foregroundColor: look.link),
                onPressed: _stopWaiting,
                child: const Text('Choose another amount'),
              ),
            ],
          ),
        Text(
          'You’ll finish paying in GCash. Honey is added as soon as GCash confirms.',
          textAlign: TextAlign.center,
          style: _small(look, wide).copyWith(height: 1.4),
        ),
      ],
    );
  }
}

class _TopupHeader extends StatelessWidget {
  const _TopupHeader({required this.rate, required this.wide});

  final int rate;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Row(
      children: [
        Hex(
          width: wide ? 34 : 32,
          height: wide ? 39 : 37,
          color: PlaceTint.honey.bg(look),
          child: Icon(Icons.add_card_rounded, size: wide ? 19 : 18, color: PlaceTint.honey.fg(look)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text('Top up with GCash', style: _cardTitle(look, wide))),
              Text('$rate Honey per ₱100', style: _small(look, wide)),
            ],
          ),
        ),
      ],
    );
  }
}

/// The packs: four across with a row of hexagons on top when there's room, else two across.
/// The second is marked Popular.
class _Packs extends StatelessWidget {
  const _Packs({required this.packs, required this.selected, required this.onSelect});

  final List<TopupPack> packs;

  /// The chosen pack, or -1 while another amount is typed.
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final upright = box.maxWidth >= 440;
        final columns = upright ? 4 : 2;
        const gap = 8.0;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Padding(
          // Room for Popular above the first row.
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: gap,
            runSpacing: upright ? gap : gap + 4,
            children: [
              for (var i = 0; i < packs.length; i++)
                SizedBox(
                  width: width,
                  child: Entrance(
                    pop: true,
                    delay: Duration(milliseconds: 300 + 60 * i),
                    child: _PackTile(
                      key: ValueKey('pack-${packs[i].pesos}'),
                      pack: packs[i],
                      cells: math.min(i + 1, 5),
                      upright: upright,
                      popular: i == 1,
                      selected: i == selected,
                      onTap: () => onSelect(i),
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

class _PackTile extends StatefulWidget {
  const _PackTile({
    super.key,
    required this.pack,
    required this.cells,
    required this.upright,
    required this.popular,
    required this.selected,
    required this.onTap,
  });

  final TopupPack pack;

  /// Hexagons on top of an upright tile: more for the bigger packs.
  final int cells;
  final bool upright;
  final bool popular;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PackTile> createState() => _PackTileState();
}

class _PackTileState extends State<_PackTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final selected = widget.selected;
    final upright = widget.upright;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: selected ? HiveLook.honey : look.line, width: 2),
    );
    final honey = Text(
      HiveFormat.count(widget.pack.honey),
      style: hiveTitle(upright ? 20 : 18, color: look.ink, height: 1.1).copyWith(fontFeatures: _tabular),
    );
    final pesos = Text(HiveFormat.pesos(widget.pack.pesos), style: TextStyle(fontSize: 12, color: look.muted));
    final inside = upright
        ? Padding(
            padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
            child: Column(
              children: [
                SizedBox(
                  height: 18,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < widget.cells; i++) ...[
                        if (i > 0) const SizedBox(width: 2),
                        const Hex(width: 12, height: 14, color: HiveLook.honey),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                honey,
                const SizedBox(height: 6),
                pesos,
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Hex(width: 26, height: 30, color: HiveLook.honey),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [honey, pesos])),
              ],
            ),
          );
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: look.selectedFill, borderRadius: BorderRadius.circular(6)),
      child: Text(
        'POPULAR',
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 0.45, color: look.selectedText, height: 1.3),
      ),
    );
    final label = '${HiveFormat.pesos(widget.pack.pesos)} for ${HiveFormat.honey(widget.pack.honey)}${widget.popular ? ', popular' : ''}';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        transform: Matrix4.translationValues(0, _hover && upright ? -2 : 0, 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: selected ? look.soft : look.card,
              shape: shape,
              child: InkWell(
                customBorder: shape,
                onTap: widget.onTap,
                onHover: (h) => setState(() => _hover = h),
                child: inside,
              ),
            ),
            if (widget.popular)
              upright
                  ? Positioned(top: -9, left: 0, right: 0, child: Center(child: badge))
                  : Positioned(top: -9, right: 10, child: badge),
          ],
        ),
      ),
    );
  }
}

/// "₱ Another amount", in whole pesos.
class _AmountField extends StatelessWidget {
  const _AmountField({required this.controller, required this.border, required this.onChanged});

  final TextEditingController controller;
  final Color border;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: look.page, border: Border.all(color: border, width: 2), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          ExcludeSemantics(child: Text('₱', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.muted))),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('topup-amount'),
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              onChanged: (_) => onChanged(),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: look.ink),
              decoration: InputDecoration.collapsed(
                hintText: 'Another amount',
                hintStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: look.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _YouGet extends StatelessWidget {
  const _YouGet({required this.honey, required this.wide});

  final int honey;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: look.softer, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Text('You get', style: TextStyle(fontSize: 13, color: look.inkSoft)),
            const Spacer(),
            Hex(width: wide ? 14 : 13, height: wide ? 16 : 15, color: HiveLook.honey),
            const SizedBox(width: 6),
            Text(
              HiveFormat.honey(honey),
              key: const ValueKey('topup-get'),
              style: TextStyle(fontSize: wide ? 18 : 17, fontWeight: FontWeight.w700, color: look.ink, fontFeatures: _tabular),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Pay ₱200.00 with GCash" in GCash blue.
class _PayButton extends StatelessWidget {
  const _PayButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x400070E0), blurRadius: 20, offset: Offset(0, 8))],
      ),
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: HiveColors.gcashBlue,
          foregroundColor: Colors.white,
          disabledBackgroundColor: look.dark ? const Color(0xFF26415F) : const Color(0xFFA9C9F0),
          disabledForegroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        icon: const Icon(Icons.account_balance_wallet_rounded, size: 20),
        label: Text(label),
      ),
    );
  }
}

class _WaitingBox extends StatelessWidget {
  const _WaitingBox({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final color = look.dark ? const Color(0xFF9CC8FF) : const Color(0xFF0B5CC0);
    return Semantics(
      liveRegion: true,
      child: Container(
        height: 52,
        decoration: BoxDecoration(color: look.dark ? const Color(0xFF1B2D45) : const Color(0xFFE8F2FE), borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SpinnerArc(size: 20, color: color),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                wide ? 'Waiting for GCash to confirm…' : 'Waiting for GCash…',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddedBox extends StatelessWidget {
  const _AddedBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        height: 52,
        decoration: BoxDecoration(color: look.greenSoft, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_circle_rounded, size: 21, color: look.green),
            const SizedBox(width: 8),
            Flexible(child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: look.green))),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Recent activity

enum _Flow { all, incoming, outgoing }

/// The latest Honey in and out, with what came in and went out altogether, and All · In · Out.
class ActivityCard extends ConsumerStatefulWidget {
  const ActivityCard({super.key, required this.wide});

  final bool wide;

  @override
  ConsumerState<ActivityCard> createState() => _ActivityCardState();
}

class _ActivityCardState extends ConsumerState<ActivityCard> {
  _Flow _flow = _Flow.all;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final wide = widget.wide;
    final txs = ref.watch(transactionsProvider);
    final items = txs.value?.items;
    final cameIn = items?.where((t) => t.amount > 0).fold<int>(0, (sum, t) => sum + t.amount) ?? 0;
    final wentOut = items?.where((t) => t.amount < 0).fold<int>(0, (sum, t) => sum - t.amount) ?? 0;

    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text('Recent activity', style: _cardTitle(look, wide))),
              if (items != null && items.isNotEmpty)
                Text(
                  '+${HiveFormat.count(cameIn)} in · −${HiveFormat.count(wentOut)} out',
                  key: const ValueKey('activity-summary'),
                  style: _small(look, wide),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _FlowFilter(value: _flow, wide: wide, onChanged: (f) => setState(() => _flow = f)),
      ],
    );

    return _WalletCard(
      wide: wide,
      gap: wide ? 12 : 10,
      children: [
        header,
        AsyncView(
          value: txs,
          onRetry: () => ref.invalidate(transactionsProvider),
          loading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: SpinnerArc(size: 24, color: look.muted)),
          ),
          builder: (page) {
            final shown = [
              for (final t in page.items)
                if (switch (_flow) {
                  _Flow.all => true,
                  _Flow.incoming => t.amount > 0,
                  _Flow.outgoing => t.amount < 0,
                })
                  t,
            ];
            if (shown.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  page.items.isEmpty
                      ? 'Your Honey activity shows here.'
                      : _flow == _Flow.incoming
                      ? 'No Honey came in lately.'
                      : 'No Honey went out lately.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: look.muted),
                ),
              );
            }
            return Column(
              children: [
                for (var i = 0; i < shown.length; i++)
                  Entrance(
                    key: ValueKey(shown[i].id),
                    delay: Duration(milliseconds: 350 + 50 * math.min(i, 8)),
                    child: _TxRow(tx: shown[i], wide: wide, last: i == shown.length - 1),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _FlowFilter extends StatelessWidget {
  const _FlowFilter({required this.value, required this.wide, required this.onChanged});

  final _Flow value;
  final bool wide;
  final ValueChanged<_Flow> onChanged;

  static const _parts = [(_Flow.all, 'All', 'activity-all'), (_Flow.incoming, 'In', 'activity-in'), (_Flow.outgoing, 'Out', 'activity-out')];

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: look.softer, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(11)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (flow, label, key) in _parts) ...[
            if (flow != _Flow.all) const SizedBox(width: 2),
            Semantics(
              button: true,
              selected: flow == value,
              child: Material(
                key: ValueKey(key),
                color: flow == value ? look.selectedFill : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onChanged(flow),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: wide ? 11 : 10, vertical: 6),
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: flow == value ? look.selectedText : look.inkSoft),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One movement of Honey: what it was, when, the note, the amount and the balance after it.
class _TxRow extends StatelessWidget {
  const _TxRow({required this.tx, required this.wide, required this.last});

  final HoneyTx tx;
  final bool wide;
  final bool last;

  static const _inTile = Color(0xFFD7F0E3);
  static const _inIcon = Color(0xFF1E6E4A);
  static const _inAmount = Color(0xFF1E8A5C);
  static const _outTile = Color(0xFFFBDCD5);
  static const _outIcon = Color(0xFFC9442F);
  static const _outAmount = Color(0xFFC42B30);

  static IconData _icon(HoneyTx t) => switch (t.type) {
    'topup' => Icons.payments_rounded,
    'booking_payment' => Icons.event_available_rounded,
    'booking_refund' => Icons.replay_rounded,
    'earning' => Icons.school_rounded,
    'cashout_hold' => Icons.north_east_rounded,
    'cashout_paid' => Icons.task_alt_rounded,
    'cashout_returned' => Icons.south_west_rounded,
    'admin_adjust' => Icons.tune_rounded,
    'opening_balance' => Icons.history_rounded,
    _ => t.amount < 0 ? Icons.north_east_rounded : Icons.south_west_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final amount = tx.amount;
    final (Color tile, Color icon, Color figure) = switch (amount) {
      > 0 => (_inTile, _inIcon, _inAmount),
      < 0 => (_outTile, _outIcon, _outAmount),
      _ => (PlaceTint.honey.pale, PlaceTint.honey.deep, look.muted),
    };
    final when = HiveFormat.dateTime(tx.createdAt);
    final note = tx.note;
    final sign = amount > 0 ? '+' : (amount < 0 ? '−' : '');
    final muted = _small(look, wide);
    return MergeSemantics(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: wide ? 12 : 11, horizontal: wide ? 4 : 0),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: look.lineSoft))),
        child: Row(
          children: [
            Hex(
              width: wide ? 36 : 32,
              height: wide ? 41 : 37,
              color: look.dark ? Color.alphaBlend(figure.withValues(alpha: 0.3), look.card) : tile,
              child: Icon(_icon(tx), size: wide ? 19 : 17, color: look.dark ? tile : icon),
            ),
            SizedBox(width: wide ? 12 : 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tx.label, style: TextStyle(fontSize: wide ? 14 : 13, fontWeight: FontWeight.w500, color: look.ink)),
                  if (wide)
                    Text([when, ?note].join(' · '), style: muted.copyWith(height: 1.4))
                  else ...[
                    Text(when, style: muted),
                    if (note != null) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$sign${HiveFormat.count(amount.abs())}',
                  semanticsLabel: amount < 0 ? '${HiveFormat.honey(-amount)} out' : '${HiveFormat.honey(amount)} in',
                  style: TextStyle(
                    fontSize: wide ? 15 : 14,
                    fontWeight: FontWeight.w700,
                    color: readableOn(figure, look.card),
                    fontFeatures: _tabular,
                  ),
                ),
                Text(
                  '${wide ? 'Balance' : 'Bal'} ${HiveFormat.count(tx.balanceAfter)}',
                  semanticsLabel: 'Balance ${HiveFormat.honey(tx.balanceAfter)}',
                  style: TextStyle(fontSize: wide ? 11 : 10, color: look.muted, fontFeatures: _tabular),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
