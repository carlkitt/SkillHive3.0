import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_3d.dart';
import '../../widgets/hive_look.dart';

/// The "SkillHive — Log in" design: a warm honey night with honey dripping from the top, a hive
/// with a bee circling it, and the form on a glassy card (Windows) or a sheet (phones).

// The night's colours.
const _night = Color(0xFF1A1107);
const _cream = Color(0xFFFFE7B0);
const _pollen = Color(0xFFFFD27A);
const _muted = Color(0xFFC9BBA0);
const _soft = Color(0xFFE6D9C2);
const _faint = Color(0xFFB9A888);
const _hint = Color(0xFFA89878);
const _errorText = Color(0xFFFFB8B8);

enum _Missing { none, username, password }

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _done = false;
  bool _hidden = true;
  String? _error;
  _Missing _missing = _Missing.none;
  int _shakes = 0;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _done) return;
    final username = _username.text.trim();
    if (username.isEmpty || _password.text.isEmpty) {
      setState(() {
        _missing = username.isEmpty ? _Missing.username : _Missing.password;
        _error = username.isEmpty ? 'Enter your username to continue.' : 'Enter your password to continue.';
        _shakes++;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _missing = _Missing.none;
    });
    try {
      await ref.read(sessionProvider.notifier).login(username, _password.text);
      if (mounted) setState(() => _done = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Typing again clears the last complaint.
  void _edited(String _) {
    if (_error != null || _missing != _Missing.none) {
      setState(() {
        _error = null;
        _missing = _Missing.none;
      });
    }
  }

  void _guest() => ref.read(sessionProvider.notifier).browseAsGuest();
  void _signUp() => context.push('/signup');
  void _checkSignUp() => context.push('/signup/status');

  void _forgot() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF2E2110),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: Color(0x47FFC24A))),
        icon: const Icon(Icons.lock_reset_rounded, color: HiveLook.honeyBright),
        title: Text('Forgot your password?', style: hiveTitle(22, color: Colors.white, weight: FontWeight.w800)),
        content: Text(
          'Ask a SkillHive admin to reset it. You’ll get a temporary password: log in with it, then choose a new one.',
          style: hiveText(14, weight: FontWeight.w500, color: _soft, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(foregroundColor: HiveLook.honeyBright, textStyle: hiveText(15, weight: FontWeight.w700)),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: _night,
        body: AutofillGroup(child: wide ? _wide() : _phone()),
      ),
    );
  }

  // -------------------------------------------------------------------------------------------
  // Windows: the story and the hive on the left, the card on the right

  Widget _wide() {
    return Stack(
      children: [
        const Positioned.fill(child: _Night(phone: false)),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth, h = box.maxHeight;
              final padX = (w * 0.06).clamp(24.0, 96.0);
              final padTop = (h * 0.09).clamp(70.0, 110.0);
              final gap = (w * 0.05).clamp(24.0, 80.0);
              final cardWidth = (w - 2 * padX - gap).clamp(340.0, 420.0);
              // Room for the card with an error under its fields, and for the badge above it.
              final rowHeight = math.max(h - padTop - 40, 660.0);
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(padX, padTop, padX, 40),
                child: SizedBox(
                  height: rowHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _story(headline: (w * 0.036).clamp(32.0, 56.0), headlineGap: (h * 0.04).clamp(18.0, 40.0))),
                      SizedBox(width: gap),
                      SizedBox(
                        width: cardWidth,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Entrance(delay: const Duration(milliseconds: 300), child: _card()),
                            const SizedBox(height: 18),
                            _cardLinks(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const Positioned(left: 0, right: 0, top: 0, child: _HoneyTop(phone: false, band: 22)),
      ],
    );
  }

  /// The logo, the headline and what SkillHive is for, over the hive.
  Widget _story({required double headline, required double headlineGap}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -60,
          right: -60,
          top: -60,
          bottom: -30,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 10,
                height: 160,
                child: LayoutBuilder(
                  builder: (context, box) => Center(child: SizedBox(width: math.min(560, box.maxWidth * 0.9), height: 160, child: const _Glow())),
                ),
              ),
              const Positioned.fill(child: OrbitHive(across: 4.4, orbit: 1.3, bottom: -0.75, span: 4)),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _brand(phone: false),
            SizedBox(height: headlineGap),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Entrance(delay: const Duration(milliseconds: 250), child: _headline(headline, phone: false)),
            ),
            const SizedBox(height: 18),
            const Entrance(
              delay: Duration(milliseconds: 350),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Chip(icon: Icons.groups_outlined, label: 'Peer sessions'),
                  _Chip(icon: Icons.hexagon_outlined, label: 'Earn honey'),
                  _Chip(icon: Icons.emoji_events_outlined, label: 'Climb the hive'),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _card() {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        _Glass(
          radius: BorderRadius.circular(30),
          padding: const EdgeInsets.fromLTRB(32, 72, 32, 28),
          top: const Color(0xD13A2812),
          bottom: const Color(0xE022170A),
          border: const Color(0x47FFC24A),
          glow: const Color(0x38FFC24A),
          patternDepth: 0.6,
          shadowOffset: 40,
          shadowBlur: 40,
          shadowColor: const Color(0x80000000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Welcome back', textAlign: TextAlign.center, style: hiveTitle(28, color: Colors.white, weight: FontWeight.w800).copyWith(letterSpacing: -0.56)),
              ),
              const SizedBox(height: 6),
              Text('Log in to your hive to keep buzzing.', textAlign: TextAlign.center, style: hiveText(14, weight: FontWeight.w500, color: _muted)),
              const SizedBox(height: 20),
              _form(phone: false),
              const SizedBox(height: 20),
              _logInButton(phone: false),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(child: Divider(height: 1, thickness: 1, color: Color(0x33FFC24A))),
                  const SizedBox(width: 12),
                  Text('New to SkillHive?', style: hiveText(12, weight: FontWeight.w500, color: _faint)),
                  const SizedBox(width: 12),
                  const Expanded(child: Divider(height: 1, thickness: 1, color: Color(0x33FFC24A))),
                ],
              ),
              const SizedBox(height: 20),
              _GhostButton(height: 52, icon: Icons.person_add_alt_outlined, label: 'Create an account', fontSize: 15, iconSize: 20, gap: 8, onPressed: _signUp),
            ],
          ),
        ),
        const Positioned(top: -54, child: _Badge()),
      ],
    );
  }

  Widget _cardLinks() {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: [
        _Link(key: const ValueKey('login-guest'), icon: Icons.explore_outlined, label: 'Look around first', fontSize: 13, onTap: _guest),
        const SizedBox.square(dimension: 4, child: DecoratedBox(decoration: BoxDecoration(color: Color(0x66FFC24A), shape: BoxShape.circle))),
        _Link(icon: Icons.fact_check_outlined, label: 'Check your sign-up', fontSize: 13, onTap: _checkSignUp),
      ],
    );
  }

  // -------------------------------------------------------------------------------------------
  // Phones: the logo and the headline up top, the hive in the middle, the form on a sheet

  Widget _phone() {
    final pad = MediaQuery.paddingOf(context);
    final band = pad.top + 6;
    return Stack(
      children: [
        const Positioned.fill(child: _Night(phone: true)),
        Positioned.fill(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: CustomScrollView(
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // The hive fills what the sheet leaves, behind the headline; at least
                          // 250 px of it shows under the headline.
                          Expanded(
                            child: Stack(
                              children: [
                                const Positioned.fill(child: _PhoneHive()),
                                Padding(
                                  padding: EdgeInsets.fromLTRB(24, band + 34, 24, 250),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _brand(phone: true),
                                      const SizedBox(height: 12),
                                      Entrance(delay: const Duration(milliseconds: 250), child: _headline(28, phone: true)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Entrance(delay: const Duration(milliseconds: 300), child: _sheet(math.max(34, pad.bottom + 16))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(left: 0, right: 0, top: 0, child: _HoneyTop(phone: true, band: band)),
      ],
    );
  }

  Widget _sheet(double bottomPad) {
    return _Glass(
      radius: const BorderRadius.vertical(top: Radius.circular(30)),
      padding: EdgeInsets.fromLTRB(22, 24, 22, bottomPad),
      top: const Color(0xE63A2812),
      bottom: const Color(0xF51E1409),
      border: const Color(0x38FFC24A),
      glow: const Color(0x33FFC24A),
      patternDepth: 0.5,
      shadowOffset: -20,
      shadowBlur: 25,
      shadowColor: const Color(0x66000000),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Welcome back', style: hiveTitle(24, color: Colors.white, weight: FontWeight.w800).copyWith(letterSpacing: -0.48)),
                ),
              ),
              const SizedBox(width: 8),
              _Link(icon: Icons.fact_check_outlined, label: 'Check sign-up', fontSize: 12, iconSize: 15, gap: 3, onTap: _checkSignUp),
            ],
          ),
          const SizedBox(height: 14),
          _form(phone: true),
          const SizedBox(height: 14),
          _logInButton(phone: true),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _GhostButton(height: 50, icon: Icons.person_add_alt_outlined, label: 'Sign up', fontSize: 14, iconSize: 19, gap: 6, onPressed: _signUp),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _GhostButton(
                  key: const ValueKey('login-guest'),
                  height: 50,
                  icon: Icons.explore_outlined,
                  label: 'Look around',
                  fontSize: 14,
                  iconSize: 19,
                  gap: 6,
                  quiet: true,
                  onPressed: _guest,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------------------------
  // Shared parts

  Widget _brand({required bool phone}) {
    return Entrance(
      pop: true,
      delay: const Duration(milliseconds: 150),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LogoHex(width: phone ? 34 : 44),
          SizedBox(width: phone ? 10 : 12),
          HiveWordmark(size: phone ? 20 : 24, onDark: true),
        ],
      ),
    );
  }

  Widget _headline(double size, {required bool phone}) {
    return Semantics(
      header: true,
      child: Text.rich(
        const TextSpan(
          text: 'Learn from fellow students. ',
          children: [TextSpan(text: 'Teach what you know.', style: TextStyle(color: HiveLook.honey))],
        ),
        style: hiveTitle(size, color: Colors.white, weight: FontWeight.w800, height: phone ? 1.08 : 1.04).copyWith(letterSpacing: size * (phone ? -0.02 : -0.03)),
      ),
    );
  }

  /// The two fields, "Forgot password?" and what went wrong; shakes when a field is empty.
  Widget _form({required bool phone}) {
    final session = ref.watch(sessionProvider);
    final notice = _error ?? session.notice;
    final retry = session.canRetry && _error == null ? () => ref.read(sessionProvider.notifier).restore() : null;
    final gap = phone ? 10.0 : 12.0;
    return _Shake(
      count: _shakes,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Field(
            fieldKey: const ValueKey('login-username'),
            controller: _username,
            icon: Icons.person_outline_rounded,
            hint: 'Username',
            phone: phone,
            error: _missing == _Missing.username,
            autofillHints: const [AutofillHints.username],
            action: TextInputAction.next,
            onChanged: _edited,
          ),
          SizedBox(height: gap),
          _Field(
            fieldKey: const ValueKey('login-password'),
            controller: _password,
            icon: Icons.lock_outline_rounded,
            hint: 'Password',
            phone: phone,
            error: _missing == _Missing.password,
            obscure: _hidden,
            autofillHints: const [AutofillHints.password],
            action: TextInputAction.done,
            onChanged: _edited,
            onSubmitted: (_) => _submit(),
            trailing: IconButton(
              tooltip: _hidden ? 'Show password' : 'Hide password',
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 21),
              style: _quietIcon(phone ? 44 : 40),
            ),
          ),
          SizedBox(height: gap),
          Align(alignment: Alignment.centerRight, child: _Link(label: 'Forgot password?', fontSize: 12, onTap: _forgot)),
          if (notice != null) ...[
            SizedBox(height: gap),
            Entrance(key: ValueKey(notice), child: _ErrorBox(notice, onRetry: retry)),
          ],
        ],
      ),
    );
  }

  Widget _logInButton({required bool phone}) {
    final Widget content;
    if (_done) {
      content = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(Icons.check_circle_rounded, size: 22), SizedBox(width: 8), Text('Welcome back!')],
      );
    } else if (_busy) {
      content = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: HiveLook.propolis, backgroundColor: Color(0x402A1E0E)),
          ),
          SizedBox(width: 8),
          Text('Opening your hive…'),
        ],
      );
    } else {
      content = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text('Log in'), SizedBox(width: 8), Icon(Icons.arrow_forward_rounded, size: 20)],
      );
    }
    return _HoneyButton(
      key: const ValueKey('login-submit'),
      height: phone ? 54 : 56,
      onPressed: _busy || _done ? null : _submit,
      child: content,
    );
  }
}

