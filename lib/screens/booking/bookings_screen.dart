import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_glow.dart';
import '../../widgets/hive_look.dart';
import '../../widgets/pictures.dart';
import '../home/home_frame.dart';
import '../home/home_sections.dart';

/// My bookings, as the Bookings design draws them: Upcoming | Past (under the honey bar on
/// phones, beside the title on wide windows); the next session on a dark card counting down to
/// it, the ones after it under "Later on"; past sessions to rate and book again; and on wide
/// windows the month with your sessions on it and when you'll be reminded.

enum _Tab { upcoming, past }

/// Text on the dark cards that isn't the main thing.
const _onDarkMuted = Color(0xFFC9BBA0);

class BookingsScreen extends ConsumerStatefulWidget {
  const BookingsScreen({super.key});

  @override
  ConsumerState<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends ConsumerState<BookingsScreen> {
  static const _asideWidth = 300.0;
  static const _asideGap = 24.0;
  static const _mainMax = 820.0;

  /// The window width (beside the sidebar) from which the month sits beside the list.
  static const _asideFrom = 1000.0;

  _Tab _tab = _Tab.upcoming;

  Future<void> _refresh() async {
    ref.invalidate(bookingsProvider);
    try {
      await Future.wait([ref.read(bookingsProvider(_Tab.upcoming.name).future), ref.read(bookingsProvider(_Tab.past.name).future)]);
    } catch (_) {
      // The list shows what went wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = !isWide(context);
    final upcoming = ref.watch(bookingsProvider(_Tab.upcoming.name));
    final past = ref.watch(bookingsProvider(_Tab.past.name));
    final toggle = _TabSwitch(tab: _tab, upcoming: upcoming.value, past: past.value, phone: phone, onChanged: (t) => setState(() => _tab = t));
    return HomeFrame(
      phoneSearch: toggle,
      body: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final gap = HomeFrame.topGap(context);
          if (phone) {
            final side = math.max(14.0, (width - 600) / 2);
            return _list(EdgeInsets.fromLTRB(side, gap, side, 24), wide: false, cardsWide: false);
          }
          final aside = width >= _asideFrom;
          final room = aside ? _asideGap + _asideWidth : 0.0;
          final main = math.min(_mainMax, width - 56 - room);
          final side = math.max(28.0, (width - main - room) / 2);
          final title = _PageTitle(toggle: toggle);
          if (!aside) return _list(EdgeInsets.fromLTRB(side, gap, side, 28), wide: true, cardsWide: main >= 600, title: title);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: side + main, child: _list(EdgeInsets.fromLTRB(side, gap, 0, 28), wide: true, cardsWide: main >= 600, title: title)),
              const SizedBox(width: _asideGap),
              SizedBox(
                width: _asideWidth,
                child: ListView(
                  key: const ValueKey('bookings-aside'),
                  primary: false,
                  padding: EdgeInsets.only(top: gap, bottom: 24),
                  children: [
                    Entrance(
                      delay: const Duration(milliseconds: 200),
                      child: _MonthCard(upcoming: upcoming.value?.items ?? const [], past: past.value?.items ?? const []),
                    ),
                    const SizedBox(height: 16),
                    const Entrance(delay: Duration(milliseconds: 300), child: _ReminderCard()),
                  ],
                ),
              ),
              SizedBox(width: side),
            ],
          );
        },
      ),
    );
  }

  Widget _list(EdgeInsets padding, {required bool wide, required bool cardsWide, Widget? title}) {
    return RefreshIndicator(
      color: HiveLook.propolis,
      backgroundColor: HiveLook.honey,
      onRefresh: _refresh,
      child: ListView(
        key: ValueKey('bookings-${_tab.name}'),
        padding: padding,
        children: [
          if (title != null) ...[Entrance(delay: const Duration(milliseconds: 50), child: title), const SizedBox(height: 20)],
          ..._content(wide: wide, cardsWide: cardsWide),
        ],
      ),
    );
  }

  List<Widget> _content({required bool wide, required bool cardsWide}) {
    final value = ref.watch(bookingsProvider(_tab.name));
    final data = value.value;
    if (data == null) {
      if (value.hasError) return [ErrorView(error: value.error!, onRetry: () => ref.invalidate(bookingsProvider(_tab.name)))];
      return const [Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))];
    }
    final items = data.items;
    final gap = wide ? 20.0 : 14.0;
    Duration delay(int i) => Duration(milliseconds: 100 + 60 * math.min(i, 5));
    if (items.isEmpty) return [Entrance(delay: delay(0), child: _EmptyCard(upcoming: _tab == _Tab.upcoming, wide: wide))];
    if (_tab == _Tab.past) {
      return [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: gap),
            child: Entrance(delay: delay(i), child: _BookingCard(key: ValueKey('booking-${items[i].id}'), booking: items[i], wide: cardsWide)),
          ),
      ];
    }
    return [
      Entrance(delay: delay(0), child: _NextUpCard(key: ValueKey('booking-${items.first.id}'), booking: items.first, wide: cardsWide)),
      if (items.length > 1) ...[
        SizedBox(height: gap + (wide ? 6 : 4)),
        SectionHeading('Later on', icon: Icons.upcoming_rounded, size: wide ? 16 : 15),
        SizedBox(height: gap),
        for (var i = 1; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: gap),
            child: Entrance(delay: delay(i), child: _BookingCard(key: ValueKey('booking-${items[i].id}'), booking: items[i], wide: cardsWide)),
          ),
      ],
    ];
  }
}

// ---------------------------------------------------------------------------------------------
// The top of the page

/// Wide windows: "Bookings" and what it holds, with Upcoming | Past at the right.
class _PageTitle extends StatelessWidget {
  const _PageTitle({required this.toggle});

  final Widget toggle;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(container: true, header: true, child: Text('Bookings', style: hiveTitle(30, color: look.ink))),
        const SizedBox(height: 2),
        Text('Every session you’ve booked in the hive', style: TextStyle(fontSize: 14, color: look.muted)),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 520
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [words, const SizedBox(height: 14), toggle])
          : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: words), const SizedBox(width: 16), toggle]),
    );
  }
}

/// Upcoming | Past, each with how many: on the honey bar's cream (phones) or a white strip.
class _TabSwitch extends StatelessWidget {
  const _TabSwitch({required this.tab, required this.upcoming, required this.past, required this.phone, required this.onChanged});

  final _Tab tab;
  final PageOf<Booking>? upcoming;
  final PageOf<Booking>? past;
  final bool phone;
  final ValueChanged<_Tab> onChanged;

