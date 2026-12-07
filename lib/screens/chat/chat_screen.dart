import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/live_events.dart';
import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

/// HiveChat: the conversation list and a thread. Two panes on wide windows.
class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key, this.selectedId});

  final String? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = selectedId;
    if (!isWide(context)) {
      return id == null ? const _ConversationList() : ThreadView(key: ValueKey(id), conversationId: id, showBack: true);
    }
    return Row(
      children: [
        SizedBox(width: 360, child: _ConversationList(selectedId: id)),
        const VerticalDivider(width: 1),
        Expanded(
          child: id == null
              ? const Scaffold(body: EmptyView(icon: Icons.forum_outlined, title: 'Pick a chat', body: 'Or start one with a tutor or a friend.'))
              : ThreadView(key: ValueKey(id), conversationId: id),
        ),
      ],
    );
  }
}

class _ConversationList extends ConsumerWidget {
  const _ConversationList({this.selectedId});

  final String? selectedId;

  Future<void> _support(BuildContext context, WidgetRef ref) async {
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'support'});
      ref.invalidate(conversationsProvider);
      if (context.mounted) context.go('/chat/${res.obj('conversation').str('id')}');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversations = ref.watch(conversationsProvider);
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('HiveChat'),
        actions: [
          IconButton(tooltip: 'Chat with SkillHive', onPressed: () => _support(context, ref), icon: const Icon(Icons.support_agent_rounded)),
          IconButton(tooltip: 'Add friend', onPressed: () => context.push('/chat/add'), icon: const Icon(Icons.person_add_alt_1_rounded)),
        ],
      ),
      body: AsyncView(
        value: conversations,
        onRetry: () => ref.invalidate(conversationsProvider),
        builder: (list) => list.isEmpty
            ? EmptyView(
                icon: Icons.forum_outlined,
                title: 'No chats yet',
                body: 'Message a tutor from their session page, or add a friend.',
                action: FilledButton.icon(onPressed: () => context.push('/chat/add'), icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('Add friend')),
              )
            : RefreshIndicator(
                onRefresh: () async => ref.invalidate(conversationsProvider),
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final c = list[i];
                    final last = c.lastMessage;
                    final mine = last != null && last.senderId == me?.id;
                    return ListTile(
                      key: ValueKey('conversation-${c.id}'),
                      selected: c.id == selectedId,
                      leading: c.support
                          ? const CircleAvatar(backgroundColor: HiveColors.honeySoft, child: Icon(Icons.support_agent_rounded, color: HiveColors.propolis))
                          : c.withPerson == null
                          ? const CircleAvatar(child: Icon(Icons.person_rounded))
                          : PersonAvatar.of(c.withPerson!, size: 44, online: c.online),
                      title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: c.unread > 0 ? FontWeight.w800 : null)),
                      subtitle: last == null
                          ? null
                          : Text(
                              '${mine ? 'You: ' : ''}${last.kind == 'session_request' ? 'Session request' : last.preview}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (last?.at != null) Text(HiveFormat.ago(last!.at), style: Theme.of(context).textTheme.bodySmall),
                          if (c.unread > 0) ...[const SizedBox(height: 4), Badge.count(count: c.unread)],
                        ],
                      ),
                      onTap: () => context.go('/chat/${c.id}'),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

/// One conversation: messages (older ones load on scroll up), typing, Seen, session-request cards.
class ThreadView extends ConsumerStatefulWidget {
  const ThreadView({super.key, required this.conversationId, this.showBack = false});

  final String conversationId;
  final bool showBack;

  @override
  ConsumerState<ThreadView> createState() => _ThreadViewState();
}

class _ThreadViewState extends ConsumerState<ThreadView> {
  final _messages = <ChatMessage>[];
  final _pending = <String, String>{}; // clientId → body, while sending
  final _input = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<HiveEvent>? _events;
  bool _loading = true;
  bool _hasMore = false;
  bool _loadingOlder = false;
  Object? _error;
  DateTime? _otherTypingUntil;
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _typingTimer;
  final _random = Random();

  String get _id => widget.conversationId;