/// A small square icon button: muted, honey under the mouse or the keyboard.
ButtonStyle _quietIcon(double size) => ButtonStyle(
  fixedSize: WidgetStatePropertyAll(Size.square(size)),
  minimumSize: const WidgetStatePropertyAll(Size.zero),
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.hovered) || states.contains(WidgetState.focused) ? HiveLook.honeyBright : _muted,
  ),
  overlayColor: WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.pressed)) return const Color(0x33FFC24A);
    if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) return const Color(0x1FFFC24A);
    return null;
  }),
);

// ---------------------------------------------------------------------------------------------
// The night

/// A radial gradient stretched to an ellipse [rx] × [ry] (shares of the box's width and height)
/// around [center], fading out [fade] of the way: CSS's `radial-gradient(ellipse rx ry at …)`.
Gradient _ellipse(Alignment center, double rx, double ry, Color color, {double fade = 0.7}) => RadialGradient(
  center: center,
  radius: 1,
  colors: [color, color.withValues(alpha: 0)],
  stops: [0, fade],
  transform: _Stretch(center, rx, ry),
);

class _Stretch extends GradientTransform {
  const _Stretch(this.center, this.rx, this.ry);

  final Alignment center;
  final double rx;
  final double ry;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final side = bounds.shortestSide;
    if (side <= 0) return Matrix4.identity();
    final c = center.withinRect(bounds);
    return Matrix4.translationValues(c.dx, c.dy, 0)
      ..multiply(Matrix4.diagonal3Values(rx * bounds.width / side, ry * bounds.height / side, 1))
      ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0));
  }
}

