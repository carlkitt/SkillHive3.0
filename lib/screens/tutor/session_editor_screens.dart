import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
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
  final _price = TextEditingController(text: '50');
  String? _categoryId;
  List<String> _skills = [];
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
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
          'priceHoney': int.tryParse(_price.text) ?? 0,
        },
      );
      ref.invalidate(ownSessionsProvider);
      if (mounted) context.pushReplacement('/hive/session/${res.obj('session').str('id')}/slots');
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
          TextField(
            key: const ValueKey('session-price'),
            controller: _price,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Price per seat', suffixText: 'Honey'),
          ),
          const SizedBox(height: 20),
          SizedBox(height: 52, child: BusyButton(key: const ValueKey('session-save'), label: 'Next: open times', onPressed: _save)),
        ],
      ),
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

  /// The start as a UTC instant: the Manila wall-clock time minus 8 hours.
  DateTime get startsAt => DateTime.utc(date.year, date.month, date.day, start.hour, start.minute).subtract(HiveFormat.manilaOffset);

  void dispose() {
    venue.dispose();
    topic.dispose();
  }
}

/// Open times (slots) for a session: date, start, length, online or face to face, seats.
class AddSlotsScreen extends ConsumerStatefulWidget {
  const AddSlotsScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<AddSlotsScreen> createState() => _AddSlotsScreenState();
}

class _AddSlotsScreenState extends ConsumerState<AddSlotsScreen> {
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
        ..venue.text = last.venue.text;
    }
    setState(() => _drafts.add(draft));
  }

  Future<void> _save(TutorLimits limits) async {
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
            if (d.topic.text.trim().isNotEmpty) 'topic': d.topic.text.trim(),
          },
      ];
      final res = await ref.read(apiProvider).post('/tutor/sessions/${widget.sessionId}/slots', body: {'slots': slots});
      ref.invalidate(ownSlotsProvider);
      ref.invalidate(ownSessionsProvider);
      ref.invalidate(tutorSummaryProvider);
      if (!mounted) return;
      final count = res.objs('slots').length;
      showMessage(context, 'Opened $count time${count == 1 ? '' : 's'}. Learners can book now.');
      context.go('/hive');
    } on ApiException catch (e) {
      final index = e.details is Map ? (e.details as Map)['index'] : null;
      if (mounted) setState(() => _error = index is int ? 'Time ${index + 1}: ${e.displayMessage}' : e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final limits = ref.watch(tutorLimitsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Open times')),
      body: AsyncView(
        value: limits,
        onRetry: () => ref.invalidate(tutorLimitsProvider),
        builder: (l) {
          final lengths = [for (final m in const [15, 30, 45, 60, 90, 120, 150, 180, 240]) if (m >= l.minMinutes && m <= l.maxMinutes) m];
          return PageBody(
            maxWidth: 620,
            children: [
              Text('Step 2 of 2 · Times (Manila time)', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 12),
              if (_error != null) FormNotice(_error!),
              for (var i = 0; i < _drafts.length; i++) _draftCard(context, i, _drafts[i], l, lengths),
              if (_drafts.length < l.maxPerRequest)
                OutlinedButton.icon(onPressed: _addDraft, icon: const Icon(Icons.add_rounded), label: const Text('Add another time')),
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: BusyButton(
                  key: const ValueKey('slots-save'),
                  label: 'Open ${_drafts.length} time${_drafts.length == 1 ? '' : 's'}',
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
                Text('Time ${i + 1}', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                if (_drafts.length > 1)
                  IconButton(
                    tooltip: 'Remove',
                    onPressed: () => setState(() => _drafts.removeAt(i).dispose()),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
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
            const SizedBox(height: 8),
            TextField(controller: d.topic, decoration: const InputDecoration(labelText: 'Topic for this time (optional)')),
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