  static String? _count(PageOf<Booking>? page) => page == null ? null : '${page.items.length}${page.hasMore ? '+' : ''}';

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    Widget part(_Tab t, IconData icon, String label, String? count) => _TabPart(
      key: ValueKey('bookings-tab-${t.name}'),
      icon: icon,
      label: label,
      count: count,
      selected: tab == t,
      phone: phone,
      onTap: () {
        if (tab != t) onChanged(t);
      },
    );
    final up = part(_Tab.upcoming, Icons.upcoming_rounded, 'Upcoming', _count(upcoming));
    final done = part(_Tab.past, Icons.history_rounded, 'Past', _count(past));
    if (phone) {
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: HiveLook.honeyCream, borderRadius: BorderRadius.circular(22)),
        child: Row(children: [Expanded(child: up), const SizedBox(width: 2), Expanded(child: done)]),
      );
    }
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: look.card,
        border: Border.all(color: look.line),
        borderRadius: BorderRadius.circular(14),
        boxShadow: look.dark ? null : const [BoxShadow(color: Color(0x0F8A5A10), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [up, const SizedBox(width: 2), done]),
    );
  }
}

class _TabPart extends StatelessWidget {
  const _TabPart({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.phone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? count;
  final bool selected;
  final bool phone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    // On the honey bar the colours are the bar's in both themes.
    final fill = phone ? HiveLook.propolis : look.selectedFill;
    final text = selected ? (phone ? HiveLook.honeyBright : look.selectedText) : (phone ? const Color(0xFF6E5D44) : look.inkSoft);
    final Color badge;
    final Color badgeText;
    if (selected) {
      badge = phone || !look.dark ? HiveLook.honey : HiveLook.propolis;
      badgeText = phone || !look.dark ? HiveLook.propolis : HiveLook.honeyBright;
    } else {
      badge = phone || !look.dark ? const Color(0xFFF3E6CC) : look.soft;
      badgeText = phone ? HiveLook.propolis : look.ink;
    }
    final radius = BorderRadius.circular(phone ? 18 : 10);
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? fill : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          hoverColor: phone ? HiveLook.propolis.withValues(alpha: 0.06) : look.softer,
          child: Container(
            height: phone ? 36 : 38,
            padding: EdgeInsets.symmetric(horizontal: phone ? 8 : 16),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: phone ? 17 : 18, color: text),
                SizedBox(width: phone ? 6 : 7),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hiveText(13, weight: selected ? FontWeight.w600 : FontWeight.w500, color: text),
                  ),
                ),
                if (count != null) ...[
                  SizedBox(width: phone ? 6 : 7),
                  Container(
                    constraints: BoxConstraints(minWidth: phone ? 18 : 20),
                    height: phone ? 18 : 20,
                    padding: EdgeInsets.symmetric(horizontal: phone ? 5 : 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: badge, borderRadius: BorderRadius.circular(10)),
                    child: Text(count!, style: TextStyle(fontSize: phone ? 10 : 11, fontWeight: FontWeight.w600, color: badgeText, height: 1)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// What the cards do

/// Opens a chat with the tutor.
Future<void> _message(BuildContext context, WidgetRef ref, Booking b) async {
  final tutor = b.tutor;
  if (tutor == null) return;
  try {
    final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': tutor.id});
    if (context.mounted) context.push('/chat/${res.obj('conversation').str('id')}');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Opens a new event in Google Calendar with the session's time, title and place filled in.
Future<void> _addToCalendar(BuildContext context, WidgetRef ref, Booking b) async {
  String utc(DateTime t) {
    final u = t.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
  }

  final slot = b.slot;
  final uri = Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': b.sessionTitle,
    'dates': '${utc(b.startsAt)}/${utc(b.endsAt)}',
    'details': [if (b.tutor != null) 'With ${b.tutor!.fullName}.', 'Booked on SkillHive.'].join(' '),
    'location': slot == null || slot.online ? 'Online, in SkillHive' : (slot.venue ?? ''),
  });
  final opened = await ref.read(urlOpenerProvider)(uri);
  if (!opened && context.mounted) showMessage(context, 'Couldn’t open your calendar.');
}

/// Asks for stars (starting at [stars]) and a few words, then sends the review.
Future<void> _rate(BuildContext context, WidgetRef ref, Booking b, int stars) async {
  final result = await showDialog<(int, String)>(context: context, builder: (_) => _ReviewDialog(title: b.sessionTitle, initial: stars));
  if (result == null) return;
  try {
    await ref.read(apiProvider).post('/bookings/${b.id}/review', body: {'rating': result.$1, 'comment': result.$2});
    ref.invalidate(bookingsProvider);
    ref.invalidate(missionsProvider);
    if (context.mounted) showMessage(context, 'Thanks for rating!');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

String _refundLabel(Booking b) => 'You’ll get your ${HiveFormat.honey(b.paidHoney)}${b.voucher != null ? ' and your voucher' : ''} back.';

/// Cancelling asks first, on the card itself.
mixin _Cancelling<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool confirming = false;
  bool cancelling = false;

  void askCancel() => setState(() => confirming = true);
  void keepIt() => setState(() => confirming = false);

  Future<void> doCancel(Booking b) async {
    setState(() => cancelling = true);
    try {
      await ref.read(apiProvider).post('/bookings/${b.id}/cancel');
      ref.invalidate(bookingsProvider);
      await ref.read(sessionProvider.notifier).refreshMe();
      if (mounted) showMessage(context, 'Booking cancelled. ${HiveFormat.honey(b.paidHoney)} is back in your wallet.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) {
      setState(() {
        cancelling = false;
        confirming = false;
      });
    }
  }
}

// ---------------------------------------------------------------------------------------------
// The next session

/// The next session on a dark card: its picture, Next up and the countdown, what it's about,
/// when, where, the price and the seats, then Join (once the tutor is live), Message, Add to
/// calendar and Cancel.
class _NextUpCard extends ConsumerStatefulWidget {
  const _NextUpCard({super.key, required this.booking, required this.wide});

  final Booking booking;

  /// The picture beside the words rather than above them.
  final bool wide;

  @override
  ConsumerState<_NextUpCard> createState() => _NextUpCardState();
}

class _NextUpCardState extends ConsumerState<_NextUpCard> with _Cancelling<_NextUpCard> {
  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final wide = widget.wide;
    final backdrop = wide
        ? const Backdrop(
            degrees: 160,
            colors: [Color(0xFF36271A), Color(0xFF1D140A)],
            glows: [
              Glow(Color(0x47FFC24A), x: 0.45, y: 0, rx: 0.4, ry: 0.9),
              Glow(Color(0x40E8890C), x: 1, y: 1, rx: 0.4, ry: 0.7),
            ],
          )
        : const Backdrop(
            degrees: 160,
            colors: [Color(0xFF36271A), Color(0xFF1D140A)],
            glows: [
              Glow(Color(0x47FFC24A), x: 0, y: 0.4, rx: 0.7, ry: 0.4),
              Glow(Color(0x40E8890C), x: 1, y: 1, rx: 0.6, ry: 0.4),
            ],
          );
    final sparkles = wide
        ? const Sparkles(
            hexes: [
              FloatingHex(x: 1, dx: -90, dy: -24, width: 110, height: 127, color: Color(0x12F5A524), period: 12),
              FloatingHex(x: 1, dx: -164, y: 1, dy: -33, width: 44, height: 51, color: Color(0x1AFFC24A), period: 9, delay: 1),
            ],
            // In the padding, where no words reach: over the facts a spark reads as a full stop.
            twinkles: [
              Twinkle(x: 1, dx: -14.5, y: 0.42, period: 2.6),
              Twinkle(x: 0.7, y: 1, dy: -13, size: 4, color: Color(0xFFFFD27A), period: 3.2, delay: 0.8, glow: 8),
            ],
          )
        : const Sparkles(
            hexes: [FloatingHex(x: 1, dx: -54, y: 0.46, width: 70, height: 81, color: Color(0x14F5A524), period: 11)],
            twinkles: [Twinkle(x: 1, dx: -9.5, y: 0.62, period: 2.6)],
          );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _spaced(wide ? 14 : 11, [
        _heroTop(b, wide),
        Text(b.sessionTitle, style: hiveTitle(wide ? 26 : 21, color: Colors.white, height: 1.2)),
        if (b.tutor != null) _TutorLine(person: b.tutor!, wide: wide, onDark: true),
        if (b.sessionDescription.isNotEmpty)
          Text(
            b.sessionDescription,
            maxLines: wide ? 4 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: wide ? 14 : 13, color: HiveLook.sand, height: wide ? 1.55 : 1.5),
          ),
        _HeroFacts(booking: b, wide: wide),
        if (b.sessionSkills.isNotEmpty)
          Wrap(spacing: 6, runSpacing: 6, children: [for (final s in b.sessionSkills.take(6)) _HeroTag(s)]),
        if (confirming) _confirmBox(b, wide) else _actions(b, wide),
      ]),
    );
    return GlowCard(
      backdrop: backdrop,
      sparkles: sparkles,
      radius: wide ? 26 : 24,
      shadows: [BoxShadow(color: const Color(0x402A1E0E), blurRadius: wide ? 36 : 30, offset: Offset(0, wide ? 16 : 14))],
      child: wide
          ? LayoutBuilder(
              builder: (context, box) {
                final photo = math.max(260.0, box.maxWidth * 0.4);
                return Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: photo),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 348),
                        child: Padding(padding: const EdgeInsets.fromLTRB(12, 24, 26, 22), child: details),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      top: 14,
                      bottom: 14,
                      width: photo - 28,
                      child: ClipRRect(borderRadius: BorderRadius.circular(18), child: _Cover(booking: b, big: true)),
                    ),
                  ],
                );
              },
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(height: 180, child: _Cover(booking: b))),
                ),
                Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), child: details),
              ],
            ),
    );
  }

  /// Next up, Booked (or Live now) and the countdown.
  Widget _heroTop(Booking b, bool wide) {
    final live = b.slot?.live == true;
    return Row(
      children: [
        PulseRing(
          radius: 8,
          period: 1.8,
          delay: 1,
          child: _Pill(
            icon: Icons.bolt_rounded,
            label: 'Next up',
            color: HiveLook.propolis,
            background: HiveLook.honey,
            wide: wide,
          ),
        ),
        const SizedBox(width: 6),
        // Expanded, not Flexible beside a Spacer: the countdown keeps to the right edge.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: live
                ? _Pill(icon: Icons.sensors_rounded, label: 'Live now', color: Colors.white, background: HiveLook.red, wide: wide)
                : _Pill(
                    icon: Icons.check_circle_rounded,
                    label: 'Booked',
                    color: const Color(0xFF8FD3A8),
                    background: const Color(0x2E2E8A5A),
                    wide: wide,
                  ),
          ),
        ),
        if (!live) ...[const SizedBox(width: 8), _Countdown(start: b.startsAt, wide: wide)],
      ],
    );
  }

  Widget _actions(Booking b, bool wide) {
    final slot = b.slot;
    final first = b.tutor?.fullName.split(' ').first ?? 'the tutor';
    Widget? join;
    if (slot != null && slot.live && slot.online) {
      join = _JoinButton(key: ValueKey('join-${b.id}'), wide: wide, onTap: () => context.push('/call/${slot.id}'));
    } else if (slot != null && slot.live) {
      join = _HeroNote(icon: Icons.location_on_rounded, text: 'Happening now · ${slot.where}', wide: wide);
    } else if (slot == null || slot.online) {
      join = _HeroNote(icon: Icons.lock_clock_rounded, text: 'Join opens when $first goes live', wide: wide);
    }
    final message = b.tutor == null
        ? null
        : _HeroButton(
            key: ValueKey('message-${b.id}'),
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Message',
            onTap: () => _message(context, ref, b),
          );
    final calendar = _HeroButton(
      key: ValueKey('calendar-${b.id}'),
      icon: Icons.event_rounded,
      label: wide ? 'Add to calendar' : 'Calendar',
      onTap: () => _addToCalendar(context, ref, b),
    );
    final cancel = !b.canCancel
        ? null
        : TextButton(
            key: ValueKey('cancel-${b.id}'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFF2A49A),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: hiveText(13, weight: FontWeight.w500),
            ),
            onPressed: askCancel,
            child: Text(wide ? 'Cancel booking' : 'Cancel'),
          );
    if (wide) {
      // Cancel stays level with the buttons when Join's note takes a line of its own.
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 8, children: [?join, ?message, calendar]),
          ),
          ?cancel,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _spaced(8, [
        ?join,
        Row(
          children: [
            if (message != null) ...[Expanded(child: message), const SizedBox(width: 6)],
            Expanded(child: calendar),
            if (cancel != null) ...[const SizedBox(width: 6), cancel],
          ],
        ),
      ]),
    );
  }

  Widget _confirmBox(Booking b, bool wide) {
    final question = Text('Cancel this booking? ${_refundLabel(b)}', style: TextStyle(fontSize: 13, color: Colors.white, height: 1.4));
    final keep = _ConfirmButton(
      key: ValueKey('cancel-keep-${b.id}'),
      label: 'Keep it',
      background: Colors.white.withValues(alpha: 0.1),
      color: Colors.white,
      height: wide ? 38 : 44,
      onTap: cancelling ? null : keepIt,
    );
    final yes = _ConfirmButton(
      key: ValueKey('cancel-yes-${b.id}'),
      label: 'Yes, cancel',
      background: HiveLook.red,
      color: Colors.white,
      strong: true,
      busy: cancelling,
      height: wide ? 38 : 44,
      onTap: cancelling ? null : () => doCancel(b),
    );
    return Entrance(
      pop: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: wide ? 10 : 12),
        decoration: BoxDecoration(color: const Color(0x24E5484D), borderRadius: BorderRadius.circular(14)),
        child: wide
            ? Row(
                children: [
                  const Icon(Icons.help_rounded, size: 20, color: Color(0xFFFF8A7A)),
                  const SizedBox(width: 10),
                  Expanded(child: question),
                  const SizedBox(width: 10),
                  keep,
                  const SizedBox(width: 10),
                  yes,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  question,
                  const SizedBox(height: 8),
                  Row(children: [Expanded(child: keep), const SizedBox(width: 6), Expanded(child: yes)]),
                ],
              ),
      ),
    );
  }
}