/// The dark honey sky: warm light pooling low, hexagons floating, pollen twinkling and rising.
class _Night extends StatelessWidget {
  const _Night({required this.phone});

  final bool phone;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2E2110), Color(0xFF231709), _night],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: phone
                ? _ellipse(const Alignment(0, -0.04), 0.8, 0.35, const Color(0x42F5A524))
                : _ellipse(const Alignment(-0.4, 1), 0.55, 0.6, const Color(0x42F5A524)),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: phone
                ? _ellipse(const Alignment(0.8, -0.8), 0.6, 0.3, const Color(0x1AFFC24A))
                : _ellipse(const Alignment(0.7, -0.6), 0.4, 0.45, const Color(0x14FFC24A)),
          ),
        ),
        IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: Ticking(builder: (context, seconds) => CustomPaint(painter: _SparklesPainter(seconds, phone: phone))),
            ),
          ),
        ),
      ],
    );
  }
}

/// A hexagon floating up and turning a little, again and again.
class _Floater {
  const _Floater(this.x, this.y, this.width, this.color, this.period, this.delay);

  /// The top-left corner, as shares of the page.
  final double x;
  final double y;
  final double width;
  final Color color;
  final double period;
  final double delay;
}

/// A speck of pollen: twinkling in place, or rising and fading.
class _Speck {
  const _Speck(this.x, this.y, this.size, this.color, this.period, this.delay);

