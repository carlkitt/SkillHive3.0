import 'dart:math' as math;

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
import '../home/home_frame.dart';

/// A session as the Session designs lay it out: its pictures, badges and title, reactions, the
/// tutor (Message, Follow), its topics (each open time is a topic with its own title, what it
/// covers and its own price), what it's about and its reviews. Booking sits in a dark bar at
/// the bottom on phones, and in a dark panel beside the page on wide windows: the chosen
/// topic's price, your Honey before and after, Request a topic and Catch the Skill!; "You're
/// in!" with Cancel once you've booked it.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

const _onDarkMuted = Color(0xFFC9BBA0);
const _bookedGreen = Color(0xFF8FD3A8);
const _cancelRed = Color(0xFFF2A49A);
const _honeyFace = AngledGradient(160, colors: [Color(0xFFFFD27A), HiveLook.honeyDeep]);
const _dows = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

class _SessionScreenState extends ConsumerState<SessionScreen> {
  static const _asideWidth = 380.0;
  static const _asideGap = 24.0;
  static const _pageMax = 1180.0;
  static const _singleMax = 760.0;

  /// The room beside the sidebar from which the booking panel sits beside the page.
  static const _asideFrom = 980.0;

  /// Back and the breadcrumb over the page (wide windows), and the gap under them.
  static const _crumbsHeight = 42.0;
  static const _wideGap = 18.0;

  String? _slotId;

  /// The viewer's reaction as just picked, until the page reloads.
  ReactionSummary? _reactions;
  bool _cancelling = false;

  Future<void> _react(SessionDetail s, ReactionKind? kind) async {
    final before = _reactions ?? s.reactions;
    setState(() => _reactions = before.withMine(kind));
    try {
      final after = await ref.read(socialActionsProvider).react(s.id, before, kind);
      if (mounted) setState(() => _reactions = after);
    } catch (_) {
      if (mounted) setState(() => _reactions = before);
      rethrow;
    }
  }

  /// A tap on a reaction picks it, or takes it away when it's already yours.
  Future<void> _pickReaction(SessionDetail s, ReactionKind kind, bool own) async {
    if (own) {
      showMessage(context, 'You can’t react to your own session.');
      return;
    }
    if (!requireAccount(context, ref, 'Log in to react to sessions.')) return;
    final mine = (_reactions ?? s.reactions).mine;
    try {
      await _react(s, kind == mine ? null : kind);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _whoReacted(SessionDetail s) {
    if (!requireAccount(context, ref, 'Log in to see who reacted.')) return;
    showWhoReacted(context, sessionId: s.id, summary: _reactions ?? s.reactions);
  }

  Future<String?> _openChat(SessionDetail s) async {
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': s.tutor.id});
      return res.obj('conversation').str('id');
    } catch (e) {
      if (mounted) showError(context, e);
      return null;
    }
  }

  Future<void> _buzz(SessionDetail s) async {
    if (!requireAccount(context, ref, 'Log in to message tutors.')) return;
    final id = await _openChat(s);
    if (id != null && mounted) context.push('/chat/$id');
  }

  Future<void> _request(SessionDetail s) async {
    if (!requireAccount(context, ref, 'Log in to request a topic.')) return;
    final request = await showDialog<(String, String)>(
      context: context,
      builder: (_) => SessionRequestDialog(title: s.title),
    );
    if (request == null) return;
    final id = await _openChat(s);
    if (id == null) return;
    try {
      await ref
          .read(apiProvider)
          .post(
            '/conversations/$id/messages',
            body: {
              'clientId': 'req-${DateTime.now().microsecondsSinceEpoch}',
              'sessionRequest': {'topic': request.$1, if (request.$2.isNotEmpty) 'preferredTime': request.$2},
            },
          );
      if (mounted) context.push('/chat/$id');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _book(Slot slot) async {
    if (!requireAccount(context, ref, 'Log in to book a topic.')) return;
    await showCheckoutSheet(context, slot.id);
  }

  Future<void> _cancel(Booking b) async {
    final ok = await confirm(
      context,
      title: 'Cancel this booking?',
      body: 'You’ll get your ${HiveFormat.honey(b.paidHoney)}${b.voucher != null ? ' and your voucher' : ''} back.',
      confirmLabel: 'Cancel booking',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _cancelling = true);
    try {
      await ref.read(apiProvider).post('/bookings/${b.id}/cancel');
      ref.invalidate(bookingsProvider);
      ref.invalidate(sessionSlotsProvider(widget.sessionId));
      await ref.read(sessionProvider.notifier).refreshMe();
      if (mounted) showMessage(context, 'Booking cancelled. ${HiveFormat.honey(b.paidHoney)} is back in your wallet.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => _cancelling = false);
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(sessionDetailProvider(widget.sessionId));
    ref.invalidate(sessionSlotsProvider(widget.sessionId));
    ref.invalidate(sessionReviewsProvider(widget.sessionId));
    if (ref.read(sessionProvider).signedIn) ref.invalidate(bookingsProvider('upcoming'));
    try {
      await Future.wait([ref.read(sessionDetailProvider(widget.sessionId).future), ref.read(sessionSlotsProvider(widget.sessionId).future)]);
    } catch (_) {
      // The page shows what went wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(sessionDetailProvider(widget.sessionId));
    final s = detail.value;
    return HomeFrame(
      phoneHeader: HoneyPageBar(
        title: 'Session',
        subtitle: s == null ? null : '${s.category.name} · with ${_firstName(s.tutor.fullName)}',
        onBack: _back,
      ),
      body: AsyncView(
        value: detail,
        onRetry: () => ref.invalidate(sessionDetailProvider(widget.sessionId)),
        builder: (s) => LayoutBuilder(builder: (context, box) => _layout(context, s, box.maxWidth)),
      ),
    );
  }

  Widget _layout(BuildContext context, SessionDetail s, double width) {
    final me = ref.watch(meProvider);
    final own = me != null && me.id == s.tutor.id;
    final slots = ref.watch(sessionSlotsProvider(widget.sessionId));
    final topics = slots.value ?? const <Slot>[];
    final reviews = ref.watch(sessionReviewsProvider(widget.sessionId)).value?.items ?? const <Review>[];

    // The topics you've booked (from your upcoming bookings) show "You're in!".
    final upcoming = me == null ? null : ref.watch(bookingsProvider('upcoming')).value;
    final booked = <String, Booking>{
      for (final b in upcoming?.items ?? const <Booking>[])
        if (b.status == 'confirmed' && b.slot != null) b.slot!.id: b,
    };
    bool pickable(Slot t) => booked.containsKey(t.id) || (t.status == 'scheduled' && !t.full);
    final open = topics.where(pickable).toList();
    final topic =
        open.where((t) => t.id == _slotId).firstOrNull ?? open.where((t) => !booked.containsKey(t.id)).firstOrNull ?? open.firstOrNull;
    final booking = topic == null ? null : booked[topic.id];
    final summary = _reactions ?? s.reactions;

    final choice = _Choice(
      session: s,
      topic: topic,
      booking: booking,
      own: own,
      balance: me?.wallet.balance,
      openCount: topics.where((t) => t.status == 'scheduled').length,
      cancelling: _cancelling,
      onBook: topic == null || own ? null : () => _book(topic),
      onRequest: () => _request(s),
      onMessage: () => _buzz(s),
      onCancel: booking != null && booking.canCancel ? () => _cancel(booking) : null,
      onJoin: booking != null && topic!.live ? () => context.push('/call/${topic.id}') : null,
      onMore: () => context.push('/hive/session/${s.id}/slots'),
      onBookings: () => context.go('/bookings'),
    );

    List<Widget> blocks({required bool wide}) => [
      _Heading(
        session: s,
        topic: topic,
        reactions: summary,
        onReact: (k) => _pickReaction(s, k, own),
        onWho: () => _whoReacted(s),
        wide: wide,
      ),
      _TutorCard(session: s, own: own, onMessage: () => _buzz(s), wide: wide),
      _TopicsCard(
        session: s,
        slots: slots,
        selectedId: topic?.id,
        booked: booked,
        pickable: pickable,
        onPick: (id) => setState(() => _slotId = id),
        onRetry: () => ref.invalidate(sessionSlotsProvider(widget.sessionId)),
        wide: wide,
      ),
      _AboutCard(session: s, topic: topic, wide: wide),
      if (reviews.isNotEmpty) _ReviewsCard(session: s, reviews: reviews, wide: wide),
    ];

    final gap = HomeFrame.topGap(context);
    if (!isWide(context)) {
      final side = math.max(14.0, (width - 600) / 2);
      Widget pad(Widget w) => Padding(padding: EdgeInsets.symmetric(horizontal: side), child: w);
      final main = blocks(wide: false);
      return Column(
        children: [
          Expanded(
            child: _scroll(EdgeInsets.only(top: gap - 4, bottom: 20), 14, [
              _PhotoStrip(session: s, side: side, onBook: choice.onBook),
              Padding(padding: EdgeInsets.symmetric(horizontal: side + 2), child: main.first),
              for (final b in main.skip(1)) pad(b),
              pad(const _Reminder(wide: false)),
            ]),
          ),
          _BookBar(choice: choice, maxWidth: 640),
        ],
      );
    }

    final crumbs = _Crumbs(session: s, onBack: _back);
    final content = math.min(_pageMax, width - 56);
    if (content < _asideFrom) {
      // Not room for the panel: one column, and the bar at the bottom as on phones.
      final main = math.min(_singleMax, width - 56);
      final side = (width - main) / 2;
      return Column(
        children: [
          Expanded(
            child: _scroll(EdgeInsets.fromLTRB(side, gap, side, 28), _wideGap, [
              crumbs,
              main >= 560 ? _PhotoGrid(session: s, onBook: choice.onBook) : _PhotoStrip(session: s, side: 0, onBook: choice.onBook),
              ...blocks(wide: true),
              const _Reminder(wide: true),
            ]),
          ),
          _BookBar(choice: choice, maxWidth: _singleMax),
        ],
      );
    }
    final side = (width - content) / 2;
    final main = content - _asideGap - _asideWidth;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: side + main,
          child: _scroll(EdgeInsets.fromLTRB(side, gap, 0, 40), _wideGap, [
            crumbs,
            _PhotoGrid(session: s, onBook: choice.onBook),
            ...blocks(wide: true),
          ]),
        ),
        const SizedBox(width: _asideGap),
        SizedBox(
          width: _asideWidth,
          child: ListView(
            key: const ValueKey('session-aside'),
            primary: false,
            padding: EdgeInsets.only(top: gap + _crumbsHeight + _wideGap, bottom: 40),
            children: [
              Entrance(delay: const Duration(milliseconds: 200), child: _BookPanel(choice: choice)),
              const SizedBox(height: 14),
              const Entrance(delay: Duration(milliseconds: 300), child: _Reminder(wide: true)),
            ],
          ),
        ),
        SizedBox(width: side),
      ],
    );
  }

  Widget _scroll(EdgeInsets padding, double gap, List<Widget> blocks) {
    return RefreshIndicator(
      color: HiveLook.propolis,
      backgroundColor: HiveLook.honey,
      onRefresh: _refresh,
      child: ListView(
        key: const ValueKey('session-scroll'),
        padding: padding,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            Entrance(delay: Duration(milliseconds: 60 + 50 * math.min(i, 6)), child: blocks[i]),
          ],
        ],
      ),
    );
  }
}

/// The chosen topic and what can be done with it, for the bar and the panel.
class _Choice {
  const _Choice({
    required this.session,
    required this.topic,
    required this.booking,
    required this.own,
    required this.balance,
    required this.openCount,
    required this.cancelling,
    required this.onBook,
    required this.onRequest,
    required this.onMessage,
    required this.onCancel,
    required this.onJoin,
    required this.onMore,
    required this.onBookings,
  });