/// "Starts in 2d 4h", ticking on while the page is open.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.start, required this.wide});

  final DateTime start;
  final bool wide;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _left(Duration d) {
    if (d.inMinutes <= 0) return 'now';
    final days = d.inDays;
    final hours = d.inHours % 24;
    final minutes = d.inMinutes % 60;
    if (days > 0) return '${days}d ${hours}h';
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  @override
  Widget build(BuildContext context) {
    final left = _left(widget.start.difference(DateTime.now()));
    final wide = widget.wide;
    return Semantics(
      label: left == 'now' ? 'Starting now' : 'Starts in $left',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(left == 'now' ? 'Starting' : 'Starts in', style: TextStyle(fontSize: wide ? 11 : 10, color: _onDarkMuted, height: 1.1)),
          Text(
            left,
            style: hiveTitle(
              wide ? 22 : 18,
              weight: FontWeight.w600,
              color: HiveLook.honeyBright,
              height: 1.1,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

/// When, where, the price and the seats, two by two.
class _HeroFacts extends StatelessWidget {
  const _HeroFacts({required this.booking, required this.wide});

  final Booking booking;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final slot = b.slot;
    final online = slot == null || slot.online;
    final length = durationLabel(b.endsAt.difference(b.startsAt));
    final cap = slot?.capacity ?? 1;
    final taken = slot == null ? 1 : (cap - slot.seatsLeft).clamp(0, cap);
    final tiles = [
      _HeroTile(
        icon: const Icon(Icons.calendar_month_rounded),
        title: HiveFormat.calendarDay(HiveFormat.manilaYmd(b.startsAt)),
        sub: wide ? '${timeRange(b.startsAt, b.endsAt)} · $length' : timeRange(b.startsAt, b.endsAt),
        wide: wide,
      ),
      _HeroTile(
        icon: Icon(online ? Icons.videocam_rounded : Icons.location_on_rounded),
        title: online ? 'Online' : 'Face to face',
        sub: online ? 'Video call in SkillHive' : (slot.venue ?? 'Venue to follow'),
        wide: wide,
      ),
      _HeroTile(
        icon: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Hex(width: wide ? 16 : 14, height: wide ? 18 : 16, color: HiveLook.honey)),
        title: HiveFormat.honey(b.paidHoney),
        sub: b.discountHoney > 0 ? 'Voucher took off ${HiveFormat.count(b.discountHoney)}' : 'Paid from your wallet',
        wide: wide,
      ),
      _HeroTile(
        icon: const Icon(Icons.group_rounded),
        title: cap <= 1 ? 'One-on-one' : '$taken of $cap seats filled',
        sub: wide ? (cap <= 1 ? 'Just you and your tutor' : 'Small group') : '$length session',
        wide: wide,
      ),
    ];
    final gap = wide ? 8.0 : 6.0;
    return Column(
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: tiles[0]), SizedBox(width: gap), Expanded(child: tiles[1])]),
        SizedBox(height: gap),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: tiles[2]), SizedBox(width: gap), Expanded(child: tiles[3])]),
      ],
    );
  }
}