  /// The centre, as shares of the page.
  final double x;
  final double y;
  final double size;
  final Color color;
  final double period;
  final double delay;
}

const _wideFloaters = [
  _Floater(0.06, 0.30, 60, Color(0x12F5A524), 11, 0),
  _Floater(0.46, 0.18, 30, Color(0x1FFFC24A), 8, 1),
  _Floater(0.54, 0.64, 18, Color(0x33FFC24A), 7, 0.4),
  _Floater(0.94, 0.70, 90, Color(0x0DF5A524), 13, 2),
  _Floater(0.70, 0.08, 40, Color(0x0FF5A524), 10, 3),
];

const _phoneFloaters = [
  _Floater(0.06, 0.30, 34, Color(0x14F5A524), 10, 0),
  _Floater(0.84, 0.24, 22, Color(0x24FFC24A), 8, 1),
  _Floater(0.88, 0.42, 12, Color(0x38FFC24A), 7, 0.4),
];

const _wideTwinkles = [
  _Speck(0.18, 0.22, 4, _cream, 2.6, 0),
  _Speck(0.38, 0.36, 3, _cream, 3.2, 0.6),
  _Speck(0.58, 0.30, 4, _pollen, 2.2, 1.2),
  _Speck(0.08, 0.62, 3, _cream, 2.9, 0.3),
  _Speck(0.62, 0.84, 4, _pollen, 3.5, 1.6),
  _Speck(0.90, 0.40, 3, _cream, 2.4, 0.9),
  _Speck(0.78, 0.92, 3, _cream, 3, 2),
];

