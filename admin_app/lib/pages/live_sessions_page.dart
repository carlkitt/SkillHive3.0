import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

/// Classes in progress now; an admin can end one that was left running.
class LiveSessionsPage extends ConsumerStatefulWidget {
  const LiveSessionsPage({super.key});

  @override
  ConsumerState<LiveSessionsPage> createState() => _LiveSessionsPageState();
}

class _LiveSessionsPageState extends ConsumerState<LiveSessionsPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Who is in each room changes without an event; look again every 30 seconds.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => ref.invalidate(liveRoomsProvider));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _end(LiveRoom room) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'End "${room.sessionTitle}"?',
      intro: 'Everyone in the room is disconnected.',
      fields: const [
        ChoiceSpec<String>(
          'outcome',
          'What happens to the Honey',
          options: [('complete', 'The class happened: pay the tutor'), ('refund', 'The class didn\'t happen: refund every learner')],
          initial: 'complete',
        ),
        TextSpec('reason', 'Reason', required: true, lines: 2, maxLength: 300, hint: 'e.g. The tutor forgot to end the class.'),
      ],
      submit: 'End class',
      danger: true,
      onSubmit: (v) => api.post('/admin/sessions/live/${room.slotId}/end', body: v),
    );
    if (values != null) {
      ref.invalidate(liveRoomsProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) showInfo(context, values['outcome'] == 'refund' ? 'Class ended; the learners were refunded.' : 'Class ended; the tutor was paid.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = ref.watch(liveRoomsProvider);
    return PageFrame(
      title: 'Live sessions',
      subtitle: 'Classes in progress right now.',
      scroll: true,
      actions: [
        OutlinedButton.icon(onPressed: () => ref.invalidate(liveRoomsProvider), icon: const Icon(Icons.refresh), label: const Text('Refresh')),
      ],
      child: AsyncView(
        value: rooms,
        onRetry: () => ref.invalidate(liveRoomsProvider),
        data: (data) {
          if (data.rooms.isEmpty) {
            return const EmptyState(icon: Icons.videocam_off_outlined, title: 'No classes live right now', body: 'A class shows here when its tutor starts it.');
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!data.videoAvailable)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: StatusChip('Video server not set up: who is in each room can\'t be shown', tone: Tone.warn, icon: Icons.info_outline),
                ),
              TileGrid(
                minWidth: 360,
                children: [for (final r in data.rooms) _RoomCard(room: r, onEnd: () => _end(r))],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({required this.room, required this.onEnd});

  final LiveRoom room;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final people = room.participants;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const StatusChip('LIVE', tone: Tone.bad, icon: Icons.circle),
                const SizedBox(width: 8),
                if (room.overtime) const StatusChip('Past its end time', tone: Tone.warn),
                const Spacer(),
                Icon(room.online ? Icons.videocam_outlined : Icons.place_outlined, size: 18),
                const SizedBox(width: 4),
                Text(room.online ? 'Online' : (room.venue ?? 'In person'), style: text.bodySmall),
              ],
            ),
            const SizedBox(height: 10),
            Text(room.sessionTitle, style: text.titleMedium),
            if (room.tutor != null) Text('with ${room.tutor!.fullName} (@${room.tutor!.username})', style: text.bodyMedium),
            const SizedBox(height: 8),
            Fact('Started', HiveFormat.time(room.liveStartedAt)),
            Fact('Scheduled', '${HiveFormat.time(room.startsAt)} – ${HiveFormat.time(room.endsAt)}'),
            Fact('Booked', '${room.bookedCount} ${room.bookedCount == 1 ? 'learner' : 'learners'}'),
            if (room.online) ...[
              const PanelHeading('In the room'),
              if (room.participantsError)
                const Text('Couldn\'t reach the video server.')
              else if (people == null)
                const Text('—')
              else if (people.isEmpty)
                const Text('Nobody has joined.')
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final p in people) StatusChip(p.role == 'tutor' ? '${p.name} (tutor)' : p.name, tone: p.role == 'tutor' ? Tone.honey : Tone.neutral)],
                ),
            ],
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerRight, child: OutlinedButton(onPressed: onEnd, child: const Text('End class'))),
          ],
        ),
      ),
    );
  }
}