  final SessionDetail session;

  /// Null when no topic is open.
  final Slot? topic;

  /// Yours, when you've booked [topic].
  final Booking? booking;
  final bool own;

  /// Null for guests.
  final int? balance;
  final int openCount;
  final bool cancelling;
  final VoidCallback? onBook;
  final VoidCallback onRequest;
  final VoidCallback onMessage;

  /// Null once it's too late to cancel.
  final VoidCallback? onCancel;

  /// Once the tutor is live in the topic you booked.
  final VoidCallback? onJoin;
  final VoidCallback onMore;
  final VoidCallback onBookings;

  int get price => topic?.priceOr(session.priceHoney) ?? session.priceHoney;
  String get title => topic?.topic ?? session.title;

  /// "TUE 15".
  String get dowDay {
    final d = HiveFormat.manila(topic!.startsAt);
    return '${_dows[d.weekday - 1]} ${d.day}';
  }

  /// "Sat, Dec 12".
  String get day => HiveFormat.calendarDay(HiveFormat.manilaYmd(topic!.startsAt));

  /// Not enough Honey for the chosen topic.
  bool get short => balance != null && topic != null && booking == null && !own && balance! < price;

  /// "340 → 300", or what's missing.
  String? get balanceLabel {
    final b = balance;
    if (b == null) return null;
    if (topic == null || booking != null || own) return HiveFormat.count(b);
    return short ? 'Need ${HiveFormat.count(price - b)} more' : '${HiveFormat.count(b)} → ${HiveFormat.count(b - price)}';
  }
}

// ---------------------------------------------------------------------------------------------
// The page's pieces

BoxDecoration _card(HiveLook look, double radius) => BoxDecoration(
  color: look.card,
  borderRadius: BorderRadius.circular(radius),
  border: look.dark ? Border.all(color: look.line) : null,
  boxShadow: look.dark
      ? null
      : const [
          BoxShadow(color: Color(0x1FE8890C), offset: Offset(0, 1)),
          BoxShadow(color: Color(0x178A5A10), blurRadius: 24, offset: Offset(0, 9)),
        ],
);

typedef _Tone = ({Color bg, Color fg});

_Tone _honeyTone(HiveLook look) => (bg: look.soft, fg: look.dark ? HiveLook.honeyBright : const Color(0xFF8A5A10));
_Tone _greenTone(HiveLook look) => (bg: look.greenSoft, fg: look.green);
_Tone _fireTone(HiveLook look) =>
    look.dark ? (bg: const Color(0xFF3A1F1C), fg: _cancelRed) : (bg: const Color(0xFFFDECEC), fg: const Color(0xFFB53A3F));
_Tone _violetTone(HiveLook look) =>
    look.dark ? (bg: const Color(0xFF2C2650), fg: const Color(0xFFC9BFFF)) : (bg: const Color(0xFFE7E2FB), fg: const Color(0xFF4F3FC4));

List<Widget> _spaced(double gap, List<Widget> items, {Axis axis = Axis.vertical}) => [
  for (var i = 0; i < items.length; i++) ...[
    if (i > 0) axis == Axis.vertical ? SizedBox(height: gap) : SizedBox(width: gap),
    items[i],
  ],
];

/// A small rounded label: an icon and a word on a soft tint.
class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.tone, this.icon, this.wide = false});

  final String label;
  final _Tone tone;
  final IconData? icon;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 9, vertical: 5),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(9)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: wide ? 14 : 13, color: tone.fg), const SizedBox(width: 4)],
          Text(label, style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: tone.fg, height: 1.2)),
        ],
      ),
    );
  }
}