class _HeroTile extends StatelessWidget {
  const _HeroTile({required this.icon, required this.title, required this.sub, required this.wide});

  final Widget icon;
  final String title;
  final String sub;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 10, vertical: wide ? 10 : 9),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(wide ? 14 : 12)),
      child: Row(
        children: [
          IconTheme.merge(data: IconThemeData(size: wide ? 20 : 18, color: HiveLook.honeyBright), child: icon),
          SizedBox(width: wide ? 10 : 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: wide ? 13 : 12, fontWeight: FontWeight.w600, color: Colors.white),
                ),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: wide ? 11 : 10, color: _onDarkMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroTag extends StatelessWidget {
  const _HeroTag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: HiveLook.honeyBright.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text('#$text', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: HiveLook.honeyBright)),
    );
  }
}

/// Join session: honey, with a sheen sweeping across.
class _JoinButton extends StatelessWidget {
  const _JoinButton({super.key, required this.wide, required this.onTap});

  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      height: wide ? 44 : 48,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 8),
        child: Row(
          mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.videocam_rounded, size: 19, color: HiveLook.propolis),
            const SizedBox(width: 7),
            Text('Join session', style: hiveText(14, weight: FontWeight.w600, color: HiveLook.propolis)),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      label: 'Join session',
      excludeSemantics: true,
      onTap: onTap,
      child: GlowCard(
        backdrop: const Backdrop(degrees: 160, colors: [HiveLook.honeyBright, HiveLook.honey, HiveLook.honeyDeep], stops: [0, 0.55, 1]),
        sparkles: const Sparkles(sheen: Sheen(width: 0.4, color: Color(0x80FFFFFF), period: 3.5, delay: 1)),
        radius: wide ? 12 : 13,
        shadows: wide ? const [BoxShadow(color: Color(0x66F5A524), blurRadius: 14, offset: Offset(0, 4))] : null,
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// A line on the dark card about joining: when it opens, or where the class is meeting.
class _HeroNote extends StatelessWidget {
  const _HeroNote({required this.icon, required this.text, required this.wide});

  final IconData icon;
  final String text;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: wide ? 44 : 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: HiveLook.honeyBright.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(wide ? 12 : 13)),
      child: Row(
        mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: HiveLook.honeyBright),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: HiveLook.honeyBright),
            ),
          ),
        ],
      ),
    );
  }
}

