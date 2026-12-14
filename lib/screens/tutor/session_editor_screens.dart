import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../data/feed.dart';
import '../../data/pictures.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/pictures.dart';
import '../auth/auth_screens.dart';
import 'live_actions.dart';

/// Skills as chips: type one and press Enter (or the + button).
class SkillsField extends StatefulWidget {
  const SkillsField({super.key, required this.skills, required this.onChanged});

  final List<String> skills;
  final ValueChanged<List<String>> onChanged;

  @override
  State<SkillsField> createState() => _SkillsFieldState();
}

class _SkillsFieldState extends State<SkillsField> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    final skill = _input.text.trim();
    if (skill.length < 2 || widget.skills.length >= 10 || widget.skills.any((s) => s.toLowerCase() == skill.toLowerCase())) return;
    widget.onChanged([...widget.skills, skill]);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _input,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            labelText: 'Skills',
            helperText: 'Up to 10, e.g. Python, Loops',
            suffixIcon: IconButton(tooltip: 'Add skill', onPressed: _add, icon: const Icon(Icons.add_rounded)),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in widget.skills) InputChip(label: Text(s), onDeleted: () => widget.onChanged([...widget.skills]..remove(s))),
          ],
        ),
      ],
    );
  }
}

/// Create a session (details), then open its times.
class NewSessionScreen extends ConsumerStatefulWidget {
  const NewSessionScreen({super.key});

  @override
  ConsumerState<NewSessionScreen> createState() => _NewSessionScreenState();
}

