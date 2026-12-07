import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/live_events.dart';
import '../../app/session.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../tutor/live_actions.dart';

/// Data messages inside a call (LiveKit data channel; the server allows them for both roles).
abstract final class CallTopics {
  /// {"raised": bool}: a learner's hand.
  static const hand = 'hand';

  /// {"text": "..."}: in-call chat.
  static const chat = 'chat';

  /// {"action": "unmute" | "mute"}: the tutor asks one learner to talk or to stop.
  static const control = 'control';
}

class CallChatLine {
  const CallChatLine(this.name, this.text, this.mine);
  final String name;
  final String text;
  final bool mine;
}

/// Connects to a live slot's video call. The token comes from `POST /slots/:id/live/token`
/// (tutor or a learner with a booking); the room is LiveKit's.
abstract class CallConnector {
  Future<Room> connect(CallAccess access);
}

class LiveKitConnector implements CallConnector {
  @override
  Future<Room> connect(CallAccess access) async {
    final room = Room(roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
    await room.connect(access.url, access.token);
    return room;
  }
}

final callConnectorProvider = Provider<CallConnector>((ref) => LiveKitConnector());

/// The live call: the learner view (screen share large, tiles, Unmute / Camera / Hand up /
/// Chat / Leave) and the tutor view (Mic / Camera / Share / People / End, raised hands with
/// Unmute). On wide windows the tiles and chat sit in a side column.
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key, required this.slotId});

  final String slotId;

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

enum _Panel { none, chat, people }

class _CallScreenState extends ConsumerState<CallScreen> {
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  CallAccess? _access;
  Object? _error;
  String? _ended;
  bool _connecting = true;
  bool _handUp = false;
  _Panel _panel = _Panel.none;
  final _raised = <String>{};
  final _chat = <CallChatLine>[];
  int _unreadChat = 0;
  final _chatInput = TextEditingController();
  StreamSubscription<HiveEvent>? _events;

  bool get _isTutor => _access?.isTutor ?? false;

  @override
  void initState() {
    super.initState();
    _events = ref.read(liveEventsProvider.notifier).events.listen((e) {
      if (e.name == 'slot:ended' && e.map.str('slotId') == widget.slotId) _onEnded('The session has ended. Thanks for joining!');
    });
    _join();
  }

  @override
  void dispose() {
    _events?.cancel();
    _chatInput.dispose();
    unawaited(_leaveRoom());
    super.dispose();
  }

  Future<void> _leaveRoom() async {
    final room = _room;
    final listener = _listener;
    _room = null;
    _listener = null;
    await listener?.dispose();
    if (room != null) {
      await room.disconnect();
      await room.dispose();
    }
  }