/// Message and Add to calendar on the dark card: outlined in honey.
class _HeroButton extends StatelessWidget {
  const _HeroButton({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: BorderSide(color: HiveLook.honeyBright.withValues(alpha: 0.3)),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: hiveText(13, weight: FontWeight.w500),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: HiveLook.honeyBright),
          const SizedBox(width: 6),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}

/// A small chip with an icon: Next up, Booked, Live now.
class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.color, required this.background, required this.wide});

  final IconData icon;
  final String label;
  final Color color;
  final Color background;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 9, vertical: wide ? 5 : 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(wide ? 9 : 8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: wide ? 15 : 14, color: color),
          SizedBox(width: wide ? 5 : 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: wide ? 12 : 11, fontWeight: FontWeight.w600, color: color, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The other cards

/// A booking on a white card: later sessions (Message, Add to calendar, Cancel) and past ones
/// (rate it, Book again). Phones and narrow windows put the picture on top, wide ones beside.
class _BookingCard extends ConsumerStatefulWidget {
  const _BookingCard({super.key, required this.booking, required this.wide});

  final Booking booking;
  final bool wide;

  @override
  ConsumerState<_BookingCard> createState() => _BookingCardState();
}

class _BookingCardState extends ConsumerState<_BookingCard> with _Cancelling<_BookingCard> {
  bool _hover = false;

  bool get _upcoming => widget.booking.status == 'confirmed' && widget.booking.endsAt.isAfter(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final b = widget.booking;
    final wide = widget.wide;
    final upcoming = _upcoming;
    final status = _StatusTag(booking: b, live: upcoming && b.slot?.live == true);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _spaced(wide ? 10 : 9, [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: _Title(booking: b, wide: true)), const SizedBox(width: 10), status],
          )
        else
          _Title(booking: b, wide: false),
        if (b.tutor != null) _TutorLine(person: b.tutor!, wide: wide, past: !upcoming),
        if (upcoming && b.sessionDescription.isNotEmpty)
          Text(
            b.sessionDescription,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: wide ? 13 : 12, color: look.inkSoft, height: 1.5),
          ),
        _Facts(booking: b, wide: wide, seats: upcoming),
        if (b.status == 'cancelled' || b.status == 'declined') _CancelNote(booking: b, wide: wide),
        if (upcoming) (confirming ? _confirmBox(b, wide) : _actions(b, wide)) else ..._pastEnd(b, wide),
      ]),
    );
    final cover = _Cover(booking: b, status: wide ? null : status);
    final Widget body = wide
        ? Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 250),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 200),
                  child: Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 16), child: details),
                ),
              ),
              Positioned(left: 0, top: 0, bottom: 0, width: 250, child: cover),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: upcoming ? 150 : 140, child: cover),
              Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 14), child: details),
            ],
          );
    final lift = _hover && wide && upcoming && !MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, lift ? -2 : 0, 0),
        decoration: BoxDecoration(
          color: look.card,
          borderRadius: BorderRadius.circular(22),
          border: look.dark ? Border.all(color: look.line) : null,
          boxShadow: look.dark
              ? null
              : [
                  const BoxShadow(color: Color(0x1FE8890C), offset: Offset(0, 1)),
                  BoxShadow(
                    color: const Color(0xFF8A5A10).withValues(alpha: lift ? 0.14 : 0.1),
                    blurRadius: lift ? 34 : 24,
                    offset: Offset(0, lift ? 16 : 10),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: body,
      ),
    );
  }

  Widget _actions(Booking b, bool wide) {
    final look = HiveLook.of(context);
    final message = b.tutor == null
        ? null
        : _QuietButton(
            key: ValueKey('message-${b.id}'),
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Message',
            wide: wide,
            onTap: () => _message(context, ref, b),
          );
    final calendar = _QuietButton(
      key: ValueKey('calendar-${b.id}'),
      icon: Icons.event_rounded,
      label: wide ? 'Add to calendar' : 'Calendar',
      wide: wide,
      onTap: () => _addToCalendar(context, ref, b),
    );
    final cancel = !b.canCancel
        ? null
        : TextButton(
            key: ValueKey('cancel-${b.id}'),
            style: TextButton.styleFrom(
              foregroundColor: look.dark ? const Color(0xFFF2A49A) : HiveLook.bellRed,
              minimumSize: Size(0, wide ? 40 : 44),
              padding: EdgeInsets.symmetric(horizontal: wide ? 8 : 6),
              textStyle: hiveText(13, weight: FontWeight.w500),
            ),
            onPressed: askCancel,
            child: const Text('Cancel'),
          );
    if (wide) {
      return Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 8, runSpacing: 8, children: [?message, calendar]),
            ),
          ),
          ?cancel,
        ],
      );
    }
    return Row(
      children: [
        if (message != null) ...[Expanded(child: message), const SizedBox(width: 6)],
        Expanded(child: calendar),
        if (cancel != null) ...[const SizedBox(width: 6), cancel],
      ],
    );
  }

  Widget _confirmBox(Booking b, bool wide) {
    final look = HiveLook.of(context);
    final text = look.dark ? const Color(0xFFF2A49A) : const Color(0xFF8E1E22);
    final question = Text('Cancel this booking? ${_refundLabel(b)}', style: TextStyle(fontSize: wide ? 13 : 12, color: text, height: 1.4));
    final keep = _ConfirmButton(
      key: ValueKey('cancel-keep-${b.id}'),
      label: 'Keep it',
      background: look.card,
      color: look.ink,
      height: wide ? 36 : 44,
      onTap: cancelling ? null : keepIt,
    );
    final yes = _ConfirmButton(
      key: ValueKey('cancel-yes-${b.id}'),
      label: 'Yes, cancel',
      background: HiveLook.red,
      color: Colors.white,
      strong: true,
      busy: cancelling,
      height: wide ? 36 : 44,
      onTap: cancelling ? null : () => doCancel(b),
    );
    return Entrance(
      pop: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: wide ? 8 : 10),
        decoration: BoxDecoration(
          color: look.dark ? HiveLook.red.withValues(alpha: 0.16) : const Color(0xFFFDECEC),
          borderRadius: BorderRadius.circular(12),
        ),
        child: wide
            ? Row(children: [Expanded(child: question), const SizedBox(width: 8), keep, const SizedBox(width: 8), yes])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  question,
                  const SizedBox(height: 8),
                  Row(children: [Expanded(child: keep), const SizedBox(width: 6), Expanded(child: yes)]),
                ],
              ),
      ),
    );
  }

  /// A past session: the stars (when it's done), then Book again.
  List<Widget> _pastEnd(Booking b, bool wide) {
    final look = HiveLook.of(context);
    final rateable = b.status == 'completed' && (b.canReview || b.reviewRating != null);
    final again = _RebookButton(booking: b, wide: wide);
    if (!rateable) return [if (wide) Align(alignment: Alignment.centerRight, child: again) else again];
    final brown = look.dark ? look.link : const Color(0xFF8A5A10);
    final label = Text(
      b.canReview ? 'Rate this session' : 'You rated it ${b.reviewRating}/5',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brown),
    );
    final box = GlowCard(
      backdrop: Backdrop.nextSlot(look, wide: wide),
      radius: 14,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: wide ? 10 : 10),
      child: wide
          ? Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [label, const SizedBox(height: 3), _RateStars(booking: b, box: 30, star: 24, spread: false)],
                ),
                const Spacer(),
                again,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label, const SizedBox(height: 8), _RateStars(booking: b, box: 44, star: 30, spread: true)],
            ),
    );
    return wide ? [box] : [box, again];
  }
}