const _phoneTwinkles = [
  _Speck(0.16, 0.22, 3, _cream, 2.6, 0),
  _Speck(0.70, 0.34, 3, _cream, 3.2, 0.6),
  _Speck(0.30, 0.40, 4, _pollen, 2.2, 1.2),
  _Speck(0.92, 0.16, 3, _cream, 2.9, 0.3),
];

const _widePollen = [
  _Speck(0.14, 0.96, 5, HiveLook.honeyBright, 9, 0),
  _Speck(0.30, 0.98, 4, _pollen, 11, 2),
  _Speck(0.44, 0.94, 3, _cream, 10, 4),
  _Speck(0.24, 0.92, 4, HiveLook.honeyBright, 12, 6),
  _Speck(0.52, 0.97, 3, _pollen, 9.5, 7.5),
  _Speck(0.72, 0.95, 4, _cream, 10.5, 3),
];

const _phonePollen = [
  _Speck(0.24, 0.50, 4, HiveLook.honeyBright, 8, 0),
  _Speck(0.62, 0.52, 3, _pollen, 9, 2.5),
  _Speck(0.44, 0.50, 3, _cream, 10, 5),
];

/// 0 → 1 → 0 over [period] after [delay], eased each way (the design's 0 %, 50 %, 100 % frames).
double _swing(double t, double period, double delay) {
  if (t < delay) return 0;
  final p = ((t - delay) % period) / period;
  return Curves.easeInOut.transform(p < 0.5 ? p * 2 : (1 - p) * 2);
}

class _SparklesPainter extends CustomPainter {
  _SparklesPainter(this.seconds, {required this.phone}) : super(repaint: seconds);

  final ValueListenable<double>? seconds;
  final bool phone;

  static final _glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
  static final _fill = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = seconds?.value;
    final lift = phone ? 14.0 : 18.0;

    for (final f in phone ? _phoneFloaters : _wideFloaters) {
      final k = t == null ? 0.0 : _swing(t, f.period, f.delay);
      final w = f.width, h = f.width * 1.15;
      canvas.save();
      canvas.translate(f.x * size.width + w / 2, f.y * size.height + h / 2 - lift * k);
      canvas.rotate(k * 14 * math.pi / 180);
      canvas.drawPath(
        Path()
          ..moveTo(0, -h / 2)
          ..lineTo(w / 2, -h / 4)
          ..lineTo(w / 2, h / 4)
          ..lineTo(0, h / 2)
          ..lineTo(-w / 2, h / 4)
          ..lineTo(-w / 2, -h / 4)
          ..close(),
        _fill..color = f.color,
      );
      canvas.restore();
    }

    for (final s in phone ? _phoneTwinkles : _wideTwinkles) {
      final k = t == null ? 0.5 : _swing(t, s.period, s.delay);
      _dot(canvas, Offset(s.x * size.width, s.y * size.height), s.size / 2 * (0.6 + 0.4 * k), s.color, 0.15 + 0.85 * k);
    }

    if (t == null) return;
    final (dx, dy) = phone ? (40.0, 300.0) : (60.0, 420.0);
    for (final s in phone ? _phonePollen : _widePollen) {
      if (t < s.delay) continue;
      final u = ((t - s.delay) % s.period) / s.period;
      final opacity = u < 0.15 ? u / 0.15 : 1 - (u - 0.15) / 0.85;
      _dot(canvas, Offset(s.x * size.width + dx * u, s.y * size.height - dy * u), s.size / 2, s.color, opacity);
    }
  }

  void _dot(Canvas canvas, Offset at, double radius, Color color, double opacity) {
    canvas.drawCircle(at, radius + 4, _glow..color = HiveLook.honeyBright.withValues(alpha: 0.5 * opacity));
    canvas.drawCircle(at, radius, _fill..color = color.withValues(alpha: opacity));
  }

  @override
  bool shouldRepaint(_SparklesPainter old) => old.seconds != seconds || old.phone != phone;
}