/// The hive's name and icon over the first picture.
class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.category});

  final CategoryRef category;

  @override
  Widget build(BuildContext context) {
    final tint = categoryTint(context, category.color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tint.bg,
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [BoxShadow(color: Color(0x262A1E0E), blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(categoryIcon(category.icon), size: 15, color: tint.icon),
          const SizedBox(width: 5),
          Text(category.name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tint.fg)),
        ],
      ),
    );
  }
}

/// One picture (or the hive's cover when there are none), rounded, opening the viewer.
class _Photo extends StatelessWidget {
  const _Photo({required this.session, required this.index, required this.radius, this.counter, this.more = 0, required this.onBook});

  final SessionDetail session;

  /// Which picture; -1 for the hive's cover.
  final int index;
  final BorderRadius radius;

  /// "1 / 3" in the corner.
  final String? counter;

  /// "+2" over it: pictures the grid has no room for.
  final int more;
  final VoidCallback? onBook;

  @override
  Widget build(BuildContext context) {
    final pictures = session.images;
    final cover = index < 0;
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover) CategoryCover(category: session.category, wide: true) else SessionPictureView(pictures[index]),
          if (more > 0) ColoredBox(color: const Color(0x8C2A1E0E), child: Center(child: Text('+$more', style: hiveTitle(26, color: Colors.white)))),
          if (index <= 0) Positioned(left: 12, top: 12, child: _CategoryTag(category: session.category)),
          if (counter != null)
            Positioned(
              right: 12,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0x992A1E0E), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  counter!,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ),
            ),
          if (!cover)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => openPictureViewer(context, pictures: pictures, index: index, title: session.title, onBook: onBook),
              ),
            ),
        ],
      ),
    );
  }
}

/// Phones: the pictures in a row you swipe through, each with its number.
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({required this.session, required this.side, required this.onBook});

  final SessionDetail session;
  final double side;
  final VoidCallback? onBook;

  static const _height = 230.0;

  @override
  Widget build(BuildContext context) {
    final pictures = session.images;
    return LayoutBuilder(
      builder: (context, box) {
        final full = box.maxWidth - side * 2;
        if (pictures.length <= 1) {
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: SizedBox(
              height: _height,
              child: _Photo(session: session, index: pictures.isEmpty ? -1 : 0, radius: BorderRadius.circular(22), onBook: onBook),
            ),
          );
        }
        // The next picture peeks in from the edge.
        final width = math.min(340.0, full - 24);
        return SizedBox(
          height: _height,
          child: ListView.separated(
            key: const ValueKey('session-photos'),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side),
            itemCount: pictures.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => SizedBox(
              width: width,
              child: _Photo(
                session: session,
                index: i,
                radius: BorderRadius.circular(22),
                counter: '${i + 1} / ${pictures.length}',
                onBook: onBook,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Wide windows: one big picture and two beside it.
class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid({required this.session, required this.onBook});

  final SessionDetail session;
  final VoidCallback? onBook;

  static const _row = 200.0;
  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) {
    final pictures = session.images;
    const height = _row * 2 + _gap;
    if (pictures.length <= 1) {
      return SizedBox(
        height: pictures.isEmpty ? 300 : height,
        child: _Photo(session: session, index: pictures.isEmpty ? -1 : 0, radius: BorderRadius.circular(24), onBook: onBook),
      );
    }
    const r = Radius.circular(24);
    const s = Radius.circular(10);
    final big = _Photo(session: session, index: 0, radius: const BorderRadius.only(topLeft: r, bottomLeft: r, topRight: s, bottomRight: s), onBook: onBook);
    final Widget right = pictures.length == 2
        ? _Photo(session: session, index: 1, radius: const BorderRadius.only(topLeft: s, bottomLeft: s, topRight: r, bottomRight: r), onBook: onBook)
        : Column(
            children: [
              Expanded(
                child: _Photo(session: session, index: 1, radius: const BorderRadius.only(topLeft: s, bottomLeft: s, topRight: r, bottomRight: s), onBook: onBook),
              ),
              const SizedBox(height: _gap),
              Expanded(
                child: _Photo(
                  session: session,
                  index: 2,
                  radius: const BorderRadius.only(topLeft: s, bottomLeft: s, topRight: s, bottomRight: r),
                  more: pictures.length - 3,
                  onBook: onBook,
                ),
              ),
            ],
          );
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 2, child: big),
          const SizedBox(width: _gap),
          Expanded(child: right),
        ],
      ),
    );
  }
}

/// Wide windows: Back, then Home › the hive › Session.
class _Crumbs extends StatelessWidget {
  const _Crumbs({required this.session, required this.onBack});

  final SessionDetail session;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final muted = TextStyle(fontSize: 13, color: look.muted);
    Widget link(String label, VoidCallback onTap) => InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4), child: Text(label, style: muted)),
    );
    final chevron = Icon(Icons.chevron_right_rounded, size: 16, color: look.muted);
    return SizedBox(
      height: _SessionScreenState._crumbsHeight,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            style: IconButton.styleFrom(
              backgroundColor: look.card,
              foregroundColor: look.ink,
              fixedSize: const Size(42, 42),
              minimumSize: const Size(42, 42),
              padding: EdgeInsets.zero,
              side: BorderSide(color: look.line),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 22),
          ),
          const SizedBox(width: 12),
          link('Home', () => context.go('/home')),
          chevron,
          Flexible(child: link(session.category.name, () => context.push('/category/${session.category.id}'))),
          chevron,
          Text('Session', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: look.ink)),
        ],
      ),
    );
  }
}

/// New (or its rating), how the chosen topic is held, how long and the seats left; the title;
/// the reactions.
class _Heading extends StatelessWidget {
  const _Heading({required this.session, required this.topic, required this.reactions, required this.onReact, required this.onWho, required this.wide});

  final SessionDetail session;
  final Slot? topic;
  final ReactionSummary reactions;
  final ValueChanged<ReactionKind> onReact;
  final VoidCallback onWho;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final s = session;
    final t = topic;
    final badges = <Widget>[
      if (s.completedCount == 0 && s.ratingCount == 0)
        _NewBadge(wide: wide)
      else if (s.ratingCount > 0 && s.ratingAvg != null)
        _Tag('${s.ratingAvg!.toStringAsFixed(1)} (${HiveFormat.count(s.ratingCount)})', tone: _honeyTone(look), icon: Icons.star_rounded, wide: wide),
      if (t != null) ...[
        t.online
            ? _Tag('Online', tone: _greenTone(look), icon: Icons.videocam_rounded, wide: wide)
            : _Tag('Face to face', tone: _violetTone(look), icon: Icons.place_rounded, wide: wide),
        _Tag(durationLabel(t.endsAt.difference(t.startsAt)), tone: _honeyTone(look), icon: Icons.schedule_rounded, wide: wide),
        if (t.live)
          _Tag('Live now', tone: _fireTone(look), icon: Icons.sensors_rounded, wide: wide)
        else
          _Tag(
            t.full ? 'Full' : '${t.seatsLeft} ${t.seatsLeft == 1 ? 'seat' : 'seats'} left',
            tone: _fireTone(look),
            icon: Icons.local_fire_department_rounded,
            wide: wide,
          ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (badges.isNotEmpty) ...[
          Wrap(spacing: wide ? 8 : 6, runSpacing: 6, children: badges),
          SizedBox(height: wide ? 12 : 10),
        ],
        Semantics(
          header: true,
          child: Text(s.title, style: hiveTitle(wide ? 36 : 28, color: look.ink, height: wide ? 1.1 : 1.15)),
        ),
        SizedBox(height: wide ? 12 : 10),
        _ReactionChips(sessionId: s.id, summary: reactions, onPick: onReact, onWho: onWho, wide: wide),
      ],
    );
  }
}