/// The session's name: opens the session.
class _Title extends StatelessWidget {
  const _Title({required this.booking, required this.wide});

  final Booking booking;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => context.push('/session/${booking.sessionId}'),
        child: Text(
          booking.sessionTitle,
          style: hiveTitle(wide ? 18 : 17, weight: FontWeight.w600, color: look.ink, height: 1.25),
        ),
      ),
    );
  }
}

/// The tutor in their honey-rimmed hexagon with their rating and course; opens their profile.
class _TutorLine extends StatelessWidget {
  const _TutorLine({required this.person, required this.wide, this.onDark = false, this.past = false});

  final Person person;
  final bool wide;

  /// On the dark card: a bigger face, the name over the rating.
  final bool onDark;

  /// Past sessions show the course without the rating.
  final bool past;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final rating = person.tutor?.ratingAvg;
    final course = person.user.course;
    final face = onDark ? (wide ? 40.0 : 34.0) : (wide ? 32.0 : 28.0);
    final hex = Hex(
      width: face,
      height: face * 1.15,
      gradient: const AngledGradient(160, colors: [HiveLook.honeyBright, HiveLook.honeyDeep]),
      child: HexFace(
        id: person.id,
        initials: person.initials,
        name: person.fullName,
        avatarUrl: person.avatarUrl,
        width: face - 5,
        initialsSize: wide && onDark ? 12 : 11,
      ),
    );
    final muted = onDark ? _onDarkMuted : look.muted;
    final star = Icon(Icons.star_rounded, size: onDark ? (wide ? 14 : 13) : (wide ? 14 : 13), color: onDark ? HiveLook.honeyBright : HiveLook.honey);
    final subSize = onDark ? (wide ? 12.0 : 11.0) : (wide ? 12.0 : 11.0);
    final name = Text(
      person.fullName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: onDark && wide ? 14 : 13, fontWeight: FontWeight.w600, color: onDark ? Colors.white : look.ink),
    );
    final Widget line;
    if (onDark) {
      final sub = [if (rating != null) rating.toStringAsFixed(1), ?course].join(' · ');
      line = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name,
          if (sub.isNotEmpty)
            Row(
              children: [
                if (rating != null) ...[star, const SizedBox(width: 3)],
                Flexible(
                  child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: subSize, color: muted)),
                ),
              ],
            ),
        ],
      );
    } else {
      final sub = past ? course : [if (rating != null) rating.toStringAsFixed(1), if (wide) ?course].join(' · ');
      line = Row(
        children: [
          Flexible(child: name),
          if (sub != null && sub.isNotEmpty) ...[
            SizedBox(width: wide ? 9 : 8),
            if (!past && rating != null) ...[star, const SizedBox(width: 2)],
            Flexible(
              child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: subSize, color: muted)),
            ),
          ],
        ],
      );
    }
    return Semantics(
      button: true,
      label: [person.fullName, if (rating != null) 'rated ${rating.toStringAsFixed(1)}', ?course].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.push('/tutor/${person.id}'),
        child: Row(
          children: [
            hex,
            SizedBox(width: onDark ? (wide ? 10 : 9) : (wide ? 9 : 8)),
            Flexible(child: line),
          ],
        ),
      ),
    );
  }
}

/// The session's picture (or its hive's colours) with the hive at the top left and, on phone
/// cards, Booked or Done at the top right. A tap opens the session.
class _Cover extends StatelessWidget {
  const _Cover({required this.booking, this.status, this.big = false});

  final Booking booking;
  final Widget? status;

  /// The wide dark card's tall picture.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final picture = b.picture;
    final category = b.category;
    final inset = big ? 12.0 : 10.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (picture != null) SessionPictureView(picture) else CategoryCover(category: category, wide: big),
        Positioned.fill(
          child: Semantics(
            button: true,
            label: 'Open ${b.sessionTitle}',
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: () => context.push('/session/${b.sessionId}')),
            ),
          ),
        ),
        if (category != null)
          Positioned(
            left: inset,
            top: inset,
            right: status == null ? inset : inset + 96,
            child: Align(alignment: Alignment.centerLeft, child: IgnorePointer(child: _CategoryTag(category: category, big: big))),
          ),
        if (status != null) Positioned(right: inset, top: inset, child: IgnorePointer(child: status!)),
      ],
    );
  }
}

class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.category, required this.big});

  final CategoryRef category;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final tint = categoryTint(context, category.color);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: big ? 10 : 9, vertical: big ? 6 : 5),
      decoration: BoxDecoration(
        color: tint.bg,
        borderRadius: BorderRadius.circular(big ? 10 : 9),
        boxShadow: const [BoxShadow(color: Color(0x262A1E0E), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(categoryIcon(category.icon), size: big ? 15 : 14, color: tint.icon),
          SizedBox(width: big ? 5 : 4),
          Flexible(
            child: Text(
              category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: big ? 12 : 11, fontWeight: FontWeight.w600, color: tint.fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Booked, Live now, Done, Cancelled or Declined.
class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.booking, required this.live});

  final Booking booking;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final quiet = look.dark ? look.softer : const Color(0xFFF3EEE4);
    final (IconData icon, String label, Color color, Color background) = switch (booking.status) {
      'confirmed' when live => (Icons.sensors_rounded, 'Live now', Colors.white, HiveLook.red),
      'confirmed' when booking.endsAt.isAfter(DateTime.now()) => (Icons.check_circle_rounded, 'Booked', look.green, look.greenSoft),
      'confirmed' || 'completed' => (Icons.task_alt_rounded, 'Done', look.inkSoft, quiet),
      'declined' => (Icons.event_busy_rounded, 'Declined', look.inkSoft, quiet),
      _ => (Icons.event_busy_rounded, 'Cancelled', look.inkSoft, quiet),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color, height: 1.2)),
        ],
      ),
    );
  }
}

/// When, where, (for sessions still to come) the seats, and the price, as small chips.
class _Facts extends StatelessWidget {
  const _Facts({required this.booking, required this.wide, required this.seats});

  final Booking booking;
  final bool wide;
  final bool seats;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final slot = b.slot;
    final online = slot == null || slot.online;
    final cap = slot?.capacity ?? 1;
    final taken = slot == null ? 1 : (cap - slot.seatsLeft).clamp(0, cap);
    return Wrap(
      spacing: wide ? 6 : 5,
      runSpacing: wide ? 6 : 5,
      children: [
        _FactChip(
          icon: Icons.calendar_month_rounded,
          text: '${HiveFormat.calendarDay(HiveFormat.manilaYmd(b.startsAt))} · ${timeRange(b.startsAt, b.endsAt)}',
          wide: wide,
        ),
        _FactChip(
          icon: online ? Icons.videocam_rounded : Icons.location_on_rounded,
          text: online ? 'Online' : (slot.venue ?? 'Face to face'),
          wide: wide,
        ),
        if (seats) _FactChip(icon: Icons.group_rounded, text: cap <= 1 ? 'One-on-one' : '$taken of $cap seats filled', wide: wide),
        _FactChip(text: HiveFormat.honey(b.paidHoney), wide: wide, honey: true),
      ],
    );
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip({this.icon, required this.text, required this.wide, this.honey = false});