/// A soft warm glow under the hive, breathing every 6 s.
class _Glow extends StatelessWidget {
  const _Glow();

  @override
  Widget build(BuildContext context) {
    final glow = IgnorePointer(
      child: DecoratedBox(decoration: BoxDecoration(gradient: _ellipse(Alignment.center, math.sqrt1_2, math.sqrt1_2, const Color(0x52FFC24A)))),
    );
    return Ticking(
      builder: (context, seconds) => seconds == null
          ? Opacity(opacity: 0.8, child: glow)
          : ValueListenableBuilder<double>(
              valueListenable: seconds,
              child: glow,
              builder: (context, s, child) {
                final k = _swing(s, 6, 0);
                return Opacity(opacity: 0.6 + 0.4 * k, child: Transform.scale(scale: 1 + 0.1 * k, child: child));
              },
            ),
    );
  }
}

/// The phone's hive: anchored to the sheet, its glow under the stand.
class _PhoneHive extends StatelessWidget {
  const _PhoneHive();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // One world unit is a 3.3th of the width; the floor is 0.4 units up from the bottom.
        final unit = box.maxWidth / 3.3;
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0.71 * unit - 55,
              height: 110,
              child: const Center(child: SizedBox(width: 300, height: 110, child: _Glow())),
            ),
            const Positioned.fill(child: OrbitHive(across: 3.3, orbit: 1.0, bottom: -0.4, span: 1.2)),
          ],
        );
      },
    );
  }
}

/// The honey along the top: a band (under the status bar on phones) and the drips below it.
class _HoneyTop extends StatelessWidget {
  const _HoneyTop({required this.phone, required this.band});

  final bool phone;
  final double band;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        height: band + 220,
        child: Stack(
          children: [
            Positioned(left: 0, right: 0, top: 0, height: band, child: const ColoredBox(color: HiveLook.honey)),
            Positioned(left: 0, right: 0, top: band - 2, bottom: 0, child: HoneyDrips(wide: !phone, few: true)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The card and the sheet

/// Dark honey glass: what is behind shows through blurred, honey light at the top with honeycomb
/// lines fading out below it, a thin honey edge, and a shadow outside only.
class _Glass extends StatelessWidget {
  const _Glass({
    required this.radius,
    required this.padding,
    required this.top,
    required this.bottom,
    required this.border,
    required this.glow,
    required this.patternDepth,
    required this.shadowOffset,
    required this.shadowBlur,
    required this.shadowColor,
    required this.child,
  });

  final BorderRadius radius;
  final EdgeInsets padding;
  final Color top;
  final Color bottom;
  final Color border;
  final Color glow;

  /// How far down the honeycomb reaches, as a share of the height.
  final double patternDepth;
  final double shadowOffset;
  final double shadowBlur;
  final Color shadowColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: CustomPaint(painter: _OuterShadow(radius, shadowOffset, shadowBlur, shadowColor))),
        ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom])),
                  ),
                ),
                Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: _ellipse(Alignment.topCenter, 0.8, 0.45, glow)))),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => _ellipse(Alignment.topCenter, 0.9, patternDepth, Colors.black, fade: 0.75).createShader(rect),
                      child: const HexPattern(opacity: 0.1),
                    ),
                  ),
                ),
                Padding(padding: padding, child: child),
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(decoration: BoxDecoration(borderRadius: radius, border: Border.all(color: border))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A blurred shadow drawn only outside the rounded box, as CSS draws one: the glass above it
/// stays clear.
class _OuterShadow extends CustomPainter {
  _OuterShadow(this.radius, this.offset, this.blur, this.color);

  final BorderRadius radius;
  final double offset;
  final double blur;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = radius.toRRect(Offset.zero & size);
    canvas.save();
    canvas.clipPath(Path.combine(PathOperation.difference, Path()..addRect((Offset.zero & size).inflate(blur * 3 + offset.abs())), Path()..addRRect(box)));
    canvas.drawRRect(box.shift(Offset(0, offset)), Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadow old) => old.radius != radius || old.offset != offset || old.blur != blur || old.color != color;
}

/// The honey hexagon over the card, with a dashed ring turning round it.
class _Badge extends StatelessWidget {
  const _Badge();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 120,
        height: 120,
        child: Stack(
          children: [
            Positioned.fill(
              child: Ticking(
                builder: (context, seconds) {
                  final ring = CustomPaint(painter: _DashedRing());
                  if (seconds == null) return ring;
                  return ValueListenableBuilder<double>(
                    valueListenable: seconds,
                    child: ring,
                    builder: (context, s, child) => Transform.rotate(angle: 2 * math.pi * (s % 22) / 22, child: child),
                  );
                },
              ),
            ),
            const Positioned(
              left: 16,
              top: 10,
              child: Entrance(
                pop: true,
                delay: Duration(milliseconds: 600),
                child: Hex(
                  width: 88,
                  height: 101,
                  color: HiveLook.propolis,
                  child: Hex(
                    width: 78,
                    height: 90,
                    gradient: RadialGradient(
                      center: Alignment(-0.24, -0.4),
                      radius: 1.02,
                      colors: [Color(0xFFFFD66B), HiveLook.honey, Color(0xFFD9860A)],
                      stops: [0, 0.55, 1],
                    ),
                    child: Icon(Icons.hive_rounded, size: 38, color: HiveLook.propolis),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedRing extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = 56 * size.width / 120;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    final paint = Paint()
      ..color = const Color(0x8CFFC24A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var along = 0.0; along < 2 * math.pi * r; along += 11) {
      canvas.drawArc(rect, along / r, 3 / r, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRing old) => false;
}

/// "Peer sessions", "Earn honey", "Climb the hive".
class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0x0FFFFFFF),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0x38FFC24A)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: HiveLook.honeyBright),
          const SizedBox(width: 6),
          Text(label, style: hiveText(13, weight: FontWeight.w500, color: _soft)),
        ],
      ),
    );
  }
}