/// "✦ New" on propolis, with light passing over it.
class _NewBadge extends StatelessWidget {
  const _NewBadge({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Stack(
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 9, vertical: 5),
            color: HiveLook.propolis,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome_rounded, size: wide ? 14 : 13, color: HiveLook.honeyBright),
                const SizedBox(width: 4),
                Text('New', style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: HiveLook.honeyBright, height: 1.2)),
              ],
            ),
          ),
          const Positioned.fill(
            child: SparkleLayer(Sparkles(sheen: Sheen(width: 0.4, color: Color(0x59FFDC8C), period: 3.5, delay: 1))),
          ),
        ],
      ),
    );
  }
}

/// Every reaction with its count; yours is tinted. A tap picks one, or takes yours away.
class _ReactionChips extends StatelessWidget {
  const _ReactionChips({required this.sessionId, required this.summary, required this.onPick, required this.onWho, required this.wide});

  final String sessionId;
  final ReactionSummary summary;
  final ValueChanged<ReactionKind> onPick;
  final VoidCallback onWho;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final chips = <Widget>[
      for (final k in ReactionKind.values)
        _ReactionChip(kind: k, count: summary.counts[k] ?? 0, mine: summary.mine == k, onTap: () => onPick(k), wide: wide),
      if (summary.total > 0)
        IconButton(
          key: ValueKey('reactions-$sessionId'),
          tooltip: 'Who reacted',
          onPressed: onWho,
          style: IconButton.styleFrom(
            foregroundColor: look.muted,
            fixedSize: Size.square(wide ? 36 : 34),
            minimumSize: Size.square(wide ? 36 : 34),
            padding: EdgeInsets.zero,
          ),
          icon: Icon(Icons.groups_rounded, size: wide ? 20 : 19),
        ),
    ];
    if (wide) {
      return Wrap(key: const ValueKey('session-react'), spacing: 8, runSpacing: 8, children: chips);
    }
    return SingleChildScrollView(
      key: const ValueKey('session-react'),
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(children: _spaced(6, chips, axis: Axis.horizontal)),
    );
  }
}

class _ReactionChip extends StatelessWidget {
  const _ReactionChip({required this.kind, required this.count, required this.mine, required this.onTap, required this.wide});

  final ReactionKind kind;
  final int count;
  final bool mine;
  final VoidCallback onTap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Semantics(
      button: true,
      selected: mine,
      label: '${kind.label}, ${HiveFormat.count(count)}',
      excludeSemantics: true,
      child: Material(
        key: ValueKey('react-${kind.name}'),
        color: mine ? look.soft : look.card,
        shape: StadiumBorder(side: BorderSide(color: mine ? HiveLook.honey : look.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: wide ? 36 : 34,
            padding: EdgeInsets.fromLTRB(wide ? 8 : 7, 0, wide ? 12 : 11, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(kind.emoji, style: TextStyle(fontSize: wide ? 17 : 16, height: 1.1)),
                SizedBox(width: wide ? 6 : 5),
                Text(kind.label, style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w500, color: look.ink)),
                SizedBox(width: wide ? 6 : 5),
                Text(
                  HiveFormat.count(count),
                  style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: look.muted, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The tutor on a honey-rimmed hexagon, their school and sessions done; Message and Follow.
class _TutorCard extends StatelessWidget {
  const _TutorCard({required this.session, required this.own, required this.onMessage, required this.wide});

  final SessionDetail session;
  final bool own;
  final VoidCallback onMessage;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final t = session.tutor;
    final face = wide ? 60.0 : 52.0;
    final done = t.tutor?.sessionsDone ?? 0;
    final tone = _honeyTone(look);
    return Container(
      decoration: _card(look, wide ? 22 : 20),
      padding: EdgeInsets.all(wide ? 16 : 12),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const ValueKey('session-tutor'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => context.push('/tutor/${t.id}'),
              child: Row(
                children: [
                  Hex(
                    width: face,
                    height: face * 1.15,
                    gradient: _honeyFace,
                    child: HexFace(id: t.id, initials: t.initials, name: t.fullName, avatarUrl: t.avatarUrl, width: face - 6),
                  ),
                  SizedBox(width: wide ? 14 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                t.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: wide ? 17 : 15, fontWeight: FontWeight.w600, color: look.ink),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.verified_rounded, size: wide ? 17 : 15, color: HiveLook.honeyDeep, semanticLabel: 'Tutor'),
                          ],
                        ),
                        if (t.schoolLine.isNotEmpty)
                          Text(t.schoolLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: wide ? 13 : 12, color: look.muted)),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(Icons.co_present_rounded, size: wide ? 15 : 14, color: tone.fg),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '${HiveFormat.count(done)} ${done == 1 ? 'session' : 'sessions'} done',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: tone.fg),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!own) ...[
            const SizedBox(width: 8),
            IconButton(
              key: const ValueKey('session-message'),
              tooltip: 'Message ${_firstName(t.fullName)}',
              onPressed: onMessage,
              style: IconButton.styleFrom(
                foregroundColor: look.ink,
                fixedSize: Size.square(wide ? 42 : 40),
                minimumSize: Size.square(wide ? 42 : 40),
                padding: EdgeInsets.zero,
                side: BorderSide(color: look.line),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
              icon: Icon(Icons.chat_bubble_outline_rounded, size: wide ? 20 : 19),
            ),
            const SizedBox(width: 8),
            FollowButton(tutorId: t.id, tutorName: t.fullName, following: session.following, propolis: true),
          ],
        ],
      ),
    );
  }
}

/// A card's title: an icon on a hexagon, the title and a line under it, and something on the right.
class _CardHead extends StatelessWidget {
  const _CardHead({required this.icon, required this.title, this.subtitle, this.trailing, this.honey = false, required this.wide});

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// A honey hexagon (Topics) rather than a pale one.
  final bool honey;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final w = wide ? 34.0 : 32.0;
    return Row(
      children: [
        Hex(
          width: w,
          height: w * 1.15,
          color: honey ? HiveLook.honey : look.tile,
          child: Icon(icon, size: wide ? 18 : 17, color: honey ? HiveLook.propolis : _honeyTone(look).fg),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: TextStyle(fontSize: wide ? 17 : 16, fontWeight: FontWeight.w600, color: look.ink)),
              ),
              if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12, color: look.muted)),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// The session's topics: each open time, with its own title, what it covers and its price.
class _TopicsCard extends StatelessWidget {
  const _TopicsCard({
    required this.session,
    required this.slots,
    required this.selectedId,
    required this.booked,
    required this.pickable,
    required this.onPick,
    required this.onRetry,
    required this.wide,
  });