  final IconData? icon;
  final String text;
  final bool wide;

  /// The price: a honey coin on a honey tint.
  final bool honey;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 9, vertical: wide ? 6 : 5),
      decoration: BoxDecoration(color: honey ? look.soft : look.softer, borderRadius: BorderRadius.circular(wide ? 10 : 9)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (honey) Hex(width: wide ? 11 : 10, height: wide ? 13 : 12, color: HiveLook.honey) else Icon(icon, size: wide ? 16 : 15, color: look.link),
          SizedBox(width: wide ? 6 : 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: wide ? 12 : 11,
                fontWeight: honey ? FontWeight.w600 : FontWeight.w500,
                color: honey ? look.ink : look.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why a past booking didn't happen.
class _CancelNote extends StatelessWidget {
  const _CancelNote({required this.booking, required this.wide});

  final Booking booking;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final b = booking;
    final who = switch (b.cancelledBy) {
      'learner' => 'You cancelled this booking',
      'tutor' => 'The tutor cancelled this session',
      _ => b.status == 'declined' ? 'The tutor declined this booking' : 'This booking was cancelled',
    };
    final reason = b.cancelReason;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: wide ? 16 : 15, color: look.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            reason == null || reason.isEmpty ? '$who.' : '$who: $reason',
            style: TextStyle(fontSize: wide ? 12 : 11, color: look.muted, height: 1.4),
          ),
        ),
      ],
    );
  }
}

/// Message and Add to calendar on a white card.
class _QuietButton extends StatelessWidget {
  const _QuietButton({super.key, required this.icon, required this.label, required this.wide, required this.onTap});

  final IconData icon;
  final String label;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return TextButton(
      style: TextButton.styleFrom(
        backgroundColor: look.quiet,
        foregroundColor: look.ink,
        minimumSize: Size(0, wide ? 40 : 44),
        padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        textStyle: hiveText(13, weight: FontWeight.w500),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: wide ? 18 : 17, color: look.link),
          SizedBox(width: wide ? 6 : 5),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}

/// Keep it and Yes, cancel.
class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({
    super.key,
    required this.label,
    required this.background,
    required this.color,
    required this.height,
    required this.onTap,
    this.strong = false,
    this.busy = false,
  });

  final String label;
  final Color background;
  final Color color;
  final double height;
  final VoidCallback? onTap;
  final bool strong;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        backgroundColor: background,
        foregroundColor: color,
        disabledBackgroundColor: background,
        disabledForegroundColor: color.withValues(alpha: 0.7),
        minimumSize: Size(0, height),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: hiveText(13, weight: strong ? FontWeight.w600 : FontWeight.w500),
      ),
      onPressed: onTap,
      child: busy ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: color)) : Text(label, maxLines: 1),
    );
  }
}

/// Book again: opens the session to pick a new time.
class _RebookButton extends StatelessWidget {
  const _RebookButton({required this.booking, required this.wide});

  final Booking booking;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return TextButton.icon(
      key: ValueKey('rebook-${booking.id}'),
      style: TextButton.styleFrom(
        backgroundColor: look.selectedFill,
        foregroundColor: look.selectedText,
        minimumSize: Size(0, wide ? 40 : 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(wide ? 11 : 12)),
        textStyle: hiveText(13, weight: FontWeight.w500),
      ),
      onPressed: () => context.push('/session/${booking.sessionId}'),
      icon: const Icon(Icons.replay_rounded, size: 18),
      label: const Text('Book again'),
    );
  }
}

/// Five stars: the ones you gave, or (until you've rated it) buttons that light up under the
/// pointer and open the review with that many.
class _RateStars extends ConsumerStatefulWidget {
  const _RateStars({required this.booking, required this.box, required this.star, required this.spread});

  final Booking booking;
  final double box;
  final double star;

  /// Spread across the width (phones).
  final bool spread;

  @override
  ConsumerState<_RateStars> createState() => _RateStarsState();
}