/// A dark field with a honey icon; red-edged when it was left empty, honey-edged while typing.
class _Field extends StatefulWidget {
  const _Field({
    required this.fieldKey,
    required this.controller,
    required this.icon,
    required this.hint,
    required this.phone,
    required this.error,
    this.obscure = false,
    this.trailing,
    this.autofillHints,
    this.action,
    this.onSubmitted,
    this.onChanged,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final IconData icon;
  final String hint;
  final bool phone;
  final bool error;
  final bool obscure;
  final Widget? trailing;
  final Iterable<String>? autofillHints;
  final TextInputAction? action;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refocused);
  }

  void _refocused() => setState(() {});

  @override
  void dispose() {
    _focus
      ..removeListener(_refocused)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phone = widget.phone;
    final size = phone ? 16.0 : 15.0;
    final side = phone ? 14.0 : 16.0;
    final edge = widget.error ? HiveLook.red : (_focus.hasFocus ? const Color(0x8CFFC24A) : const Color(0x3DFFC24A));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: phone ? 52 : 54,
      padding: EdgeInsets.only(left: side, right: widget.trailing == null ? side : (phone ? 6 : 8)),
      decoration: BoxDecoration(
        color: const Color(0x0FFFF8EA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: edge, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(widget.icon, size: 21, color: HiveLook.honeyBright),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: widget.fieldKey,
              controller: widget.controller,
              focusNode: _focus,
              obscureText: widget.obscure,
              autofillHints: widget.autofillHints,
              textInputAction: widget.action,
              onSubmitted: widget.onSubmitted,
              onChanged: widget.onChanged,
              style: hiveText(size, weight: FontWeight.w400, color: Colors.white),
              cursorColor: HiveLook.honeyBright,
              // The box around is the field's frame: none of the theme's borders or fill.
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                hintText: widget.hint,
                hintStyle: hiveText(size, weight: FontWeight.w400, color: _hint),
              ),
            ),
          ),
          ?widget.trailing,
        ],
      ),
    );
  }
}