  @override
  void initState() {
    super.initState();
    _events = ref.read(liveEventsProvider.notifier).events.listen(_onEvent);
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) _loadOlder();
    });
    _load();
  }

  @override
  void dispose() {
    _events?.cancel();
    _typingTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await ref.read(apiProvider).get('/conversations/$_id/messages', query: {'limit': 30});
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll([for (final m in res.objs('items')) ChatMessage.fromJson(m)]);
        _sort();
        _hasMore = res.flag('hasMore');
        _loading = false;
        _error = null;
      });
      _markRead();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e;
        });
      }
    }
  }

  Future<void> _loadOlder() async {
    if (!_hasMore || _loadingOlder || _messages.isEmpty) return;
    _loadingOlder = true;
    try {
      final res = await ref.read(apiProvider).get('/conversations/$_id/messages', query: {'limit': 30, 'before': _messages.first.id});
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, [for (final m in res.objs('items')) ChatMessage.fromJson(m)]);
        _sort();
        _hasMore = res.flag('hasMore');
      });
    } catch (_) {
      // Scrolling up again retries.
    } finally {
      _loadingOlder = false;
    }
  }

  void _sort() => _messages.sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));

  Future<void> _markRead() async {
    try {
      await ref.read(apiProvider).post('/conversations/$_id/read');
      ref.invalidate(conversationsProvider);
    } catch (_) {
      // Marked read next time.
    }
  }

  void _upsert(ChatMessage m) {
    final at = _messages.indexWhere((x) => x.id == m.id || (x.clientId == m.clientId && x.senderId == m.senderId));
    if (at >= 0) {
      _messages[at] = m;
    } else {
      _messages.add(m);
      _sort();
    }
    _pending.remove(m.clientId);
  }

  void _onEvent(HiveEvent e) {
    final data = e.map;
    if (data.str('conversationId') != _id || !mounted) return;
    final myId = ref.read(meProvider)?.id;
    switch (e.name) {
      case 'message:new' || 'message:updated':
        final m = ChatMessage.fromJson(data.obj('message'));
        setState(() {
          _upsert(m);
          if (m.senderId != myId) _otherTypingUntil = null;
        });
        if (e.name == 'message:new' && m.senderId != myId) _markRead();
      case 'message:read':
        final reader = data.str('userId');
        if (reader == myId) return;
        setState(() {
          for (var i = 0; i < _messages.length; i++) {
            final m = _messages[i];
            if (m.senderId == myId && !m.readBy.contains(reader)) {
              _messages[i] = ChatMessage(
                id: m.id,
                conversationId: m.conversationId,
                senderId: m.senderId,
                fromSupport: m.fromSupport,
                kind: m.kind,
                body: m.body,
                clientId: m.clientId,
                readBy: [...m.readBy, reader],
                createdAt: m.createdAt,
                sessionRequest: m.sessionRequest,
              );
            }
          }
        });
      case 'typing':
        if (data.str('userId') == myId) return;
        setState(() => _otherTypingUntil = DateTime.now().add(const Duration(seconds: 4)));
        _typingTimer?.cancel();
        _typingTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() {});
        });
    }
  }

  void _onTyping(String _) {
    final now = DateTime.now();
    if (now.difference(_lastTypingSent) < const Duration(seconds: 2)) return;
    _lastTypingSent = now;
    ref.read(liveEventsProvider.notifier).emit('typing', {'conversationId': _id});
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty) return;
    final clientId = '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';
    setState(() {
      _pending[clientId] = body;
      _input.clear();
    });
    try {
      final res = await ref.read(apiProvider).post('/conversations/$_id/messages', body: {'clientId': clientId, 'body': body});
      if (mounted) setState(() => _upsert(ChatMessage.fromJson(res.obj('message'))));
      ref.invalidate(conversationsProvider);
      ref.invalidate(missionsProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pending.remove(clientId);
        if (_input.text.isEmpty) _input.text = body;
      });
      showError(context, e);
    }
  }

  Future<void> _respond(ChatMessage m, String action) async {
    try {
      final res = await ref.read(apiProvider).post('/messages/${m.id}/session-request', body: {'action': action});
      if (mounted) setState(() => _upsert(ChatMessage.fromJson(res.obj('message'))));
      if (action == 'accept' && mounted) showMessage(context, 'Accepted. Open a time for it in Your hive so they can book.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final conversation = (ref.watch(conversationsProvider).value ?? const <Conversation>[]).where((c) => c.id == _id).firstOrNull;
    final typing = _otherTypingUntil != null && _otherTypingUntil!.isAfter(DateTime.now());
    final title = conversation?.title ?? 'Chat';
    final other = conversation?.withPerson;

    // The newest of my messages someone has read: "Seen" goes under it (direct chats).
    String? seenId;
    if (conversation?.support != true) {
      for (final m in _messages.reversed) {
        if (m.senderId == me?.id) {
          if (m.readBy.isNotEmpty) seenId = m.id;
          break;
        }
      }
    }
    final items = [
      ..._messages,
      for (final e in _pending.entries)
        ChatMessage(id: 'pending-${e.key}', conversationId: _id, senderId: me?.id ?? '', fromSupport: false, kind: 'text', body: e.value, clientId: e.key, readBy: const [], createdAt: null),
    ];

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.showBack ? BackButton(onPressed: () => context.go('/chat')) : null,
        titleSpacing: widget.showBack ? 0 : 16,
        title: Row(
          children: [
            if (other != null) ...[PersonAvatar.of(other, size: 36, online: conversation?.online ?? false), const SizedBox(width: 10)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, overflow: TextOverflow.ellipsis),
                  if (typing)
                    Text('typing…', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: HiveColors.lavender))
                  else if (other != null)
                    Text(conversation?.online == true ? 'Online' : 'Offline', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? ErrorView(error: _error!, onRetry: _load)
                : items.isEmpty
                ? const EmptyView(icon: Icons.waving_hand_rounded, title: 'Say hi!', body: 'Ask about a session, or just say hello.')
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final m = items[items.length - 1 - i];
                      final mine = m.senderId == me?.id && !m.fromSupport;
                      return _Bubble(
                        message: m,
                        mine: mine,
                        sending: m.id.startsWith('pending-'),
                        seen: m.id == seenId,
                        canRespond: !mine && m.kind == 'session_request' && m.sessionRequest?['status'] == 'pending',
                        onRespond: (action) => _respond(m, action),
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: CallbackShortcuts(
                      bindings: {const SingleActivator(LogicalKeyboardKey.enter): _send},
                      child: TextField(
                        key: const ValueKey('chat-input'),
                        controller: _input,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 2000,
                        onChanged: _onTyping,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(hintText: 'Message', counterText: ''),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(key: const ValueKey('chat-send'), tooltip: 'Send', onPressed: _send, icon: const Icon(Icons.send_rounded)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine, required this.sending, required this.seen, required this.canRespond, required this.onRespond});

  final ChatMessage message;
  final bool mine;
  final bool sending;
  final bool seen;
  final bool canRespond;
  final void Function(String action) onRespond;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (message.kind == 'system') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(message.body, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      );
    }
    final request = message.sessionRequest;
    final bg = mine ? HiveColors.honey : scheme.surfaceContainerHighest;
    final fg = mine ? HiveColors.propolis : scheme.onSurface;
    Widget content;
    if (message.kind == 'session_request' && request != null) {
      final status = request['status'] as String? ?? 'pending';
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [Icon(Icons.event_note_rounded, size: 18, color: fg), const SizedBox(width: 6), Text('Session request', style: theme.textTheme.labelLarge?.copyWith(color: fg))],
          ),
          const SizedBox(height: 6),
          Text('${request['topic'] ?? ''}', style: theme.textTheme.titleSmall?.copyWith(color: fg)),
          if (request['preferredTime'] != null) Text('When: ${request['preferredTime']}', style: TextStyle(color: fg)),
          const SizedBox(height: 6),
          if (canRespond)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(onPressed: () => onRespond('accept'), child: const Text('Accept')),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: () => onRespond('decline'), child: const Text('Decline')),
              ],
            )
          else
            Text(
              switch (status) {
                'accepted' => 'Accepted',
                'declined' => 'Declined',
                _ => 'Waiting for an answer',
              },
              style: theme.textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w700),
            ),
        ],
      );
    } else {
      content = Text(message.body, style: TextStyle(color: fg));
    }
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: message.fromSupport ? HiveColors.lavenderSoft : bg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(mine ? 18 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 18),
                ),
              ),
              child: DefaultTextStyle.merge(style: TextStyle(color: message.fromSupport ? HiveColors.propolis : fg), child: content),
            ),
            if (sending)
              Text('Sending…', style: theme.textTheme.bodySmall)
            else if (seen)
              Text('Seen', style: theme.textTheme.bodySmall)
            else if (message.createdAt != null)
              Text(HiveFormat.time(message.createdAt), style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// Add friend: exact username or student ID, or part of a name.
class AddFriendScreen extends ConsumerStatefulWidget {
  const AddFriendScreen({super.key});

  @override
  ConsumerState<AddFriendScreen> createState() => _AddFriendScreenState();
}

class _AddFriendScreenState extends ConsumerState<AddFriendScreen> {
  final _q = TextEditingController();
  List<Person>? _results;
  Object? _error;
  bool _busy = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_q.text.trim().length < 2) return;
    setState(() => _busy = true);
    try {
      final res = await ref.read(apiProvider).get('/users/lookup', query: {'q': _q.text.trim()});
      if (mounted) {
        setState(() {
          _results = [for (final u in res.objs('users')) Person.fromJson(u)];
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Person p) async {
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'direct', 'userId': p.id});
      ref.invalidate(conversationsProvider);
      if (mounted) context.go('/chat/${res.obj('conversation').str('id')}');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Scaffold(
      appBar: AppBar(title: const Text('Add friend')),
      body: PageBody(
        children: [
          TextField(
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Username, student ID or name',
              suffixIcon: _busy
                  ? const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : IconButton(tooltip: 'Search', onPressed: _search, icon: const Icon(Icons.search_rounded)),
            ),
          ),
          const SizedBox(height: 12),
          if (_error != null) ErrorView(error: _error!, onRetry: _search),
          if (results != null && results.isEmpty) const EmptyView(icon: Icons.person_search_rounded, title: 'No one found', body: 'Check the spelling, or try their student ID.'),
          if (results != null)
            for (final p in results)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: PersonAvatar.of(p),
                  title: Text(p.fullName),
                  subtitle: Text(['@${p.username}', if (p.schoolLine.isNotEmpty) p.schoolLine].join(' · ')),
                  trailing: FilledButton.tonal(onPressed: () => _open(p), child: const Text('Message')),
                ),
              ),
        ],
      ),
    );
  }
}