  Future<void> _join() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiProvider).post('/slots/${widget.slotId}/live/token');
      final access = CallAccess.maybe(res.optObj('call'));
      if (access == null) throw const ApiException(code: 'no_video_call', message: 'This session has no video call.');
      final room = await ref.read(callConnectorProvider).connect(access);
      if (!mounted) {
        await room.disconnect();
        return;
      }
      final listener = room.createListener();
      listener
        ..on<DataReceivedEvent>(_onData)
        ..on<RoomDisconnectedEvent>((_) => _onEnded(_ended ?? 'You left the call.'))
        ..listen((_) {
          if (mounted) setState(() {});
        });
      setState(() {
        _access = access;
        _room = room;
        _listener = listener;
        _connecting = false;
      });
      // Tutors start with the microphone on; learners join muted and unmute to talk.
      if (access.isTutor) await _safely(() => room.localParticipant?.setMicrophoneEnabled(true));
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = e;
        });
      }
    }
  }

  Future<void> _safely(Future<Object?>? Function() action, {String? failure}) async {
    try {
      await action();
    } catch (e) {
      if (mounted && failure != null) showMessage(context, failure);
    }
    if (mounted) setState(() {});
  }

  void _onEnded(String message) {
    if (_ended != null || !mounted) return;
    setState(() => _ended = message);
    unawaited(_leaveRoom());
  }

  void _onData(DataReceivedEvent e) {
    Map<String, dynamic> payload;
    try {
      payload = (jsonDecode(utf8.decode(e.data)) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    final from = e.participant;
    final identity = from?.identity ?? e.participantIdentity;
    switch (e.topic) {
      case CallTopics.hand:
        setState(() => payload['raised'] == true ? _raised.add(identity) : _raised.remove(identity));
      case CallTopics.chat:
        setState(() {
          _chat.add(CallChatLine(from?.name ?? 'Someone', '${payload['text'] ?? ''}', false));
          if (_panel != _Panel.chat) _unreadChat += 1;
        });
      case CallTopics.control:
        // Only the tutor may ask; anyone else's control message is ignored.
        if (from?.attributes['role'] != 'tutor') return;
        final room = _room;
        if (payload['action'] == 'unmute') {
          _setHand(false);
          _safely(() => room?.localParticipant?.setMicrophoneEnabled(true), failure: 'Couldn’t turn on your microphone.');
          showMessage(context, 'The tutor unmuted you. Go ahead and talk!');
        } else if (payload['action'] == 'mute') {
          _safely(() => room?.localParticipant?.setMicrophoneEnabled(false));
        }
    }
  }

  Future<void> _send(String topic, Map<String, Object?> payload, {List<String>? to}) async {
    try {
      await _room?.localParticipant?.publishData(utf8.encode(jsonEncode(payload)), reliable: true, topic: topic, destinationIdentities: to);
    } catch (_) {
      if (mounted) showMessage(context, 'That didn’t send. Check your connection.');
    }
  }

  void _setHand(bool up) {
    setState(() => _handUp = up);
    _send(CallTopics.hand, {'raised': up});
  }

  void _sendChat() {
    final text = _chatInput.text.trim();
    if (text.isEmpty) return;
    _chatInput.clear();
    setState(() => _chat.add(CallChatLine('You', text, true)));
    _send(CallTopics.chat, {'text': text});
  }

  void _unmute(String identity) {
    setState(() => _raised.remove(identity));
    _send(CallTopics.control, {'action': 'unmute'}, to: [identity]);
  }

  Future<void> _toggleShare() async {
    final local = _room?.localParticipant;
    if (local == null) return;
    if (local.isScreenShareEnabled()) {
      await _safely(() => local.setScreenShareEnabled(false));
      return;
    }
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux) {
      final source = await showDialog<Object?>(context: context, builder: (_) => ScreenSelectDialog(titleText: 'Choose what to share', shareText: 'Share'));
      if (source == null) return;
      final id = (source as dynamic).id as String?;
      await _safely(
        () => local.setScreenShareEnabled(true, captureScreenAudio: false, screenShareCaptureOptions: ScreenShareCaptureOptions(sourceId: id, maxFrameRate: 15.0)),
        failure: 'Couldn’t share your screen.',
      );
    } else {
      await _safely(() => local.setScreenShareEnabled(true), failure: 'Screen sharing works from the Windows app.');
    }
  }

  Future<void> _end() async {
    if (await endLive(context, ref, widget.slotId)) _onEnded('You ended the session. Your learners’ Honey is on its way to you.');
  }

  void _leave() {
    unawaited(_leaveRoom());
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(_isTutor ? '/hive' : '/bookings');
    }
  }

  // ---------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_ended != null) return _Message(icon: Icons.check_circle_outline_rounded, title: _ended!, onClose: _leave);
    if (_error != null) {
      return _Message(icon: Icons.videocam_off_rounded, title: 'Couldn’t join the call', body: errorText(_error!), onClose: _leave, onRetry: _join);
    }
    final room = _room;
    if (_connecting || room == null) {
      return const Scaffold(
        backgroundColor: HiveColors.propolis,
        body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 16), Text('Joining…', style: TextStyle(color: HiveColors.white))])),
      );
    }

    final local = room.localParticipant;
    final people = <Participant>[?local, ...room.remoteParticipants.values];
    final share = _screenShare(people);
    final tutor = people.where((p) => p.attributes['role'] == 'tutor').firstOrNull;
    final wide = isWide(context);

    final stage = share != null
        ? _VideoBox(track: share.$2, label: '${share.$1.name.isEmpty ? 'Tutor' : share.$1.name} is sharing', fit: VideoViewFit.contain)
        : (tutor != null ? _ParticipantTile(participant: tutor, large: true, handUp: _raised.contains(tutor.identity)) : const SizedBox.shrink());
    final tiles = [for (final p in people) if (share != null || p != tutor) p];

    final body = wide
        ? Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: Padding(padding: const EdgeInsets.all(12), child: stage)),
                    if (_isTutor && _raised.isNotEmpty) _raisedBanner(people),
                    _controls(local),
                  ],
                ),
              ),
              SizedBox(width: 340, child: _sideColumn(people, tiles)),
            ],
          )
        : Column(
            children: [
              Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 4), child: stage)),
              if (tiles.isNotEmpty)
                SizedBox(
                  height: 120,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      for (final p in tiles)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SizedBox(width: 150, child: _ParticipantTile(participant: p, handUp: _raised.contains(p.identity))),
                        ),
                    ],
                  ),
                ),
              if (_isTutor && _raised.isNotEmpty) _raisedBanner(people),
              _controls(local),
            ],
          );

    return Scaffold(
      backgroundColor: HiveColors.propolis,
      appBar: AppBar(
        backgroundColor: HiveColors.propolis,
        foregroundColor: HiveColors.white,
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            const LiveBadge(),
            const SizedBox(width: 10),
            Expanded(child: Text(_isTutor ? 'You’re live' : 'Live session', overflow: TextOverflow.ellipsis)),
            Text('${people.length} here', style: const TextStyle(fontSize: 14)),
          ],
        ),
      ),
      body: SafeArea(child: body),
    );
  }

  (Participant, VideoTrack)? _screenShare(List<Participant> people) {
    for (final p in people) {
      for (final pub in p.videoTrackPublications) {
        final track = pub.track;
        if (pub.source == TrackSource.screenShareVideo && track is VideoTrack && !pub.muted) return (p, track);
      }
    }
    return null;
  }

  Widget _raisedBanner(List<Participant> people) {
    return Container(
      color: HiveColors.honeySoft,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        children: [
          for (final p in people.where((p) => _raised.contains(p.identity)))
            Row(
              children: [
                const Icon(Icons.front_hand_rounded, color: HiveColors.propolis),
                const SizedBox(width: 8),
                Expanded(child: Text('${p.name.isEmpty ? 'A learner' : p.name} raised a hand', style: const TextStyle(color: HiveColors.propolis))),
                TextButton(onPressed: () => setState(() => _raised.remove(p.identity)), child: const Text('Dismiss')),
                FilledButton(onPressed: () => _unmute(p.identity), child: const Text('Unmute')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _controls(LocalParticipant? local) {
    final mic = local?.isMicrophoneEnabled() ?? false;
    final cam = local?.isCameraEnabled() ?? false;
    final sharing = local?.isScreenShareEnabled() ?? false;
    final canShare = _isTutor && (kIsWeb || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux);
    final wide = isWide(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          _ControlButton(
            key: const ValueKey('call-mic'),
            icon: mic ? Icons.mic_rounded : Icons.mic_off_rounded,
            label: _isTutor ? 'Mic' : (mic ? 'Mute' : 'Unmute'),
            active: mic,
            onPressed: () => _safely(() => local?.setMicrophoneEnabled(!mic), failure: 'Couldn’t use your microphone.'),
          ),
          _ControlButton(
            key: const ValueKey('call-camera'),
            icon: cam ? Icons.videocam_rounded : Icons.videocam_off_rounded,
            label: 'Camera',
            active: cam,
            onPressed: () => _safely(() => local?.setCameraEnabled(!cam), failure: 'Couldn’t use your camera.'),
          ),
          if (canShare)
            _ControlButton(key: const ValueKey('call-share'), icon: Icons.screen_share_rounded, label: sharing ? 'Stop share' : 'Share', active: sharing, onPressed: _toggleShare),
          if (!_isTutor)
            _ControlButton(key: const ValueKey('call-hand'), icon: Icons.front_hand_rounded, label: _handUp ? 'Hand down' : 'Hand up', active: _handUp, onPressed: () => _setHand(!_handUp)),
          if (!wide)
            _ControlButton(
              icon: Icons.chat_bubble_rounded,
              label: 'Chat',
              badge: _unreadChat,
              onPressed: () {
                setState(() => _unreadChat = 0);
                _showSheet(_Panel.chat);
              },
            ),
          if (_isTutor && !wide) _ControlButton(icon: Icons.people_alt_rounded, label: 'People', onPressed: () => _showSheet(_Panel.people)),
          if (_isTutor)
            _ControlButton(key: const ValueKey('call-end'), icon: Icons.stop_circle_rounded, label: 'End', danger: true, onPressed: _end)
          else
            _ControlButton(key: const ValueKey('call-leave'), icon: Icons.call_end_rounded, label: 'Leave', danger: true, onPressed: _leave),
        ],
      ),
    );
  }

  void _showSheet(_Panel panel) {
    setState(() => _panel = panel);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, setSheet) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: panel == _Panel.chat ? _chatPanel(onSent: () => setSheet(() {})) : _peoplePanel(_everyone()),
        ),
      ),
    ).whenComplete(() {
      if (mounted) setState(() => _panel = _Panel.none);
    });
  }

  List<Participant> _everyone() {
    final room = _room;
    if (room == null) return const [];
    return <Participant>[?room.localParticipant, ...room.remoteParticipants.values];
  }

  Widget _sideColumn(List<Participant> people, List<Participant> tiles) {
    return DefaultTabController(
      length: 2,
      child: Container(
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          children: [
            if (tiles.isNotEmpty)
              SizedBox(
                height: 240,
                child: GridView.count(
                  crossAxisCount: 2,
                  padding: const EdgeInsets.all(8),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 4 / 3,
                  children: [for (final p in tiles) _ParticipantTile(participant: p, handUp: _raised.contains(p.identity))],
                ),
              ),
            TabBar(
              onTap: (i) => setState(() {
                _panel = i == 0 ? _Panel.chat : _Panel.people;
                if (i == 0) _unreadChat = 0;
              }),
              tabs: [
                Tab(child: _unreadChat > 0 && _panel != _Panel.chat ? Badge.count(count: _unreadChat, child: const Text('Chat')) : const Text('Chat')),
                Tab(text: 'People (${people.length})'),
              ],
            ),
            Expanded(child: TabBarView(children: [_chatPanel(), _peoplePanel(people)])),
          ],
        ),
      ),
    );
  }

  Widget _chatPanel({VoidCallback? onSent}) {
    return Column(
      children: [
        Expanded(
          child: _chat.isEmpty
              ? const EmptyView(icon: Icons.chat_bubble_outline_rounded, title: 'No messages yet', body: 'Questions? Type them here.')
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: _chat.length,
                  itemBuilder: (context, i) {
                    final line = _chat[_chat.length - 1 - i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${line.name}  ', style: TextStyle(fontWeight: FontWeight.w700, color: line.mine ? HiveColors.lavender : null)),
                            TextSpan(text: line.text),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 8, 8 + MediaQuery.viewInsetsOf(context).bottom),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('call-chat-input'),
                  controller: _chatInput,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) {
                    _sendChat();
                    onSent?.call();
                  },
                  decoration: const InputDecoration(hintText: 'Message everyone'),
                ),
              ),
              IconButton(
                tooltip: 'Send',
                onPressed: () {
                  _sendChat();
                  onSent?.call();
                },
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _peoplePanel(List<Participant> people) {
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        for (final p in people)
          ListTile(
            leading: Icon(p.attributes['role'] == 'tutor' ? Icons.school_rounded : Icons.person_rounded),
            title: Text(p is LocalParticipant ? '${p.name} (you)' : (p.name.isEmpty ? p.identity : p.name)),
            subtitle: Text(p.attributes['role'] == 'tutor' ? 'Tutor' : 'Learner'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_raised.contains(p.identity)) const Icon(Icons.front_hand_rounded, color: HiveColors.honey),
                Icon(p.isMicrophoneEnabled() ? Icons.mic_rounded : Icons.mic_off_rounded, size: 20),
                if (_isTutor && p is RemoteParticipant && p.attributes['role'] != 'tutor')
                  p.isMicrophoneEnabled()
                      ? TextButton(onPressed: () => _send(CallTopics.control, {'action': 'mute'}, to: [p.identity]), child: const Text('Mute'))
                      : TextButton(onPressed: () => _unmute(p.identity), child: const Text('Unmute')),
              ],
            ),
          ),
      ],
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({super.key, required this.icon, required this.label, required this.onPressed, this.active = false, this.danger = false, this.badge = 0});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool active;
  final bool danger;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final bg = danger ? HiveColors.ember : (active ? HiveColors.white : HiveColors.nightCard);
    final fg = danger ? HiveColors.white : (active ? HiveColors.propolis : HiveColors.white);
    final button = IconButton.filled(
      tooltip: label,
      style: IconButton.styleFrom(backgroundColor: bg, foregroundColor: fg, minimumSize: const Size(56, 56)),
      onPressed: onPressed,
      icon: Icon(icon),
    );
    return SizedBox(
      width: 72,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge > 0 ? Badge.count(count: badge, child: button) : button,
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: HiveColors.white, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

class _VideoBox extends StatelessWidget {
  const _VideoBox({required this.track, required this.label, this.fit = VideoViewFit.cover});

  final VideoTrack track;
  final String label;
  final VideoViewFit fit;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          VideoTrackRenderer(track, fit: fit),
          Positioned(left: 8, bottom: 8, child: _NameTag(label)),
        ],
      ),
    );
  }
}