  final SessionDetail session;
  final AsyncValue<List<Slot>> slots;
  final String? selectedId;
  final Map<String, Booking> booked;
  final bool Function(Slot) pickable;
  final ValueChanged<String> onPick;
  final VoidCallback onRetry;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final list = slots.value;
    final count = list?.length ?? 0;
    final Widget body;
    if (list == null) {
      body = slots.hasError
          ? Row(
              children: [
                Expanded(child: Text('The topics didn’t load.', style: TextStyle(fontSize: 13, color: look.inkSoft))),
                TextButton(onPressed: onRetry, child: const Text('Try again')),
              ],
            )
          : const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
    } else if (list.isEmpty) {
      body = Text(
        'No topics open right now. Request a topic and the tutor can open one for you.',
        style: TextStyle(fontSize: 13, color: look.inkSoft, height: 1.45),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced(10, [
          for (final t in list)
            _TopicTile(
              slot: t,
              fallbackTitle: session.title,
              price: t.priceOr(session.priceHoney),
              selected: t.id == selectedId,
              enabled: pickable(t),
              booking: booked[t.id],
              onTap: () => onPick(t.id),
              wide: wide,
            ),
        ]),
      );
    }
    return Container(
      decoration: _card(look, wide ? 22 : 20),
      padding: wide ? const EdgeInsets.fromLTRB(22, 20, 22, 20) : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHead(
            icon: Icons.topic_rounded,
            title: 'Topics',
            subtitle: 'Choose the topic you want to catch',
            honey: true,
            wide: wide,
            trailing: count == 0 ? null : _Tag('$count ${count == 1 ? 'topic' : 'topics'}', tone: _honeyTone(look), wide: wide),
          ),
          SizedBox(height: wide ? 14 : 12),
          body,
        ],
      ),
    );
  }
}

/// One topic: its day on a honey hexagon, title, what it covers, a radio; then its hours, where
/// it's held, its price and the seats left (or Booked, Live now, Full).
class _TopicTile extends StatelessWidget {
  const _TopicTile({
    required this.slot,
    required this.fallbackTitle,
    required this.price,
    required this.selected,
    required this.enabled,
    required this.booking,
    required this.onTap,
    required this.wide,
  });

  final Slot slot;
  final String fallbackTitle;
  final int price;
  final bool selected;
  final bool enabled;
  final Booking? booking;
  final VoidCallback onTap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final t = slot;
    final title = t.topic ?? fallbackTitle;
    final radius = BorderRadius.circular(wide ? 18 : 16);
    final status = booking != null
        ? _Tag('Booked', tone: _greenTone(look), icon: Icons.check_circle_rounded, wide: wide)
        : t.live
        ? _Tag('Live now', tone: _fireTone(look), icon: Icons.sensors_rounded, wide: wide)
        : _Tag(
            t.full ? 'Full' : (wide ? '${t.seatsLeft} ${t.seatsLeft == 1 ? 'seat' : 'seats'} left' : '${t.seatsLeft} left'),
            tone: _fireTone(look),
            icon: Icons.local_fire_department_rounded,
            wide: wide,
          );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: TextStyle(fontSize: wide ? 17 : 15, fontWeight: FontWeight.w600, color: look.ink, height: 1.25)),
        if (t.description != null && t.description!.isNotEmpty) ...[
          SizedBox(height: wide ? 6 : 4),
          Text(t.description!, style: TextStyle(fontSize: wide ? 13 : 12, color: look.inkSoft, height: 1.45)),
        ],
      ],
    );
    final facts = Wrap(
      spacing: wide ? 12 : 10,
      runSpacing: 4,
      children: [
        _Fact(icon: Icons.schedule_rounded, color: HiveLook.honeyDeep, label: t.hours, wide: wide),
        _Fact(icon: t.online ? Icons.videocam_rounded : Icons.place_rounded, color: look.green, label: t.where, wide: wide),
      ],
    );
    final Widget body;
    if (wide) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 19), child: _RadioDot(on: selected, size: 24)),
          const SizedBox(width: 14),
          _DayHex(at: t.startsAt, width: 54),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [heading, const SizedBox(height: 8), facts])),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [_PricePill(price: price, big: true), const SizedBox(height: 8), status],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DayHex(at: t.startsAt, width: 46),
              const SizedBox(width: 12),
              Expanded(child: heading),
              const SizedBox(width: 12),
              _RadioDot(on: selected, size: 22),
            ],
          ),
          const SizedBox(height: 10),
          CustomPaint(size: const Size(double.infinity, 1), painter: _DashPainter(look.dark ? look.line : const Color(0xFFEADBBE))),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: facts),
              const SizedBox(width: 8),
              _PricePill(price: price, big: false),
              const SizedBox(width: 6),
              status,
            ],
          ),
        ],
      );
    }
    return Semantics(
      selected: selected,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: selected ? look.softer : look.card,
            borderRadius: radius,
            border: Border.all(color: selected ? HiveLook.honey : look.line, width: 2),
            boxShadow: selected && !look.dark
                ? [BoxShadow(color: const Color(0x33F5A524), blurRadius: wide ? 20 : 16, offset: Offset(0, wide ? 8 : 6))]
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey('slot-${t.id}'),
              borderRadius: radius,
              onTap: enabled ? onTap : null,
              child: Padding(padding: EdgeInsets.all(wide ? 14 : 12), child: body),
            ),
          ),
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.color, required this.label, required this.wide});

  final IconData icon;
  final Color color;
  final String label;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: wide ? 15 : 14, color: color),
        SizedBox(width: wide ? 4 : 3),
        Flexible(child: Text(label, style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted))),
      ],
    );
  }
}

/// "TUE 15" on a honey hexagon (Manila time).
class _DayHex extends StatelessWidget {
  const _DayHex({required this.at, required this.width});

  final DateTime at;
  final double width;

  @override
  Widget build(BuildContext context) {
    final d = HiveFormat.manila(at);
    final big = width >= 50;
    return Hex(
      width: width,
      height: width * 1.15,
      gradient: _honeyFace,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _dows[d.weekday - 1],
            style: TextStyle(fontSize: big ? 10 : 9, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: HiveLook.propolis, height: 1.2),
          ),
          Text('${d.day}', style: TextStyle(fontSize: big ? 22 : 19, fontWeight: FontWeight.w800, color: HiveLook.propolis, height: 1)),
        ],
      ),
    );
  }
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.on, required this.size});

  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: look.card, border: Border.all(color: HiveLook.honey, width: 2)),
      alignment: Alignment.center,
      child: AnimatedOpacity(
        opacity: on ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Container(
          width: size / 2,
          height: size / 2,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: HiveLook.honey),
        ),
      ),
    );
  }
}

/// A topic's price: a honey coin and the amount on propolis.
class _PricePill extends StatelessWidget {
  const _PricePill({required this.price, required this.big});

  final int price;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Semantics(
      label: HiveFormat.honey(price),
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: big ? 12 : 9, vertical: big ? 6 : 3),
        decoration: BoxDecoration(color: look.selectedFill, borderRadius: BorderRadius.circular(big ? 12 : 8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Hex(width: big ? 13 : 10, height: big ? 15 : 12, gradient: _honeyFace),
            SizedBox(width: big ? 6 : 4),
            Text(HiveFormat.count(price), style: TextStyle(fontSize: big ? 18 : 13, fontWeight: FontWeight.w700, color: look.selectedText)),
          ],
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, 0.5), Offset(math.min(x + 3, size.width), 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// What the session is about, then its skills, where the chosen topic is held and how long it is.
class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.session, required this.topic, required this.wide});

  final SessionDetail session;
  final Slot? topic;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final t = topic;
    final tiles = [
      _AboutTile(
        icon: Icons.lightbulb_outline_rounded,
        color: HiveLook.honeyDeep,
        label: 'Skills',
        value: session.skills.isEmpty ? 'Not listed' : session.skills.join(', '),
        wide: wide,
      ),
      _AboutTile(
        icon: t == null || t.online ? Icons.videocam_rounded : Icons.place_rounded,
        color: look.green,
        label: 'Where',
        value: t?.where ?? '—',
        wide: wide,
      ),
      _AboutTile(
        icon: Icons.schedule_rounded,
        color: _violetTone(look).fg,
        label: 'Length',
        value: t == null ? '—' : durationLabel(t.endsAt.difference(t.startsAt)),
        wide: wide,
      ),
    ];
    return Container(
      decoration: _card(look, wide ? 22 : 20),
      padding: wide ? const EdgeInsets.fromLTRB(22, 20, 22, 20) : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHead(icon: Icons.description_outlined, title: 'About this session', wide: wide),
          SizedBox(height: wide ? 16 : 12),
          if (session.description.isNotEmpty) ...[
            Text(
              session.description,
              style: TextStyle(fontSize: wide ? 15 : 14, height: 1.6, color: look.dark ? look.inkSoft : const Color(0xFF4A3B26)),
            ),
            SizedBox(height: wide ? 16 : 12),
            if (wide) ...[Divider(height: 1, thickness: 1, color: look.lineSoft), const SizedBox(height: 16)],
          ],
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _spaced(wide ? 10 : 6, [for (final tile in tiles) Expanded(child: tile)], axis: Axis.horizontal),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutTile extends StatelessWidget {
  const _AboutTile({required this.icon, required this.color, required this.label, required this.value, required this.wide});

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final words = [
      Text(label, style: TextStyle(fontSize: wide ? 11 : 10, color: look.muted)),
      Text(
        value,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: wide ? 14 : 12, fontWeight: FontWeight.w600, color: look.ink),
      ),
    ];
    return Container(
      padding: EdgeInsets.all(wide ? 12 : 10),
      decoration: BoxDecoration(color: look.softer, borderRadius: BorderRadius.circular(wide ? 14 : 12)),
      child: wide
          ? Row(
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: words),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Icon(icon, size: 19, color: color), const SizedBox(height: 4), ...words],
            ),
    );
  }
}