/// What went wrong, in red on the dark glass; with Try again when the server couldn't be reached.
class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message, {this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: const Color(0x29E5484D), borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, size: 18, color: _errorText),
            const SizedBox(width: 8),
            Expanded(child: Text(message, style: hiveText(13, weight: FontWeight.w500, color: _errorText, height: 1.3))),
            if (onRetry != null) ...[
              const SizedBox(width: 8),
              _Link(icon: Icons.refresh_rounded, label: 'Try again', fontSize: 13, onTap: onRetry!),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shakes its child side to side whenever [count] goes up.
class _Shake extends StatefulWidget {
  const _Shake({required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));

  @override
  void didUpdateWidget(_Shake old) {
    super.didUpdateWidget(old);
    if (widget.count != old.count && !MediaQuery.disableAnimationsOf(context)) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: Offset(keyframes(_controller.value, const [0, 0.2, 0.4, 0.6, 0.8, 1], const [0, -6, 6, -6, 6, 0]), 0),
        child: child,
      ),
    );
  }
}

/// The honey Log in button: brighter and lifted a pixel under the mouse.
class _HoneyButton extends StatefulWidget {
  const _HoneyButton({super.key, required this.height, required this.onPressed, required this.child});

  final double height;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  State<_HoneyButton> createState() => _HoneyButtonState();
}

class _HoneyButtonState extends State<_HoneyButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final hover = _hover && widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: widget.height,
        transform: Matrix4.translationValues(0, _down ? 1 : (hover ? -1 : 0), 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: hover ? const [Color(0xFFFFB938), Color(0xFFFFB938)] : const [HiveLook.honeyBright, HiveLook.honey],
          ),
          boxShadow: [
            BoxShadow(color: HiveLook.honeyDeep.withValues(alpha: hover ? 0.45 : 0.35), blurRadius: hover ? 24 : 20, offset: Offset(0, hover ? 14 : 10)),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: widget.onPressed,
            onHover: (v) => setState(() => _hover = v),
            onHighlightChanged: (v) => setState(() => _down = v),
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            splashColor: const Color(0x1F2A1E0E),
            focusColor: const Color(0x292A1E0E),
            child: Center(
              child: DefaultTextStyle.merge(
                style: hiveText(16, weight: FontWeight.w700, color: HiveLook.propolis),
                child: IconTheme.merge(data: const IconThemeData(color: HiveLook.propolis), child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An outlined button on the dark glass: honey (Create an account, which fills with honey under
/// the mouse) or [quiet] cream (Look around).
class _GhostButton extends StatefulWidget {
  const _GhostButton({
    super.key,
    required this.height,
    required this.icon,
    required this.label,
    required this.fontSize,
    required this.iconSize,
    required this.gap,
    required this.onPressed,
    this.quiet = false,
  });

  final double height;
  final IconData icon;
  final String label;
  final double fontSize;
  final double iconSize;
  final double gap;
  final VoidCallback onPressed;
  final bool quiet;

  @override
  State<_GhostButton> createState() => _GhostButtonState();
}

class _GhostButtonState extends State<_GhostButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final quiet = widget.quiet;
    final fill = quiet ? Color(_hover ? 0x14FFF8EA : 0x0AFFF8EA) : (_hover ? HiveLook.honeyBright : const Color(0x0FFFC24A));
    final fg = quiet ? _soft : (_hover ? HiveLook.propolis : HiveLook.honeyBright);
    return Semantics(
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: widget.height,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: quiet ? const Color(0x24FFF8EA) : const Color(0x8CFFC24A), width: 1.5),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: widget.onPressed,
            onHover: (v) => setState(() => _hover = v),
            hoverColor: Colors.transparent,
            splashColor: const Color(0x1FFFC24A),
            highlightColor: Colors.transparent,
            focusColor: const Color(0x29FFC24A),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, size: widget.iconSize, color: fg),
                  SizedBox(width: widget.gap),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hiveText(widget.fontSize, weight: quiet ? FontWeight.w600 : FontWeight.w700, color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small honey text link with an optional icon; cream under the mouse.
class _Link extends StatelessWidget {
  const _Link({super.key, required this.label, required this.onTap, this.icon, this.fontSize = 12, this.iconSize = 17, this.gap = 5});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final double fontSize;
  final double iconSize;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4, vertical: 5)),
        minimumSize: const WidgetStatePropertyAll(Size.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) || states.contains(WidgetState.focused) ? _cream : HiveLook.honeyBright,
        ),
        overlayColor: const WidgetStatePropertyAll(Color(0x14FFC24A)),
        textStyle: WidgetStatePropertyAll(hiveText(fontSize, weight: FontWeight.w600)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: iconSize), SizedBox(width: gap)],
          Text(label),
        ],
      ),
    );
  }
}