class _NameTag extends StatelessWidget {
  const _NameTag(this.text, {this.muted = false, this.handUp = false});

  final String text;
  final bool muted;
  final bool handUp;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (handUp) ...[const Icon(Icons.front_hand_rounded, size: 14, color: HiveColors.honey), const SizedBox(width: 4)],
          if (muted) ...[const Icon(Icons.mic_off_rounded, size: 14, color: HiveColors.white), const SizedBox(width: 4)],
          Flexible(child: Text(text, style: const TextStyle(color: HiveColors.white, fontSize: 12), overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}

/// A person in the call: their camera, or their initials in a hexagon.
class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({required this.participant, this.large = false, this.handUp = false});

  final Participant participant;
  final bool large;
  final bool handUp;

  @override
  Widget build(BuildContext context) {
    final p = participant;
    VideoTrack? camera;
    for (final pub in p.videoTrackPublications) {
      final track = pub.track;
      if (pub.source == TrackSource.camera && track is VideoTrack && !pub.muted) camera = track;
    }
    final name = p is LocalParticipant ? 'You' : (p.name.isEmpty ? 'Guest' : p.name);
    final initials = name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: HiveColors.nightCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.isSpeaking ? HiveColors.honey : Colors.transparent, width: 3),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (camera != null)
            VideoTrackRenderer(camera, fit: VideoViewFit.cover, mirrorMode: p is LocalParticipant ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off)
          else
            Center(child: HexAvatar(initials: initials.isEmpty ? '?' : initials, size: large ? 120 : 52, borderColor: null)),
          Positioned(left: 8, bottom: 8, right: 8, child: Align(alignment: Alignment.centerLeft, child: _NameTag(name, muted: !p.isMicrophoneEnabled(), handUp: handUp))),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, this.body, required this.onClose, this.onRetry});

  final IconData icon;
  final String title;
  final String? body;
  final VoidCallback onClose;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: EmptyView(
          icon: icon,
          title: title,
          body: body,
          action: Wrap(
            spacing: 8,
            children: [
              if (onRetry != null) OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
              FilledButton(key: const ValueKey('call-close'), onPressed: onClose, child: const Text('Close')),
            ],
          ),
        ),
      ),
    );
  }
}