/// What learners said, each with Helpful.
class _ReviewsCard extends ConsumerWidget {
  const _ReviewsCard({required this.session, required this.reviews, required this.wide});

  final SessionDetail session;
  final List<Review> reviews;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final s = session;
    return Container(
      decoration: _card(look, wide ? 22 : 20),
      padding: wide ? const EdgeInsets.fromLTRB(22, 20, 22, 12) : const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHead(
            icon: Icons.star_rounded,
            title: 'Reviews',
            subtitle: s.ratingCount > 0 && s.ratingAvg != null
                ? '${s.ratingAvg!.toStringAsFixed(1)} from ${HiveFormat.count(s.ratingCount)} ${s.ratingCount == 1 ? 'review' : 'reviews'}'
                : null,
            wide: wide,
          ),
          for (final r in reviews) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (r.learner != null) ...[PersonAvatar.of(r.learner!, size: 32), const SizedBox(width: 8)],
                Expanded(
                  child: Text(
                    r.learner?.fullName ?? 'A learner',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: look.ink),
                  ),
                ),
                for (var i = 1; i <= 5; i++)
                  Icon(i <= r.rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 16, color: HiveLook.honey),
              ],
            ),
            if (r.comment.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(r.comment, style: TextStyle(fontSize: 13, color: look.inkSoft, height: 1.45)),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: look.muted, visualDensity: VisualDensity.compact),
                onPressed: () async {
                  if (!requireAccount(context, ref, 'Log in to mark reviews helpful.')) return;
                  try {
                    await ref.read(apiProvider).post('/reviews/${r.id}/helpful');
                    ref.invalidate(sessionReviewsProvider(s.id));
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                  }
                },
                icon: const Icon(Icons.thumb_up_alt_outlined, size: 16),
                label: Text('Helpful (${r.helpfulCount})'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// When the reminder comes: the server sends one 15 minutes before each booked topic.
class _Reminder extends StatelessWidget {
  const _Reminder({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 14, vertical: wide ? 14 : 12),
      decoration: BoxDecoration(color: look.soft, borderRadius: BorderRadius.circular(wide ? 18 : 16)),
      child: Row(
        children: [
          Icon(Icons.notifications_active_outlined, size: wide ? 22 : 20, color: HiveLook.honeyDeep),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'We’ll remind you '),
                  TextSpan(text: '15 minutes', style: TextStyle(fontWeight: FontWeight.w700, color: look.ink)),
                  const TextSpan(text: ' before it starts.'),
                ],
              ),
              style: TextStyle(fontSize: 12, color: look.inkSoft, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Booking: the bar (phones) and the panel (wide windows)

const _barBackdrop = Backdrop(
  degrees: 160,
  colors: [Color(0xFF36271A), Color(0xFF1D140A)],
  glows: [
    Glow(Color(0x47FFC24A), x: 0, y: 0, rx: 0.5, ry: 0.8),
    Glow(Color(0x40F5A524), x: 1, y: 1.2, rx: 0.4, ry: 1.2),
  ],
);

const _panelBackdrop = Backdrop(
  degrees: 165,
  colors: [Color(0xFF36271A), Color(0xFF1D140A)],
  glows: [
    Glow(Color(0x52FFC24A), x: 0, y: 0, rx: 0.6, ry: 0.5),
    Glow(Color(0x40E8890C), x: 1, y: 1, rx: 0.6, ry: 0.5),
  ],
);

class _BackdropBox extends CustomPainter {
  const _BackdropBox(this.backdrop);

  final Backdrop backdrop;

  @override
  void paint(Canvas canvas, Size size) => backdrop.paint(canvas, Offset.zero & size);

  @override
  bool shouldRepaint(_BackdropBox old) => old.backdrop != backdrop;
}

/// Catch the Skill!: honey, with light passing over it, and the price when there's room.
class _CatchButton extends StatelessWidget {
  const _CatchButton({super.key, required this.onPressed, required this.height, this.price});

  final VoidCallback? onPressed;
  final double height;
  final int? price;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(height >= 54 ? 16 : 15);
    final big = price != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Squish(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [HiveLook.honeyBright, HiveLook.honey]),
            boxShadow: enabled ? const [BoxShadow(color: Color(0x59F5A524), blurRadius: 16, offset: Offset(0, 6))] : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                if (enabled)
                  const Positioned.fill(
                    child: SparkleLayer(Sparkles(sheen: Sheen(width: 0.3, color: Color(0x73FFFFFF), period: 4, delay: 1))),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: onPressed,
                    child: SizedBox(
                      height: height,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.emoji_nature_rounded, size: big ? 20 : 19, color: HiveLook.propolis),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                'Catch the Skill!',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: hiveText(big ? 16 : 14, weight: FontWeight.w700, color: HiveLook.propolis),
                              ),
                            ),
                            if (big) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(color: const Color(0x242A1E0E), borderRadius: BorderRadius.circular(9)),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Hex(width: 11, height: 13, color: HiveLook.propolis),
                                    const SizedBox(width: 5),
                                    Text(HiveFormat.count(price!), style: hiveText(14, weight: FontWeight.w700, color: HiveLook.propolis)),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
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

ButtonStyle _onDarkOutline(double height) => OutlinedButton.styleFrom(
  foregroundColor: HiveLook.honeyBright,
  backgroundColor: const Color(0x0AFFFFFF),
  side: const BorderSide(color: Color(0x59FFC24A)),
  minimumSize: Size(0, height),
  padding: const EdgeInsets.symmetric(horizontal: 12),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(height >= 50 ? 15 : 14)),
  textStyle: hiveText(height >= 50 ? 13 : 14, weight: FontWeight.w500),
);

ButtonStyle _honeyStyle(double height) => FilledButton.styleFrom(
  backgroundColor: HiveLook.honey,
  foregroundColor: HiveLook.propolis,
  minimumSize: Size(0, height),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(height >= 50 ? 15 : 14)),
  textStyle: hiveText(14, weight: FontWeight.w600),
);

/// Phones (and wide windows without room for the panel): the dark bar at the bottom.
class _BookBar extends StatelessWidget {
  const _BookBar({required this.choice, required this.maxWidth});

  final _Choice choice;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    const top = BorderRadius.vertical(top: Radius.circular(24));
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: top,
        boxShadow: [BoxShadow(color: Color(0x402A1E0E), blurRadius: 30, offset: Offset(0, -10))],
      ),
      child: ClipRRect(
        borderRadius: top,
        child: CustomPaint(
          painter: const _BackdropBox(_barBackdrop),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: _content(context)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final c = choice;
    const muted = TextStyle(fontSize: 11, color: _onDarkMuted);
    if (c.own) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Hex(width: 30, height: 34, gradient: _honeyFace, child: Icon(Icons.emoji_nature_rounded, size: 17, color: HiveLook.propolis)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your session', style: muted),
                    Text(
                      c.openCount == 0 ? 'No topics open' : '${c.openCount} ${c.openCount == 1 ? 'topic' : 'topics'} open',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('session-more-topics'),
            style: _honeyStyle(50),
            onPressed: c.onMore,
            icon: const Icon(Icons.add_rounded, size: 19),
            label: const Text('Open more topics'),
          ),
        ],
      );
    }
    final booking = c.booking;
    if (booking != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, size: 28, color: _bookedGreen),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('You’re in!', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    Text(
                      '${c.title} · ${c.day} · ${HiveFormat.time(c.topic!.startsAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: _onDarkMuted),
                    ),
                  ],
                ),
              ),
              if (c.onCancel != null) _CancelButton(choice: c),
            ],
          ),
          const SizedBox(height: 12),
          c.onJoin != null
              ? FilledButton.icon(
                  key: const ValueKey('session-join'),
                  style: _honeyStyle(50),
                  onPressed: c.onJoin,
                  icon: const Icon(Icons.videocam_rounded, size: 19),
                  label: const Text('Join now'),
                )
              : FilledButton.icon(
                  key: const ValueKey('session-bookings'),
                  style: _honeyStyle(50),
                  onPressed: c.onBookings,
                  icon: const Icon(Icons.event_rounded, size: 19),
                  label: const Text('View in Bookings'),
                ),
        ],
      );
    }
    final t = c.topic;
    final balance = c.balanceLabel;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (t != null) ...[
              Hex(
                width: 30,
                height: 34,
                gradient: _honeyFace,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(
                    child: Text(
                      HiveFormat.count(c.price),
                      semanticsLabel: HiveFormat.honey(c.price),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: HiveLook.propolis),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t == null ? 'No topic open' : 'Selected topic', style: muted),
                  Text(
                    t == null ? 'Request one from ${_firstName(c.session.tutor.fullName)}' : '${c.title} · ${c.dowDay}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            if (balance != null) ...[
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Your honey', style: muted),
                  Text(
                    balance,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.short ? _cancelRed : HiveLook.honeyBright,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            // Narrow phones keep the room for Catch the Skill!; the request is an icon there.
            final roomy = box.maxWidth >= 330;
            return Row(
              children: [
                if (roomy)
                  OutlinedButton.icon(
                    key: const ValueKey('session-request'),
                    style: _onDarkOutline(50),
                    onPressed: c.onRequest,
                    icon: const Icon(Icons.edit_calendar_rounded, size: 18),
                    label: const Text('Request a topic'),
                  )
                else
                  OutlinedButton(
                    key: const ValueKey('session-request'),
                    style: _onDarkOutline(50).copyWith(minimumSize: const WidgetStatePropertyAll(Size(50, 50))),
                    onPressed: c.onRequest,
                    child: const Icon(Icons.edit_calendar_rounded, size: 18, semanticLabel: 'Request a topic'),
                  ),
                const SizedBox(width: 8),
                Expanded(child: _CatchButton(key: const ValueKey('session-book'), onPressed: c.onBook, height: 50)),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.choice});

  final _Choice choice;

  @override
  Widget build(BuildContext context) {
    if (choice.cancelling) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _cancelRed)),
      );
    }
    return TextButton(
      key: const ValueKey('session-cancel'),
      style: TextButton.styleFrom(foregroundColor: _cancelRed, textStyle: hiveText(13, weight: FontWeight.w500)),
      onPressed: choice.onCancel,
      child: const Text('Cancel'),
    );
  }
}