class _RateStarsState extends ConsumerState<_RateStars> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final b = widget.booking;
    final rateable = b.canReview;
    final lit = _hover ?? b.reviewRating ?? 0;
    final off = look.dark ? look.softBorder : const Color(0xFFE0C690);
    Widget star(int n) {
      final icon = Icon(
        n <= lit ? Icons.star_rounded : Icons.star_outline_rounded,
        size: widget.star,
        color: n <= lit ? HiveLook.honey : off,
      );
      final box = SizedBox.square(dimension: widget.box, child: Center(child: icon));
      if (!rateable) return box;
      return Semantics(
        button: true,
        label: '$n star${n == 1 ? '' : 's'}',
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('rate-${b.id}-$n'),
          radius: widget.box / 2,
          onTap: () => _rate(context, ref, b, n),
          onHover: (inside) => setState(() => _hover = inside ? n : (_hover == n ? null : _hover)),
          child: box,
        ),
      );
    }

    final row = Row(
      mainAxisAlignment: widget.spread ? MainAxisAlignment.spaceBetween : MainAxisAlignment.start,
      mainAxisSize: widget.spread ? MainAxisSize.max : MainAxisSize.min,
      children: [for (var n = 1; n <= 5; n++) star(n)],
    );
    return rateable ? row : Semantics(label: 'You gave it ${b.reviewRating} of 5 stars', excludeSemantics: true, child: row);
  }
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.title, this.initial = 0});

  final String title;
  final int initial;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late int _rating = widget.initial;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Rate “${widget.title}”'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  onPressed: () => setState(() => _rating = i),
                  icon: Icon(i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded, color: HiveColors.honey, size: 36),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(controller: _comment, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'What was it like? (optional)')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
        FilledButton(
          key: const ValueKey('review-send'),
          onPressed: _rating == 0 ? null : () => Navigator.pop(context, (_rating, _comment.text.trim())),
          child: const Text('Send'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Nothing yet

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.upcoming, required this.wide});

  final bool upcoming;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final radius = wide ? 24.0 : 22.0;
    return CustomPaint(
      foregroundPainter: DashedOutlinePainter(color: look.dark ? look.softBorder : const Color(0xFFEADBBE), radius: radius),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 16, vertical: wide ? 60 : 44),
        decoration: BoxDecoration(color: look.card, borderRadius: BorderRadius.circular(radius)),
        child: Column(
          children: [
            Bobbing(
              child: Icon(upcoming ? Icons.emoji_nature_rounded : Icons.history_rounded, size: wide ? 40 : 36, color: HiveLook.honeyDeep),
            ),
            SizedBox(height: wide ? 10 : 8),
            Text(
              upcoming ? 'No upcoming sessions' : 'No past sessions yet',
              textAlign: TextAlign.center,
              style: hiveTitle(wide ? 17 : 16, weight: FontWeight.w600, color: look.ink),
            ),
            const SizedBox(height: 4),
            Text(
              upcoming ? 'Find something to learn and book a spot.' : 'Sessions you’ve been to show up here, ready to rate.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: wide ? 13 : 12, color: look.muted),
            ),
            if (upcoming) ...[
              SizedBox(height: wide ? 14 : 12),
              FilledButton(
                key: const ValueKey('bookings-browse'),
                style: FilledButton.styleFrom(
                  backgroundColor: HiveLook.honey,
                  foregroundColor: HiveLook.propolis,
                  minimumSize: Size(0, wide ? 42 : 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: hiveText(13, weight: FontWeight.w600),
                ),
                onPressed: () => context.go('/home'),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Text('Browse sessions'), SizedBox(width: 6), Icon(Icons.arrow_forward_rounded, size: 18)],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Beside the list (wide windows)

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// The month on hexagons: days with a session to come in honey, today in propolis, and a dot
/// under the days you attended one. The arrows go to the months before and after.
class _MonthCard extends StatefulWidget {
  const _MonthCard({required this.upcoming, required this.past});

  final List<Booking> upcoming;
  final List<Booking> past;

  @override
  State<_MonthCard> createState() => _MonthCardState();
}

class _MonthCardState extends State<_MonthCard> {
  int _shift = 0;

  static String _key(int y, int m, int d) => '$y-$m-$d';

  static String _dayOf(DateTime at) {
    final m = HiveFormat.manila(at);
    return _key(m.year, m.month, m.day);
  }

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final now = HiveFormat.manila(DateTime.now());
    final month = DateTime.utc(now.year, now.month + _shift);
    final y = month.year;
    final mo = month.month;
    final days = DateUtils.getDaysInMonth(y, mo);
    final lead = DateTime.utc(y, mo).weekday % 7; // Sunday first
    final booked = {for (final b in widget.upcoming) _dayOf(b.startsAt)};
    final attended = {for (final b in widget.past.where((b) => b.status == 'completed')) _dayOf(b.startsAt)};
    final today = _key(now.year, now.month, now.day);
    final todayFill = look.dark ? look.tile : HiveLook.propolis;

    Widget cell(int? d) {
      if (d == null) return const SizedBox(height: 40);
      final k = _key(y, mo, d);
      final up = booked.contains(k);
      final isToday = k == today;
      final went = attended.contains(k);
      final fill = up ? HiveLook.honey : (isToday ? todayFill : Colors.transparent);
      final color = up ? HiveLook.propolis : (isToday ? HiveLook.honeyBright : look.ink);
      // A node of its own, or the days would be read out as one long line.
      return Semantics(
        container: true,
        label: [
          '${_months[mo - 1]} $d',
          if (isToday) 'today',
          if (up) 'session booked',
          if (went) 'attended',
        ].join(', '),
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Hex(
              width: 30,
              height: 34,
              color: fill,
              child: Text('$d', style: TextStyle(fontSize: 12, fontWeight: up || isToday ? FontWeight.w700 : FontWeight.w400, color: color)),
            ),
            const SizedBox(height: 2),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(color: went ? look.muted : Colors.transparent, shape: BoxShape.circle),
            ),
          ],
        ),
      );
    }

    final cells = <int?>[for (var i = 0; i < lead; i++) null, for (var d = 1; d <= days; d++) d];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    Widget arrow(IconData icon, String tooltip, int step) => IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      color: look.inkSoft,
      onPressed: () => setState(() => _shift += step),
      icon: Icon(icon),
    );
    Widget legendHex(Color color) => Hex(width: 10, height: 12, color: color);
    final legend = TextStyle(fontSize: 11, color: look.muted);

    return Container(
      key: const ValueKey('bookings-month'),
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 16),
      decoration: _whiteCard(look),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_rounded, size: 20, color: HiveLook.honeyDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  container: true,
                  header: true,
                  child: Text('${_months[mo - 1]} $y', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: look.ink)),
                ),
              ),
              arrow(Icons.chevron_left_rounded, 'Previous month', -1),
              arrow(Icons.chevron_right_rounded, 'Next month', 1),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(
              children: [
                ExcludeSemantics(
                  child: Row(
                    children: [
                      for (final d in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                        Expanded(
                          child: Text(d, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: look.muted)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                for (var r = 0; r < cells.length; r += 7)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(children: [for (var c = r; c < r + 7; c++) Expanded(child: Center(child: cell(cells[c])))]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.only(top: 8),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: look.lineSoft))),
            child: Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [legendHex(HiveLook.honey), const SizedBox(width: 5), Text('Upcoming', style: legend)]),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 5, height: 5, decoration: BoxDecoration(color: look.muted, shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text('Attended', style: legend),
                  ],
                ),
                Row(mainAxisSize: MainAxisSize.min, children: [legendHex(todayFill), const SizedBox(width: 5), Text('Today', style: legend)]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// When the reminder comes: the server sends one 15 minutes before each session.
class _ReminderCard extends StatelessWidget {
  const _ReminderCard();

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final strong = TextStyle(fontWeight: FontWeight.w700, color: look.ink);
    return GlowCard(
      backdrop: Backdrop.streak(look),
      border: look.dark ? null : const Color(0x2EE8890C),
      radius: 22,
      padding: const EdgeInsets.all(16),
      sparkles: const Sparkles(
        hexes: [FloatingHex(x: 1, dx: -42, dy: -14, width: 54, height: 62, color: Color(0x2EF5A524), period: 9)],
      ),
      child: Row(
        children: [
          Hex(
            width: 38,
            height: 44,
            color: HiveLook.propolis,
            child: const Bobbing(child: Icon(Icons.notifications_active_rounded, size: 20, color: HiveLook.honeyBright)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'We’ll remind you '),
                  TextSpan(text: '15 minutes', style: strong),
                  const TextSpan(text: ' before each session.'),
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

BoxDecoration _whiteCard(HiveLook look) => BoxDecoration(
  color: look.card,
  borderRadius: BorderRadius.circular(22),
  border: look.dark ? Border.all(color: look.line) : null,
  boxShadow: look.dark
      ? null
      : const [
          BoxShadow(color: Color(0x1FE8890C), offset: Offset(0, 1)),
          BoxShadow(color: Color(0x178A5A10), blurRadius: 26, offset: Offset(0, 10)),
        ],
);

/// [items] with [gap] between them.
List<Widget> _spaced(double gap, List<Widget> items) => [
  for (var i = 0; i < items.length; i++) ...[if (i > 0) SizedBox(height: gap), items[i]],
];