class _NewSessionScreenState extends ConsumerState<NewSessionScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  late final _pictures = PictureDrafts(api: ref.read(apiProvider), shrinker: ref.read(pictureShrinkerProvider));
  String? _categoryId;
  List<String> _skills = [];
  String? _error;

  /// Set once the session is created; the pictures upload after that.
  String? _createdId;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _pictures.dispose();
    super.dispose();
  }

  void _openTimes(String id) => context.pushReplacement('/hive/session/$id/slots');

  Future<void> _save() async {
    // Created already, with a picture that failed: go on; it can be added later.
    final created = _createdId;
    if (created != null) {
      if (_pictures.anyFailed) await _pictures.uploadAll();
      if (mounted) _openTimes(created);
      return;
    }
    if (_categoryId == null) {
      setState(() => _error = 'Pick a category.');
      return;
    }
    if (_skills.isEmpty) {
      setState(() => _error = 'Add at least one skill.');
      return;
    }
    setState(() => _error = null);
    try {
      final res = await ref.read(apiProvider).post(
        '/tutor/sessions',
        body: {
          'categoryId': _categoryId,
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          'skills': _skills,
        },
      );
      ref.invalidate(ownSessionsProvider);
      final id = res.obj('session').str('id');
      setState(() => _createdId = id);
      // The pictures go up now, one at a time, before the session is posted (its first time).
      _pictures.sessionId = id;
      await _pictures.uploadAll();
      if (!mounted) return;
      if (_pictures.anyFailed) {
        setState(() => _error = 'Some pictures didn’t upload. Tap Retry on them, or go on and add them later from Your hive.');
        return;
      }
      _openTimes(id);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('New session')),
      body: PageBody(
        maxWidth: 620,
        children: [
          Text('Step 1 of 2 · Details', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 12),
          if (_error != null) FormNotice(_error!),
          AsyncView(
            value: categories,
            onRetry: () => ref.invalidate(categoriesProvider),
            builder: (list) => DropdownButtonFormField<String>(
              key: const ValueKey('session-category'),
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [for (final c in list) DropdownMenuItem(value: c.id, child: Text(c.name))],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('session-title'),
            controller: _title,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Python basics for first years'),
          ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('session-description'),
            controller: _description,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(labelText: 'What learners will get', alignLabelWithHint: true),
          ),
          const SizedBox(height: 4),
          SkillsField(skills: _skills, onChanged: (s) => setState(() => _skills = s)),
          const SizedBox(height: 12),
          const InfoStrip(
            icon: Icons.sell_outlined,
            text: 'Next you open the topics: each with its own time, seats and price, since some topics cost more than others.',
          ),
          const SizedBox(height: 20),
          PicturePicker(drafts: _pictures, onAdd: () => addSessionPictures(context, ref, _pictures)),
          const SizedBox(height: 20),
          ListenableBuilder(
            listenable: _pictures,
            builder: (context, _) => SizedBox(
              height: 52,
              child: BusyButton(
                key: const ValueKey('session-save'),
                label: _createdId != null && _pictures.anyFailed ? 'Go on to topics' : 'Next: topics',
                // Pictures still being prepared would miss the upload.
                onPressed: _pictures.busy && _createdId == null ? null : _save,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Add: the gallery or the camera on a phone, a file dialog on Windows. What's chosen is shrunk
/// and added (as many as fit).
Future<void> addSessionPictures(BuildContext context, WidgetRef ref, PictureDrafts drafts) async {
  final picker = ref.read(imagesProvider);
  var camera = false;
  if (picker.hasCamera) {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(sheet, false)),
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(sheet, true)),
          ],
        ),
      ),
    );
    if (choice == null) return;
    camera = choice;
  }
  try {
    final picked = camera ? [?await picker.pick(camera: true)] : await picker.pickMany(limit: drafts.room);
    if (picked.isEmpty) return;
    final left = await drafts.add([for (final p in picked) Uint8List.fromList(p.bytes)]);
    if (left > 0 && context.mounted) {
      showMessage(context, 'A session can have $maxSessionPictures pictures, so $left ${left == 1 ? 'wasn’t' : 'weren’t'} added.');
    }
  } on PictureProblem catch (e) {
    if (context.mounted) showMessage(context, e.message);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// An existing session's pictures: add, remove and reorder, each saved at once. Changing
/// pictures doesn't move the post up or tell anyone (F8).
class SessionPicturesScreen extends ConsumerWidget {
  const SessionPicturesScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(ownSessionsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Pictures')),
      body: AsyncView(
        value: sessions,
        onRetry: () => ref.invalidate(ownSessionsProvider),
        builder: (list) {
          final session = list.where((s) => s.id == sessionId).firstOrNull;
          if (session == null) return const EmptyView(icon: Icons.hive_outlined, title: 'Session not found');
          return _SessionPictures(key: ValueKey(sessionId), session: session);
        },
      ),
    );
  }
}

class _SessionPictures extends ConsumerStatefulWidget {
  const _SessionPictures({super.key, required this.session});

  final OwnSession session;

  @override
  ConsumerState<_SessionPictures> createState() => _SessionPicturesState();
}

class _SessionPicturesState extends ConsumerState<_SessionPictures> {
  late final _drafts = PictureDrafts(
    api: ref.read(apiProvider),
    shrinker: ref.read(pictureShrinkerProvider),
    sessionId: widget.session.id,
    existing: widget.session.images,
  );
  /// Kept for dispose, where ref can't be used.
  late final SocialActions _social;

  @override
  void initState() {
    super.initState();
    _social = ref.read(socialActionsProvider);
  }

  @override
  void dispose() {
    _drafts.dispose();
    // Lists, the session page and the feed show the new pictures next time they load.
    _social.sessionChanged(widget.session.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PageBody(
      maxWidth: 620,
      children: [
        Text(widget.session.title, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text('Changes are saved as you make them.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        PicturePicker(drafts: _drafts, onAdd: () => addSessionPictures(context, ref, _drafts)),
      ],
    );
  }
}

class _SlotDraft {
  _SlotDraft({required this.date, required this.start});
  DateTime date; // a Manila calendar date (fields read as Manila)
  TimeOfDay start;
  int minutes = 60;
  String mode = 'online';
  int capacity = 1;
  final venue = TextEditingController();
  final topic = TextEditingController();
  final description = TextEditingController();

  /// Honey per seat, for this topic only.
  final price = TextEditingController();

  /// The start as a UTC instant: the Manila wall-clock time minus 8 hours.
  DateTime get startsAt => DateTime.utc(date.year, date.month, date.day, start.hour, start.minute).subtract(HiveFormat.manilaOffset);

  void dispose() {
    venue.dispose();
    topic.dispose();
    description.dispose();
    price.dispose();
  }
}

/// A session's topics (each an open time, a slot): its title, what it covers and its own price,
/// then the date, start, length, online or face to face, and seats.
class AddSlotsScreen extends ConsumerStatefulWidget {
  const AddSlotsScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<AddSlotsScreen> createState() => _AddSlotsScreenState();
}

class _AddSlotsScreenState extends ConsumerState<AddSlotsScreen> {
  /// The server's ceiling on a topic's price.
  static const _maxPrice = 10000;

  final _drafts = <_SlotDraft>[];
  String? _error;

  DateTime get _manilaToday {
    final m = HiveFormat.manila(DateTime.now());
    return DateTime(m.year, m.month, m.day);
  }

  @override
  void initState() {
    super.initState();
    _addDraft();
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  void _addDraft() {
    final last = _drafts.isEmpty ? null : _drafts.last;
    final draft = _SlotDraft(
      date: last == null ? _manilaToday.add(const Duration(days: 1)) : last.date.add(const Duration(days: 7)),
      start: last?.start ?? const TimeOfDay(hour: 14, minute: 0),
    );
    if (last != null) {
      draft
        ..minutes = last.minutes
        ..mode = last.mode
        ..capacity = last.capacity
        ..venue.text = last.venue.text
        ..price.text = last.price.text;
    }
    setState(() => _drafts.add(draft));
  }

  /// What's missing from a topic before it can open, or null.
  String? _problem(_SlotDraft d) {
    if (d.topic.text.trim().isEmpty) return 'Give this topic a title.';
    final price = int.tryParse(d.price.text);
    if (price == null || price < 1) return 'Set a price for this topic.';
    if (price > _maxPrice) return 'A topic can cost at most ${HiveFormat.honey(_maxPrice)}.';
    return null;
  }

  Future<void> _save(TutorLimits limits) async {
    for (var i = 0; i < _drafts.length; i++) {
      final problem = _problem(_drafts[i]);
      if (problem != null) {
        setState(() => _error = 'Topic ${i + 1}: $problem');
        return;
      }
    }
    setState(() => _error = null);
    try {
      final slots = [
        for (final d in _drafts)
          {
            'startsAt': d.startsAt.toIso8601String(),
            'endsAt': d.startsAt.add(Duration(minutes: d.minutes)).toIso8601String(),
            'mode': d.mode,
            'capacity': d.capacity,
            if (d.mode == 'face_to_face') 'venue': d.venue.text.trim(),
            'topic': d.topic.text.trim(),
            if (d.description.text.trim().isNotEmpty) 'description': d.description.text.trim(),
            'priceHoney': int.parse(d.price.text),
          },
      ];
      final res = await ref.read(apiProvider).post('/tutor/sessions/${widget.sessionId}/slots', body: {'slots': slots});
      ref.invalidate(ownSlotsProvider);
      ref.invalidate(ownSessionsProvider);
      ref.invalidate(tutorSummaryProvider);
      // Posted (or moved back to the top): the feed shows it next.
      ref.read(socialActionsProvider).sessionChanged(widget.sessionId);
      if (!mounted) return;
      final count = res.objs('slots').length;
      showMessage(context, 'Opened $count ${count == 1 ? 'topic' : 'topics'}. Learners can book now.');
      context.go('/hive');
    } on ApiException catch (e) {
      final index = e.details is Map ? (e.details as Map)['index'] : null;
      if (mounted) setState(() => _error = index is int ? 'Topic ${index + 1}: ${e.displayMessage}' : e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final limits = ref.watch(tutorLimitsProvider);
    final followers = ref.watch(tutorSummaryProvider).value?.followerCount ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Topics')),
      body: AsyncView(
        value: limits,
        onRetry: () => ref.invalidate(tutorLimitsProvider),
        builder: (l) {
          final lengths = [for (final m in const [15, 30, 45, 60, 90, 120, 150, 180, 240]) if (m >= l.minMinutes && m <= l.maxMinutes) m];
          return PageBody(
            maxWidth: 620,
            children: [
              Text('Step 2 of 2 · Topics (Manila time)', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                'Each topic has its own time, seats and price. Learners pick the topic they want.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (_error != null) FormNotice(_error!),
              for (var i = 0; i < _drafts.length; i++) _draftCard(context, i, _drafts[i], l, lengths),
              if (_drafts.length < l.maxPerRequest)
                OutlinedButton.icon(
                  key: const ValueKey('slots-add'),
                  onPressed: _addDraft,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add another topic'),
                ),
              const SizedBox(height: 16),
              if (followers > 0)
                InfoStrip(
                  key: const ValueKey('slots-followers'),
                  icon: Icons.campaign_outlined,
                  text: 'Your session moves to the top of the feed, and your ${HiveFormat.count(followers)} '
                      '${followers == 1 ? 'follower' : 'followers'} will be told.',
                )
              else
                const InfoStrip(icon: Icons.campaign_outlined, text: 'Your session moves to the top of the feed on Home.'),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: BusyButton(
                  key: const ValueKey('slots-save'),
                  label: 'Open ${_drafts.length} ${_drafts.length == 1 ? 'topic' : 'topics'}',
                  onPressed: _drafts.isEmpty ? null : () => _save(l),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _draftCard(BuildContext context, int i, _SlotDraft d, TutorLimits l, List<int> lengths) {
    final tier = d.mode == 'online' ? l.online : l.faceToFace;
    if (d.capacity > tier.maxSeats) d.capacity = tier.maxSeats;
    if (!lengths.contains(d.minutes) && lengths.isNotEmpty) d.minutes = lengths.contains(60) ? 60 : lengths.first;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Topic ${i + 1}', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                if (_drafts.length > 1)
                  IconButton(
                    tooltip: 'Remove',
                    onPressed: () => setState(() => _drafts.removeAt(i).dispose()),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
            TextField(
              key: ValueKey('topic-title-$i'),
              controller: d.topic,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Topic', hintText: 'e.g. Lists and for loops'),
            ),
            const SizedBox(height: 4),
            TextField(
              key: ValueKey('topic-description-$i'),
              controller: d.description,
              maxLines: 3,
              minLines: 1,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What it covers (optional)', alignLabelWithHint: true),
            ),
            const SizedBox(height: 4),
            TextField(
              key: ValueKey('topic-price-$i'),
              controller: d.price,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
              decoration: const InputDecoration(labelText: 'Price per seat', hintText: 'e.g. 50', suffixText: 'Honey'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_rounded),
                  label: Text(HiveFormat.calendarDay('${d.date.year}-${d.date.month.toString().padLeft(2, '0')}-${d.date.day.toString().padLeft(2, '0')}')),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: d.date,
                      firstDate: _manilaToday,
                      lastDate: _manilaToday.add(Duration(days: l.maxDaysAhead)),
                    );
                    if (picked != null) setState(() => d.date = picked);
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(d.start.format(context)),
                  onPressed: () async {
                    final picked = await showTimePicker(context: context, initialTime: d.start);
                    if (picked != null) setState(() => d.start = picked);
                  },
                ),
                DropdownButton<int>(
                  value: d.minutes,
                  items: [for (final m in lengths) DropdownMenuItem(value: m, child: Text(m < 60 ? '$m min' : '${m / 60 == m ~/ 60 ? m ~/ 60 : (m / 60).toStringAsFixed(1)} h'))],
                  onChanged: (v) => setState(() => d.minutes = v ?? d.minutes),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'online', label: Text('Online'), icon: Icon(Icons.videocam_outlined)),
                ButtonSegment(value: 'face_to_face', label: Text('Face to face'), icon: Icon(Icons.place_outlined)),
              ],
              selected: {d.mode},
              onSelectionChanged: (s) => setState(() => d.mode = s.first),
            ),
            if (d.mode == 'face_to_face') ...[
              const SizedBox(height: 12),
              TextField(controller: d.venue, decoration: const InputDecoration(labelText: 'Where', hintText: 'e.g. Room 301, CCS Building')),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('Seats'),
                Expanded(
                  child: Slider(
                    value: d.capacity.toDouble(),
                    min: 1,
                    max: tier.maxSeats.toDouble().clamp(1, 1000),
                    divisions: tier.maxSeats > 1 ? tier.maxSeats - 1 : null,
                    label: '${d.capacity}',
                    onChanged: tier.maxSeats > 1 ? (v) => setState(() => d.capacity = v.round()) : null,
                  ),
                ),
                Text('${d.capacity} of ${tier.maxSeats}'),
              ],
            ),
            if (tier.hint != null) Text(tier.hint!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// One slot's bookings: who's coming, decline a booking, cancel the slot, go live or end.
class SlotBookingsScreen extends ConsumerWidget {
  const SlotBookingsScreen({super.key, required this.slotId});

  final String slotId;

  Future<String?> _askReason(BuildContext context, {required String title, required String label, required bool required}) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, maxLines: 3, maxLength: 300, decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Back')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: HiveColors.ember, foregroundColor: HiveColors.white),
            onPressed: () {
              if (required && controller.text.trim().length < 3) return;
              Navigator.pop(dialog, controller.text.trim());
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  Future<void> _decline(BuildContext context, WidgetRef ref, SlotBooking b) async {
    final reason = await _askReason(context, title: 'Decline ${b.learner?.fullName ?? 'this booking'}?', label: 'Tell them why (they get a full refund)', required: true);
    if (reason == null) return;
    try {
      await ref.read(apiProvider).post('/tutor/bookings/${b.id}/decline', body: {'reason': reason});
      ref.invalidate(slotBookingsProvider(slotId));
      ref.invalidate(tutorSummaryProvider);
      if (context.mounted) showMessage(context, 'Declined. They were refunded.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _cancelSlot(BuildContext context, WidgetRef ref) async {
    final reason = await _askReason(context, title: 'Cancel this time?', label: 'Reason for your learners (optional)', required: false);
    if (reason == null) return;
    try {
      await ref.read(apiProvider).post('/tutor/slots/$slotId/cancel', body: {if (reason.isNotEmpty) 'reason': reason});
      ref.invalidate(slotBookingsProvider(slotId));
      ref.invalidate(ownSlotsProvider);
      ref.invalidate(tutorSummaryProvider);
      if (context.mounted) {
        showMessage(context, 'Cancelled. Everyone booked was refunded.');
        context.pop();
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(slotBookingsProvider(slotId));
    return Scaffold(
      appBar: AppBar(title: const Text('Slot bookings')),
      body: AsyncView(
        value: data,
        onRetry: () => ref.invalidate(slotBookingsProvider(slotId)),
        builder: (d) {
          final s = d.slot;
          final active = d.bookings.where((b) => b.status == 'confirmed' || b.status == 'completed').length;
          return PageBody(
            onRefresh: () async => ref.invalidate(slotBookingsProvider(slotId)),
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (s.live) ...[const LiveBadge(), const SizedBox(width: 8)],
                          Expanded(child: Text(s.when, style: Theme.of(context).textTheme.titleMedium)),
                          StatusChip('$active/${s.capacity} booked', color: HiveColors.leaf),
                        ],
                      ),
                      Text(s.where),
                      if (s.topic != null) Text(s.topic!, style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (s.status == 'scheduled')
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: HiveColors.leaf, foregroundColor: HiveColors.white),
                              onPressed: () => goLive(context, ref, s),
                              icon: const Icon(Icons.sensors_rounded),
                              label: const Text('Go live'),
                            ),
                          if (s.live && s.online)
                            FilledButton.icon(onPressed: () => context.push('/call/${s.id}'), icon: const Icon(Icons.videocam_rounded), label: const Text('Back to the call')),
                          if (s.live)
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(foregroundColor: HiveColors.ember),
                              onPressed: () => endLive(context, ref, s.id),
                              child: const Text('End'),
                            ),
                          if (s.status == 'scheduled')
                            TextButton(style: TextButton.styleFrom(foregroundColor: HiveColors.ember), onPressed: () => _cancelSlot(context, ref), child: const Text('Cancel this time')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SectionTitle('Learners'),
              if (d.bookings.isEmpty)
                const EmptyView(icon: Icons.people_outline_rounded, title: 'No bookings yet')
              else
                for (final b in d.bookings)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: b.learner == null ? const CircleAvatar(child: Icon(Icons.person_rounded)) : PersonAvatar.of(b.learner!),
                      title: Text(b.learner?.fullName ?? 'Learner'),
                      subtitle: Text('${HiveFormat.honey(b.priceHoney)} · booked ${HiveFormat.ago(b.createdAt)}'),
                      trailing: b.status == 'confirmed' && s.status == 'scheduled'
                          ? TextButton(onPressed: () => _decline(context, ref, b), child: const Text('Decline'))
                          : StatusChip(b.status, color: b.status == 'confirmed' || b.status == 'completed' ? HiveColors.leaf : HiveColors.muted),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}