/// Wide windows: the dark panel beside the page.
class _BookPanel extends StatelessWidget {
  const _BookPanel({required this.choice});

  final _Choice choice;

  @override
  Widget build(BuildContext context) {
    final c = choice;
    final t = c.topic;
    final booking = c.booking;
    final balance = c.balanceLabel;
    const muted = TextStyle(fontSize: 12, color: _onDarkMuted);
    final top = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Topic price', style: muted),
              if (t == null)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('No topic open', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                )
              else
                Row(
                  children: [
                    const Hex(width: 22, height: 25, gradient: _honeyFace),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        HiveFormat.count(c.price),
                        semanticsLabel: HiveFormat.honey(c.price),
                        style: hiveTitle(34, color: Colors.white, height: 1.1),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (balance != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text('Your honey', style: muted),
              Text(
                balance,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.short ? _cancelRed : HiveLook.honeyBright,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
      ],
    );

    final Widget actions;
    if (c.own) {
      actions = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            c.openCount == 0 ? 'This is your session. No topics are open.' : 'This is your session.',
            style: const TextStyle(fontSize: 13, color: _onDarkMuted),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('session-more-topics'),
            style: _honeyStyle(50),
            onPressed: c.onMore,
            icon: const Icon(Icons.add_rounded, size: 19),
            label: const Text('Open more topics'),
          ),
        ],
      );
    } else if (booking != null) {
      actions = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0x332E8A5A),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x598FD3A8)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, size: 28, color: _bookedGreen),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('You’re in!', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Text(
                        '${c.day} · ${HiveFormat.time(t!.startsAt)} · ${HiveFormat.honey(booking.paidHoney)} paid',
                        style: const TextStyle(fontSize: 12, color: _onDarkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: c.onJoin != null
                    ? FilledButton.icon(
                        key: const ValueKey('session-join'),
                        style: _honeyStyle(46),
                        onPressed: c.onJoin,
                        icon: const Icon(Icons.videocam_rounded, size: 19),
                        label: const Text('Join now'),
                      )
                    : FilledButton.icon(
                        key: const ValueKey('session-bookings'),
                        style: _honeyStyle(46),
                        onPressed: c.onBookings,
                        icon: const Icon(Icons.event_rounded, size: 19),
                        label: const Text('View in Bookings'),
                      ),
              ),
              if (c.onCancel != null) _CancelButton(choice: c),
            ],
          ),
        ],
      );
    } else {
      actions = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CatchButton(key: const ValueKey('session-book'), onPressed: c.onBook, height: 54, price: t == null ? null : c.price),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('session-request'),
                  style: _onDarkOutline(46),
                  onPressed: c.onRequest,
                  icon: const Icon(Icons.edit_calendar_rounded, size: 19),
                  label: const Text('Request a topic'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('session-ask'),
                style: _onDarkOutline(46).copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(46, 46)),
                  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                ),
                onPressed: c.onMessage,
                child: Tooltip(
                  message: 'Ask ${_firstName(c.session.tutor.fullName)}',
                  child: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return GlowCard(
      backdrop: _panelBackdrop,
      radius: 24,
      padding: const EdgeInsets.all(20),
      shadows: const [BoxShadow(color: Color(0x472A1E0E), blurRadius: 40, offset: Offset(0, 18))],
      sparkles: const Sparkles(
        hexes: [FloatingHex(x: 1, dx: -62, dy: -20, width: 80, height: 92, color: Color(0x1AF5A524), period: 10)],
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            if (t != null) ...[
              const SizedBox(height: 16),
              const Text('Selected topic', style: muted),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0x24F5A524),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: HiveLook.honey, width: 1.5),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(color: const Color(0x2EFFC24A), borderRadius: BorderRadius.circular(10)),
                      child: Column(
                        children: [
                          Text(
                            _dows[HiveFormat.manila(t.startsAt).weekday - 1],
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: HiveLook.honeyBright),
                          ),
                          Text('${HiveFormat.manila(t.startsAt).day}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.1)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text('${t.hours} · ${t.where}', style: const TextStyle(fontSize: 12, color: _onDarkMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _Seats(topic: t),
            ],
            const SizedBox(height: 16),
            actions,
          ],
        ),
      ),
    );
  }
}

/// The chosen topic's seats: a hexagon each (taken ones dim), or a bar for big groups.
class _Seats extends StatelessWidget {
  const _Seats({required this.topic});

  final Slot topic;

  @override
  Widget build(BuildContext context) {
    final t = topic;
    final capacity = math.max(1, t.capacity);
    final left = t.seatsLeft.clamp(0, capacity);
    final taken = capacity - left;
    const muted = TextStyle(fontSize: 12, color: _onDarkMuted);
    return Semantics(
      label: '${HiveFormat.count(left)} of ${HiveFormat.count(capacity)} seats left',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Seats', style: muted)),
              Text(t.full ? 'Full' : '$left ${left == 1 ? 'seat' : 'seats'} left', style: muted),
            ],
          ),
          const SizedBox(height: 6),
          if (capacity <= 12)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (var i = 0; i < capacity; i++)
                  Hex(width: 22, height: 25, color: i < taken ? const Color(0x24FFFFFF) : null, gradient: i < taken ? null : _honeyFace),
              ],
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0x24FFFFFF)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: left / capacity,
                      child: const DecoratedBox(decoration: BoxDecoration(gradient: _honeyFace)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Requesting a topic and checking out

/// "Request a session": what they need help with and when suits them; pops (topic, time).
class SessionRequestDialog extends StatefulWidget {
  const SessionRequestDialog({super.key, this.title = ''});

  final String title;

  @override
  State<SessionRequestDialog> createState() => _SessionRequestDialogState();
}

class _SessionRequestDialogState extends State<SessionRequestDialog> {
  late final _topic = TextEditingController(text: widget.title);
  final _time = TextEditingController();

  @override
  void dispose() {
    _topic.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Request a session'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('The tutor gets a request card in HiveChat and can accept it and open a time for you.'),
          const SizedBox(height: 12),
          TextField(
            controller: _topic,
            decoration: const InputDecoration(labelText: 'What do you need help with?'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _time,
            decoration: const InputDecoration(labelText: 'When suits you? (optional)', hintText: 'e.g. Saturday afternoon'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (_topic.text.trim().length < 2) return;
            Navigator.pop(context, (_topic.text.trim(), _time.text.trim()));
          },
          child: const Text('Send request'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Checkout sheet

Future<void> showCheckoutSheet(BuildContext context, String slotId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => CheckoutSheet(slotId: slotId),
  );
}

/// Voucher, price, discount, you pay, balance after, Top up, Pay N Honey, Add to HiveCart.
class CheckoutSheet extends ConsumerStatefulWidget {
  const CheckoutSheet({super.key, required this.slotId});

  final String slotId;

  @override
  ConsumerState<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends ConsumerState<CheckoutSheet> {
  String? _voucherId;

  Future<void> _pay(Quote q) async {
    try {
      final res = await ref.read(apiProvider).post('/bookings', body: {'slotId': widget.slotId, 'voucherItemId': _voucherId, 'expectedPaidHoney': q.paidHoney});
      ref.read(sessionProvider.notifier).setWallet(WalletState.fromJson(res.obj('wallet')));
      ref.invalidate(bookingsProvider);
      ref.invalidate(sessionSlotsProvider);
      ref.invalidate(missionsProvider);
      final id = res.obj('booking').str('id');
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.pop(context);
      router.push('/booked/$id');
    } catch (e) {
      ref.invalidate(quoteProvider((widget.slotId, _voucherId)));
      if (mounted) showError(context, e);
    }
  }

  Future<void> _addToCart() async {
    try {
      await ref.read(apiProvider).post('/cart/items', body: {'slotId': widget.slotId, 'voucherItemId': _voucherId});
      ref.invalidate(cartProvider);
      if (!mounted) return;
      final router = GoRouter.of(context);
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Added to HiveCart.'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(label: 'View', onPressed: () => router.push('/cart')),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = ref.watch(quoteProvider((widget.slotId, _voucherId)));
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: AsyncView(
          value: quote,
          onRetry: () => ref.invalidate(quoteProvider((widget.slotId, _voucherId))),
          builder: (q) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(q.sessionTitle, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('${q.slot.when} · ${q.slot.where}', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 16),
              if (q.vouchers.isNotEmpty)
                DropdownButtonFormField<String?>(
                  key: const ValueKey('checkout-voucher'),
                  initialValue: _voucherId,
                  decoration: const InputDecoration(labelText: 'Voucher', prefixIcon: Icon(Icons.local_offer_outlined)),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('No voucher')),
                    for (final v in q.vouchers) DropdownMenuItem<String?>(value: v.id, child: Text('${v.name} · −${HiveFormat.honey(v.discountHoney ?? 0)}')),
                  ],
                  onChanged: (v) => setState(() => _voucherId = v),
                ),
              const SizedBox(height: 12),
              _Line('Price', q.priceHoney),
              if (q.discountHoney > 0) _Line('Voucher', -q.discountHoney),
              const Divider(height: 20),
              _Line('You pay', q.paidHoney, bold: true),
              const SizedBox(height: 8),
              _Line('Your balance', q.balance, muted: true),
              _Line('Balance after', q.balanceAfter, muted: true),
              const SizedBox(height: 12),
              if (q.problem != null)
                InfoStrip(text: q.problem!.message, icon: Icons.block_rounded, color: HiveColors.ember, background: HiveColors.ember.withValues(alpha: 0.10))
              else if (q.shortBy > 0)
                InfoStrip(
                  text: 'You need ${HiveFormat.honey(q.shortBy)} more. Top up with GCash, then come back.',
                  icon: Icons.account_balance_wallet_outlined,
                  background: HiveColors.honeySoft,
                  color: HiveColors.propolis,
                )
              else if (q.cancelDeadline != null)
                InfoStrip(text: 'Cancel before ${HiveFormat.dateTime(q.cancelDeadline)} for a full refund.', icon: Icons.verified_user_outlined),
              const SizedBox(height: 16),
              if (q.shortBy > 0 && q.problem == null)
                FilledButton.icon(
                  key: const ValueKey('checkout-topup'),
                  onPressed: () {
                    final router = GoRouter.of(context);
                    Navigator.pop(context);
                    router.go('/wallet');
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Top up'),
                )
              else
                SizedBox(
                  height: 52,
                  child: BusyButton(
                    key: const ValueKey('checkout-pay'),
                    label: 'Pay ${HiveFormat.honey(q.paidHoney)}',
                    onPressed: q.canBook ? () => _pay(q) : null,
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('checkout-add-cart'),
                onPressed: q.problem == null ? _addToCart : null,
                icon: const Icon(Icons.shopping_basket_outlined),
                label: const Text('Add to HiveCart'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.amount, {this.bold = false, this.muted = false});

  final String label;
  final int amount;
  final bool bold;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = bold ? theme.textTheme.titleMedium : theme.textTheme.bodyLarge?.copyWith(color: muted ? theme.colorScheme.onSurfaceVariant : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(amount < 0 ? '−${HiveFormat.honey(-amount)}' : HiveFormat.honey(amount), style: style),
        ],
      ),
    );
  }
}
