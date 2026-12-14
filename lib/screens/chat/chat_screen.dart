import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/live_events.dart';
import '../../app/session.dart';
import '../../app/settings.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/hive_3d.dart';
import '../../widgets/hive_look.dart';
import '../booking/session_screen.dart';
import '../home/home_frame.dart';
import '../profile/profile_parts.dart';

/// HiveChat, as the HiveChat design draws it. Wide windows: under the honey bar, the chats, the
/// open chat on a honeycomb, and its details (who they are, Mute, sessions together). Phones: the
/// chats under a honey header; a chat takes the whole screen, its details in a sheet.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.selectedId});

  final String? selectedId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _search = TextEditingController();
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _support() async {
    try {
      final res = await ref.read(apiProvider).post('/conversations', body: {'type': 'support'});
      ref.invalidate(conversationsProvider);
      if (mounted) context.go('/chat/${res.obj('conversation').str('id')}');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _addFriend() => context.push('/chat/add');

  @override
  Widget build(BuildContext context) {
    final id = widget.selectedId;
    final list = _ChatList(
      selectedId: id,
      search: _search,
      unreadOnly: _unreadOnly,
      onUnreadOnly: (v) => setState(() => _unreadOnly = v),
      onSupport: _support,
      onAddFriend: _addFriend,
    );
    if (!isWide(context)) {
      if (id != null) return ThreadView(key: ValueKey(id), conversationId: id);
      return HomeFrame(
        phoneHeader: _PhoneChatsHeader(search: _search, onSupport: _support, onAddFriend: _addFriend),
        body: list,
      );
    }
    return HomeFrame(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 330, child: list),
          Expanded(child: id == null ? const _PickAChat() : ThreadView(key: ValueKey(id), conversationId: id)),
        ],
      ),
    );
  }
}

/// Whether a wide chat shows its details column; the (i) button switches it.
final chatDetailsOpenProvider = NotifierProvider<_DetailsOpen, bool>(_DetailsOpen.new);

class _DetailsOpen extends Notifier<bool> {
  @override
  bool build() => true;

  void toggle() => state = !state;
}

// ---------------------------------------------------------------------------------------------
// Colours of the HiveChat design that the Home look doesn't have

const _onlineGreen = Color(0xFF2E8A5A);
const _offlineDot = Color(0xFFC9BBA0);
const _requestBody = Color(0xFF33261A);
const _requestText = Color(0xFFE6D9C2);
const _requestMuted = Color(0xFFB9A888);
const _acceptedText = Color(0xFF9FE0BC);

/// Small honey-brown text on honey tints (the Session button, the bee chip).
Color _honeyInk(HiveLook look) => look.dark ? HiveLook.honeyBright : const Color(0xFF8A5A10);

/// The faint honeycomb behind a chat.
Widget _comb(HiveLook look) => Positioned.fill(
  child: ColoredBox(
    color: look.page,
    child: HexPattern(color: const Color(0xFFE9B44C), opacity: look.dark ? 0.07 : 0.14),
  ),
);

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

// ---------------------------------------------------------------------------------------------
// The list of chats

/// The phone header: HiveChat, Support and Add friend, then the chat search; a bee flies behind.
class _PhoneChatsHeader extends StatelessWidget {
  const _PhoneChatsHeader({required this.search, required this.onSupport, required this.onAddFriend});

  final TextEditingController search;
  final VoidCallback onSupport;
  final VoidCallback onAddFriend;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: ColoredBox(
        color: HiveLook.honey,
        child: Stack(
          children: [
            Positioned(left: 0, right: 0, top: top - 10, height: 110, child: const BarBee(phone: true)),
            Padding(
              padding: EdgeInsets.fromLTRB(16, top + 10, 16, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Hex(width: 32, height: 37, color: HiveLook.propolis, child: Icon(Icons.forum_rounded, size: 19, color: HiveLook.honey)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text('HiveChat', maxLines: 1, style: hiveTitle(21, color: HiveLook.propolis, weight: FontWeight.w800)),
                        ),
                      ),
                      HoneyBarButton(tooltip: 'Chat with SkillHive', icon: Icons.support_agent_rounded, onPressed: onSupport),
                      const SizedBox(width: 8),
                      HoneyBarButton(tooltip: 'Add friend', icon: Icons.person_add_alt_outlined, onPressed: onAddFriend, solid: true),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: HiveLook.honeyCream, borderRadius: BorderRadius.circular(22)),
                    child: Row(
                      children: [
                        const Icon(Icons.search_rounded, size: 20, color: HiveLook.honeyCreamText),
                        const SizedBox(width: 8),
                        Expanded(child: _SearchInput(controller: search, fontSize: 14, color: HiveLook.propolis, hint: HiveLook.honeyCreamText)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchInput extends StatelessWidget {
  const _SearchInput({required this.controller, required this.fontSize, required this.color, required this.hint});

  final TextEditingController controller;
  final double fontSize;
  final Color color;
  final Color hint;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey('chat-search'),
      controller: controller,
      textInputAction: TextInputAction.search,
      style: hiveText(fontSize, weight: FontWeight.w400, color: color),
      cursorColor: color,
      decoration: InputDecoration(
        hintText: 'Search chats',
        hintStyle: hiveText(fontSize, weight: FontWeight.w400, color: hint),
        isDense: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
      ),
    );
  }
}

/// The chats: on wide windows a white column with its own title, search and filter; on phones
/// cards under the honey header.
class _ChatList extends ConsumerWidget {
  const _ChatList({
    required this.selectedId,
    required this.search,
    required this.unreadOnly,
    required this.onUnreadOnly,
    required this.onSupport,
    required this.onAddFriend,
  });

  final String? selectedId;
  final TextEditingController search;
  final bool unreadOnly;
  final ValueChanged<bool> onUnreadOnly;
  final VoidCallback onSupport;
  final VoidCallback onAddFriend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final phone = !isWide(context);
    final conversations = ref.watch(conversationsProvider);
    final muted = ref.watch(mutedChatsProvider);
    final all = conversations.value ?? const <Conversation>[];
    final unreadTotal = all.fold<int>(0, (sum, c) => sum + c.unread);
    final q = search.text.trim().toLowerCase();
    final shown = [
      for (final c in all)
        if ((q.isEmpty || c.title.toLowerCase().contains(q)) && (!unreadOnly || c.unread > 0)) c,
    ];

    final filters = _Filters(unreadOnly: unreadOnly, unreadTotal: unreadTotal, phone: phone, onChanged: onUnreadOnly);
    Widget rows(List<Conversation> list) {
      if (list.isEmpty) {
        return all.isEmpty
            ? _NoChats(phone: phone, onAddFriend: onAddFriend)
            : Padding(
                padding: EdgeInsets.symmetric(vertical: phone ? 40 : 30, horizontal: 10),
                child: Column(
                  children: [
                    Icon(Icons.emoji_nature_rounded, size: phone ? 30 : 28, color: HiveLook.honeyDeep),
                    const SizedBox(height: 6),
                    Text('No chats here yet', style: hiveText(13, weight: FontWeight.w400, color: look.muted)),
                  ],
                ),
              );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) SizedBox(height: phone ? 6 : 4),
            _ChatRow(
              key: ValueKey('conversation-${list[i].id}'),
              conversation: list[i],
              selected: list[i].id == selectedId,
              muted: muted.contains(list[i].id),
              phone: phone,
              index: i,
            ),
          ],
        ],
      );
    }

    final body = AsyncView(
      value: conversations,
      onRetry: () => ref.invalidate(conversationsProvider),
      builder: (_) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(conversationsProvider),
        child: ListView(
          padding: phone ? const EdgeInsets.fromLTRB(12, 22, 12, 24) : const EdgeInsets.fromLTRB(10, 0, 10, 16),
          children: [
            if (phone) ...[Entrance(delay: const Duration(milliseconds: 150), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: filters)), const SizedBox(height: 12)],
            rows(shown),
          ],
        ),
      ),
    );
    if (phone) return body;

    return DecoratedBox(
      decoration: BoxDecoration(color: look.card, border: Border(right: BorderSide(color: look.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 40),
          Entrance(
            delay: const Duration(milliseconds: 100),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(header: true, child: Text('HiveChat', maxLines: 1, style: hiveTitle(22, color: look.ink))),
                  ),
                  _SquareButton(tooltip: 'Chat with SkillHive', icon: Icons.support_agent_rounded, onPressed: onSupport, size: 40),
                  const SizedBox(width: 8),
                  _SquareButton(tooltip: 'Add friend', icon: Icons.person_add_alt_outlined, onPressed: onAddFriend, size: 40, solid: true),
                ],
              ),
            ),
          ),
          Entrance(
            delay: const Duration(milliseconds: 150),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: look.softer, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, size: 19, color: look.muted),
                    const SizedBox(width: 8),
                    Expanded(child: _SearchInput(controller: search, fontSize: 13, color: look.ink, hint: look.muted)),
                  ],
                ),
              ),
            ),
          ),
          Entrance(
            delay: const Duration(milliseconds: 200),
            child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: filters),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// All | Unread.
class _Filters extends StatelessWidget {
  const _Filters({required this.unreadOnly, required this.unreadTotal, required this.phone, required this.onChanged});

  final bool unreadOnly;
  final int unreadTotal;
  final bool phone;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, bool selected, bool value) {
      final look = HiveLook.of(context);
      final shape = StadiumBorder(side: selected ? BorderSide.none : BorderSide(color: look.line));
      return Semantics(
        button: true,
        selected: selected,
        child: Material(
          key: ValueKey(value ? 'chat-filter-unread' : 'chat-filter-all'),
          color: selected ? look.selectedFill : look.card,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: () => onChanged(value),
            child: Container(
              height: phone ? 34 : 28,
              padding: EdgeInsets.symmetric(horizontal: phone ? 14 : 12),
              alignment: Alignment.center,
              child: Text(label, style: hiveText(phone ? 13 : 12, weight: FontWeight.w500, color: selected ? look.selectedText : look.inkSoft)),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('All', !unreadOnly, false),
        const SizedBox(width: 6),
        chip(phone && unreadTotal > 0 ? 'Unread · $unreadTotal' : 'Unread', unreadOnly, true),
      ],
    );
  }
}

class _NoChats extends StatelessWidget {
  const _NoChats({required this.phone, required this.onAddFriend});

  final bool phone;
  final VoidCallback onAddFriend;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: phone ? 40 : 30, horizontal: 16),
      child: Column(
        children: [
          Icon(Icons.emoji_nature_rounded, size: 30, color: HiveLook.honeyDeep),
          const SizedBox(height: 8),
          Text('No chats yet', style: hiveText(15, weight: FontWeight.w600, color: look.ink)),
          const SizedBox(height: 4),
          Text(
            'Message a tutor from their session page, or add a friend.',
            textAlign: TextAlign.center,
            style: hiveText(13, weight: FontWeight.w400, color: look.muted),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: onAddFriend, icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('Add friend')),
        ],
      ),
    );
  }
}

/// One chat: their hexagon (green dot when online), name, when, the last message and a honey
/// hexagon with the unread count.
class _ChatRow extends ConsumerWidget {
  const _ChatRow({super.key, required this.conversation, required this.selected, required this.muted, required this.phone, required this.index});

  final Conversation conversation;
  final bool selected;
  final bool muted;
  final bool phone;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final me = ref.watch(meProvider);
    final c = conversation;
    final last = c.lastMessage;
    final mine = last != null && last.senderId == me?.id;
    final unread = c.unread > 0;
    final preview = last == null ? 'Say hi!' : '${mine ? 'You: ' : ''}${last.kind == 'session_request' ? 'Session request' : last.preview}';
    final radius = BorderRadius.circular(phone ? 20 : 16);

    final content = Padding(
      padding: EdgeInsets.all(phone ? 12 : 10),
      child: Row(
        children: [
          _ChatFace(conversation: c, width: phone ? 50 : 44, online: c.online),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        c.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hiveText(phone ? 15 : 14, weight: FontWeight.w700, color: look.ink),
                      ),
                    ),
                    if (muted) ...[Icon(Icons.notifications_off_outlined, size: 13, color: look.muted), const SizedBox(width: 4)],
                    if (last?.at != null) Text(HiveFormat.ago(last!.at), style: hiveText(11, weight: FontWeight.w400, color: look.muted)),
                  ],
                ),
                SizedBox(height: phone ? 4 : 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hiveText(13, weight: FontWeight.w400, color: unread ? look.ink : look.muted),
                      ),
                    ),
                    if (unread) ...[
                      const SizedBox(width: 8),
                      Entrance(pop: true, delay: const Duration(milliseconds: 600), child: _HoneyCount(c.unread, width: phone ? 22 : 20, muted: muted)),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final row = Semantics(
      button: true,
      selected: selected,
      label: [c.title, if (c.online) 'online', if (unread) '${c.unread} unread', if (muted) 'muted', preview].join(', '),
      excludeSemantics: true,
      child: Material(
        color: phone ? look.card : (selected ? look.soft : Colors.transparent),
        shape: RoundedRectangleBorder(borderRadius: radius, side: phone ? BorderSide(color: look.line) : BorderSide.none),
        child: InkWell(
          borderRadius: radius,
          hoverColor: look.softer,
          highlightColor: look.softer,
          splashColor: HiveLook.honey.withValues(alpha: 0.16),
          onTap: () => context.go('/chat/${c.id}'),
          child: content,
        ),
      ),
    );
    return phone
        ? Entrance(delay: Duration(milliseconds: 200 + index * 60), child: row)
        : Entrance(slide: true, delay: const Duration(milliseconds: 200), child: row);
  }
}

/// The unread count on a small honey hexagon (greyed while the chat is muted).
class _HoneyCount extends StatelessWidget {
  const _HoneyCount(this.count, {required this.width, this.muted = false});

  final int count;
  final double width;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Hex(
      width: width,
      height: width * 1.15,
      color: muted ? look.softBorder : HiveLook.honey,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: hiveText(count > 9 ? 9.5 : 11, weight: FontWeight.w700, color: muted ? look.inkSoft : HiveLook.propolis, height: 1),
      ),
    );
  }
}

/// Who a chat is with: their hexagon face, or the honey Support hexagon.
class _ChatFace extends StatelessWidget {
  const _ChatFace({required this.conversation, required this.width, this.online = false});

  final Conversation conversation;
  final double width;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final p = conversation.withPerson;
    if (p != null) {
      return HexFace(id: p.id, initials: p.initials, name: p.fullName, avatarUrl: p.avatarUrl, width: width, online: online);
    }
    return _SupportFace(width: width);
  }
}

class _SupportFace extends StatelessWidget {
  const _SupportFace({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'SkillHive Support',
      image: true,
      child: Hex(
        width: width,
        height: width * 1.15,
        color: HiveLook.honey,
        child: Icon(Icons.support_agent_rounded, size: width * 0.48, color: HiveLook.propolis),
      ),
    );
  }
}

/// A 40 px rounded square: a soft tint, or propolis with a honey icon ([solid]).
class _SquareButton extends StatelessWidget {
  const _SquareButton({required this.tooltip, required this.icon, required this.onPressed, required this.size, this.solid = false});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: solid ? HiveLook.propolis : look.softer,
        foregroundColor: solid ? HiveLook.honeyBright : look.inkSoft,
        hoverColor: solid ? const Color(0xFF43321A) : look.soft,
        fixedSize: Size(size, size),
        minimumSize: Size(size, size),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icon, size: 21),
    );
  }
}

/// Wide windows before a chat is picked.
class _PickAChat extends StatelessWidget {
  const _PickAChat();

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Stack(
      children: [
        _comb(look),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Hex(width: 64, height: 73, color: HiveLook.honey, child: Icon(Icons.forum_outlined, size: 30, color: HiveLook.propolis)),
                const SizedBox(height: 14),
                Text('Pick a chat', style: hiveTitle(20, color: look.ink)),
                const SizedBox(height: 6),
                Text('Or start one with a tutor or a friend.', style: hiveText(14, weight: FontWeight.w400, color: look.muted)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// A chat

/// One conversation: messages by day (older ones load on scroll up), typing, read ticks,
/// session-request cards, and the composer. Its details sit beside it on wide windows.
class ThreadView extends ConsumerStatefulWidget {
  const ThreadView({super.key, required this.conversationId});

  final String conversationId;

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

  /// Bubbles rise in as the chat opens and as messages arrive, not when scrolled back to.
  final _openedAt = DateTime.now();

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

  String _newClientId() => '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty) return;
    final clientId = _newClientId();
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

  /// Sends a session-request card (to a tutor).
  Future<void> _request() async {
    final request = await showDialog<(String, String)>(context: context, builder: (_) => const SessionRequestDialog());
    if (request == null || !mounted) return;
    try {
      final res = await ref
          .read(apiProvider)
          .post(
            '/conversations/$_id/messages',
            body: {
              'clientId': 'req-${_newClientId()}',
              'sessionRequest': {'topic': request.$1, if (request.$2.isNotEmpty) 'preferredTime': request.$2},
            },
          );
      if (mounted) setState(() => _upsert(ChatMessage.fromJson(res.obj('message'))));
      ref.invalidate(conversationsProvider);
    } catch (e) {
      if (mounted) showError(context, e);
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

  void _openDetails(Conversation c, {required bool sheet}) {
    final look = HiveLook.of(context);
    final messages = List<ChatMessage>.of(_messages);
    final details = _ChatDetails(conversation: c, messages: messages, phone: sheet, onRequest: _canRequest(c) ? _request : null);
    if (sheet) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: look.card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 40, height: 5, decoration: BoxDecoration(color: look.softBorder, borderRadius: BorderRadius.circular(3))),
                const SizedBox(height: 16),
                details,
              ],
            ),
          ),
        ),
      );
    } else {
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: look.card,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 28, 20, 20), child: details),
          ),
        ),
      );
    }
  }

  bool _canRequest(Conversation? c) {
    final other = c?.withPerson;
    return c != null && !c.support && other != null && other.isTutor && other.id != ref.read(meProvider)?.id;
  }

  /// A tutor chatting with a learner opens a time for them in Your hive.
  VoidCallback? _openTimeFor(Conversation? c) {
    final other = c?.withPerson;
    if (c == null || c.support || other == null || other.isTutor) return null;
    if (ref.read(meProvider)?.isTutor != true) return null;
    return () => context.go('/hive');
  }

  /// Schedule: a tutor's open times (you, a learner), or Your hive (you, their tutor).
  VoidCallback? _schedule(Conversation? c) {
    final other = c?.withPerson;
    if (c == null || c.support || other == null) return null;
    if (other.isTutor) return () => context.push('/tutor/${other.id}');
    if (ref.read(meProvider)?.isTutor == true) return () => context.go('/hive');
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final phone = !isWide(context);
    final me = ref.watch(meProvider);
    final conversation = (ref.watch(conversationsProvider).value ?? const <Conversation>[]).where((c) => c.id == _id).firstOrNull;
    final typing = _otherTypingUntil != null && _otherTypingUntil!.isAfter(DateTime.now());
    final items = [
      ..._messages,
      for (final e in _pending.entries)
        ChatMessage(id: 'pending-${e.key}', conversationId: _id, senderId: me?.id ?? '', fromSupport: false, kind: 'text', body: e.value, clientId: e.key, readBy: const [], createdAt: null),
    ];
    final other = conversation?.withPerson;
    final otherName = conversation?.title ?? 'Chat';

    Widget face(double width) => conversation == null
        ? Hex(width: width, height: width * 1.15, color: look.soft)
        : _ChatFace(conversation: conversation, width: width);

    final status = conversation == null
        ? ''
        : typing
        ? 'typing…'
        : conversation.support
        ? 'Ask us anything about SkillHive'
        : conversation.online
        ? 'Online now'
        : 'Offline';

    Widget thread({required bool detailsInline}) {
      final detailsOpen = ref.watch(chatDetailsOpenProvider);
      final header = _ThreadHeader(
        phone: phone,
        face: face(phone ? 40 : 44),
        name: otherName,
        status: status,
        dot: typing || conversation?.online == true ? _onlineGreen : _offlineDot,
        onSchedule: _schedule(conversation),
        detailsOpen: detailsInline && detailsOpen,
        onDetails: conversation == null
            ? null
            : () {
                if (detailsInline) {
                  ref.read(chatDetailsOpenProvider.notifier).toggle();
                } else {
                  _openDetails(conversation, sheet: phone);
                }
              },
      );
      final Widget body;
      if (_loading) {
        body = const Center(child: CircularProgressIndicator());
      } else if (_error != null) {
        body = ErrorView(error: _error!, onRetry: _load);
      } else if (items.isEmpty) {
        body = _SayHi(name: other == null ? null : _firstName(other.fullName));
      } else {
        body = LayoutBuilder(
          builder: (context, box) {
            final entries = _byDay(items);
            final gap = phone ? 12.0 : 14.0;
            return ListView.builder(
              controller: _scroll,
              reverse: true,
              padding: phone ? const EdgeInsets.fromLTRB(14, 12, 14, 12) : const EdgeInsets.fromLTRB(24, 8, 24, 20),
              itemCount: entries.length,
              itemBuilder: (context, i) {
                final entry = entries[entries.length - 1 - i];
                if (entry is DateTime) {
                  return Padding(padding: EdgeInsets.only(bottom: gap, top: 4), child: _DayDivider(day: entry, phone: phone));
                }
                final m = entry as ChatMessage;
                final mine = m.senderId == me?.id && !m.fromSupport;
                final fresh = DateTime.now().difference(_openedAt) < const Duration(milliseconds: 800) || m.createdAt == null || m.createdAt!.isAfter(_openedAt);
                final row = _MessageRow(
                  message: m,
                  mine: mine,
                  phone: phone,
                  width: box.maxWidth - (phone ? 28 : 48),
                  face: m.fromSupport ? const _SupportFace(width: 30) : face(phone ? 26 : 30),
                  sending: m.id.startsWith('pending-'),
                  otherName: _firstName(otherName),
                  canRespond: !mine && m.kind == 'session_request' && m.sessionRequest?['status'] == 'pending',
                  onRespond: (action) => _respond(m, action),
                );
                return Padding(
                  key: ValueKey('message-${m.clientId.isEmpty ? m.id : m.clientId}'),
                  padding: EdgeInsets.only(bottom: gap),
                  child: fresh ? _BubbleIn(child: row) : row,
                );
              },
            );
          },
        );
      }
      return Stack(
        children: [
          _comb(look),
          Column(
            children: [
              header,
              Expanded(child: body),
              _Composer(
                controller: _input,
                phone: phone,
                placeholder: other == null ? 'Message' : 'Message ${_firstName(other.fullName)}…',
                onSend: _send,
                onTyping: _onTyping,
                onRequest: _canRequest(conversation) ? _request : _openTimeFor(conversation),
                requestTooltip: _canRequest(conversation) ? 'Send a session request' : 'Open a time for them in Your hive',
              ),
            ],
          ),
        ],
      );
    }

    if (phone) return Scaffold(backgroundColor: look.page, body: thread(detailsInline: false));
    return LayoutBuilder(
      builder: (context, box) {
        // The details column only when the chat keeps 480 px beside it.
        final inline = box.maxWidth >= 300 + 480;
        final open = ref.watch(chatDetailsOpenProvider);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: thread(detailsInline: inline)),
            if (inline && open && conversation != null)
              Container(
                width: 300,
                decoration: BoxDecoration(color: look.card, border: Border(left: BorderSide(color: look.line))),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
                  child: Entrance(
                    delay: const Duration(milliseconds: 200),
                    child: _ChatDetails(conversation: conversation, messages: _messages, phone: false, onRequest: _canRequest(conversation) ? _request : null),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Messages with the day (a Manila date) before each new day's first.
  static List<Object> _byDay(List<ChatMessage> items) {
    final entries = <Object>[];
    DateTime? last;
    for (final m in items) {
      final at = HiveFormat.manila(m.createdAt ?? DateTime.now());
      final day = DateTime.utc(at.year, at.month, at.day);
      if (day != last) entries.add(day);
      last = day;
      entries.add(m);
    }
    return entries;
  }
}

/// The bubble rises in (the design's bubbleIn).
class _BubbleIn extends StatelessWidget {
  const _BubbleIn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - t)),
          child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
        ),
      ),
    );
  }
}

/// Who the chat is with, their status, Schedule and the details (i).
class _ThreadHeader extends StatelessWidget {
  const _ThreadHeader({
    required this.phone,
    required this.face,
    required this.name,
    required this.status,
    required this.dot,
    required this.onSchedule,
    required this.detailsOpen,
    required this.onDetails,
  });

  final bool phone;
  final Widget face;
  final String name;
  final String status;
  final Color dot;
  final VoidCallback? onSchedule;
  final bool detailsOpen;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final who = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: hiveText(phone ? 16 : 18, weight: FontWeight.w700, color: look.ink)),
          if (status.isNotEmpty)
            Row(
              children: [
                Container(width: phone ? 7 : 8, height: phone ? 7 : 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                SizedBox(width: phone ? 5 : 6),
                Flexible(
                  child: Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hiveText(phone ? 11 : 12, weight: FontWeight.w400, color: status == 'typing…' ? look.green : look.muted),
                  ),
                ),
              ],
            ),
        ],
      ),
    );

    Widget square(String tooltip, IconData icon, VoidCallback? onTap, {bool on = false}) {
      final side = phone ? 44.0 : 40.0;
      return IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: on ? look.soft : look.card,
          foregroundColor: look.ink,
          hoverColor: look.soft,
          fixedSize: Size(side, side),
          minimumSize: Size(side, side),
          padding: EdgeInsets.zero,
          side: BorderSide(color: look.line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(phone ? 14 : 12)),
        ),
        icon: Icon(icon, size: phone ? 21 : 20),
      );
    }

    if (phone) {
      final top = MediaQuery.paddingOf(context).top;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: look.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Container(
          padding: EdgeInsets.fromLTRB(12, top + 6, 12, 10),
          decoration: BoxDecoration(color: look.page.withValues(alpha: 0.96), border: Border(bottom: BorderSide(color: look.line))),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => context.go('/chat'),
                style: IconButton.styleFrom(
                  foregroundColor: look.ink,
                  fixedSize: const Size(44, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 24),
              ),
              const SizedBox(width: 10),
              face,
              const SizedBox(width: 10),
              who,
              if (onSchedule != null) ...[square('Schedule a session', Icons.event_available_outlined, onSchedule), const SizedBox(width: 10)],
              square('Details', Icons.info_outline_rounded, onDetails),
            ],
          ),
        ),
      );
    }

    return Entrance(
      delay: const Duration(milliseconds: 150),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [look.page, look.page, look.page.withValues(alpha: 0)],
            stops: const [0, 0.7, 1],
          ),
        ),
        child: Row(
          children: [
            face,
            const SizedBox(width: 12),
            who,
            if (onSchedule != null) ...[
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: onSchedule,
                style: OutlinedButton.styleFrom(
                  backgroundColor: look.card,
                  foregroundColor: look.ink,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: BorderSide(color: look.line),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: hiveText(13, weight: FontWeight.w600),
                ),
                icon: const Icon(Icons.event_available_outlined, size: 19),
                label: const Text('Schedule'),
              ),
            ],
            const SizedBox(width: 12),
            square(detailsOpen ? 'Hide details' : 'Details', Icons.info_outline_rounded, onDetails, on: detailsOpen),
          ],
        ),
      ),
    );
  }
}

/// "— ⬡ YESTERDAY ⬡ —".
class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.day, required this.phone});

  /// The day on Manila's calendar.
  final DateTime day;
  final bool phone;

  String _label() {
    final now = HiveFormat.manila(DateTime.now());
    final today = DateTime.utc(now.year, now.month, now.day);
    final days = today.difference(day).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (day.year == today.year) return DateFormat('EEE, MMM d', 'en_US').format(day);
    return DateFormat('MMM d, y', 'en_US').format(day);
  }

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final line = Container(width: phone ? 30 : 40, height: 1, color: look.dark ? look.softBorder : const Color(0xFFEADBBE));
    const dot = Hex(width: 8, height: 9, color: HiveLook.honey);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        line,
        const SizedBox(width: 8),
        dot,
        const SizedBox(width: 8),
        Text(_label().toUpperCase(), style: hiveText(11, weight: FontWeight.w700, color: look.muted).copyWith(letterSpacing: 0.44)),
        const SizedBox(width: 8),
        dot,
        const SizedBox(width: 8),
        line,
      ],
    );
  }
}

class _SayHi extends StatelessWidget {
  const _SayHi({this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Hex(width: 56, height: 64, color: HiveLook.honey, child: Icon(Icons.waving_hand_rounded, size: 26, color: HiveLook.propolis)),
            const SizedBox(height: 12),
            Text('Say hi!', style: hiveTitle(18, color: look.ink)),
            const SizedBox(height: 4),
            Text(
              name == null ? 'Ask about a session, or just say hello.' : 'Ask $name about a session, or just say hello.',
              textAlign: TextAlign.center,
              style: hiveText(13, weight: FontWeight.w400, color: look.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// One message: theirs on white with their hexagon, yours on honey with read ticks, or a
/// session-request card.
class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.mine,
    required this.phone,
    required this.width,
    required this.face,
    required this.sending,
    required this.otherName,
    required this.canRespond,
    required this.onRespond,
  });

  final ChatMessage message;
  final bool mine;
  final bool phone;

  /// The width the messages have.
  final double width;
  final Widget face;
  final bool sending;
  final String otherName;
  final bool canRespond;
  final void Function(String action) onRespond;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final m = message;
    final timeStyle = hiveText(phone ? 10 : 11, weight: FontWeight.w400, color: look.muted);
    if (m.kind == 'system') {
      return Center(child: Text(m.body, textAlign: TextAlign.center, style: hiveText(12, weight: FontWeight.w400, color: look.muted)));
    }
    final time = Text(sending ? 'Sending…' : HiveFormat.time(m.createdAt), style: timeStyle);
    final request = m.kind == 'session_request' ? m.sessionRequest : null;

    if (mine) {
      final read = m.readBy.isNotEmpty;
      final tick = Semantics(
        label: sending ? 'Sending' : (read ? 'Seen' : 'Sent'),
        child: Icon(
          sending ? Icons.schedule_rounded : Icons.done_all_rounded,
          size: phone ? 14 : 15,
          color: read ? look.green : (look.dark ? look.muted : _requestMuted),
        ),
      );
      final Widget bubble = request != null
          ? _RequestCard(request: request, mine: true, phone: phone, otherName: otherName, canRespond: false, onRespond: onRespond)
          : Container(
              padding: phone ? const EdgeInsets.symmetric(horizontal: 13, vertical: 10) : const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: HiveLook.honey,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(4),
                ),
                boxShadow: [BoxShadow(color: HiveLook.honeyDeep.withValues(alpha: 0.2), blurRadius: 12, offset: const Offset(0, 4))],
              ),
              child: Text(m.body, style: hiveText(14, weight: FontWeight.w400, color: HiveLook.propolis, height: phone ? 1.45 : 1.5)),
            );
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width * (phone ? 0.8 : 0.62)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              bubble,
              SizedBox(height: phone ? 3 : 4),
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [time, const SizedBox(width: 3), tick]),
              ),
            ],
          ),
        ),
      );
    }

    final Widget bubble = request != null
        ? _RequestCard(request: request, mine: false, phone: phone, otherName: otherName, canRespond: canRespond, onRespond: onRespond)
        : Container(
            padding: phone ? const EdgeInsets.symmetric(horizontal: 13, vertical: 10) : const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: look.card,
              border: Border.all(color: look.line),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(18),
              ),
              boxShadow: phone ? null : [BoxShadow(color: const Color(0xFF8A5A10).withValues(alpha: 0.05), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: Text(m.body, style: hiveText(14, weight: FontWeight.w400, color: look.ink, height: phone ? 1.45 : 1.5)),
          );
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: request != null ? width : width * (phone ? 0.84 : 0.68)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            face,
            SizedBox(width: phone ? 8 : 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bubble,
                  SizedBox(height: phone ? 3 : 4),
                  Padding(padding: const EdgeInsets.only(left: 4), child: time),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A session request: a dark card with the topic and the time asked for; the tutor's Accept and
/// Decline, or how it was answered.
class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.mine,
    required this.phone,
    required this.otherName,
    required this.canRespond,
    required this.onRespond,
  });

  final Map<String, Object?> request;

  /// You sent it (to a tutor).
  final bool mine;
  final bool phone;
  final String otherName;
  final bool canRespond;
  final void Function(String action) onRespond;

  @override
  Widget build(BuildContext context) {
    final topic = '${request['topic'] ?? ''}';
    final when = request['preferredTime'] as String?;
    final status = request['status'] as String? ?? 'pending';
    final small = phone ? 12.0 : 13.0;

    Widget line(IconData icon, String text) => Row(
      children: [
        Icon(icon, size: phone ? 16 : 17, color: HiveLook.honeyBright),
        SizedBox(width: phone ? 7 : 8),
        Expanded(child: Text(text, style: hiveText(small, weight: FontWeight.w400, color: _requestText))),
      ],
    );

    Widget strip(IconData icon, String text, {required Color bg, required Color fg, bool filled = false}) => Entrance(
      pop: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Icon(icon, size: phone ? 18 : 19, color: fg),
            SizedBox(width: phone ? 7 : 8),
            Expanded(child: Text(text, style: hiveText(small, weight: FontWeight.w500, color: fg))),
          ],
        ),
      ),
    );

    final Widget answer;
    if (status == 'pending' && canRespond) {
      final height = phone ? 44.0 : 42.0;
      answer = Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('request-accept'),
              onPressed: () => onRespond('accept'),
              style: FilledButton.styleFrom(
                backgroundColor: HiveLook.honey,
                foregroundColor: HiveLook.propolis,
                minimumSize: Size(0, height),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                textStyle: hiveText(13, weight: FontWeight.w700),
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Accept'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('request-decline'),
              onPressed: () => onRespond('decline'),
              style: OutlinedButton.styleFrom(
                foregroundColor: HiveLook.honeyBright,
                minimumSize: Size(0, height),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                side: BorderSide(color: HiveLook.honeyBright.withValues(alpha: 0.3)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                textStyle: hiveText(13, weight: FontWeight.w600),
              ),
              child: const Text('Decline'),
            ),
          ),
        ],
      );
    } else if (status == 'accepted') {
      answer = strip(
        Icons.check_circle_rounded,
        mine ? 'Accepted · $otherName will open a time' : 'Accepted · open a time in Your hive',
        bg: _onlineGreen.withValues(alpha: 0.2),
        fg: _acceptedText,
      );
    } else if (status == 'declined') {
      answer = strip(Icons.block_rounded, mine ? '$otherName declined this request' : 'You declined this request', bg: Colors.white.withValues(alpha: 0.06), fg: _requestMuted);
    } else {
      answer = strip(Icons.hourglass_top_rounded, mine ? 'Waiting for $otherName to answer' : 'Waiting for an answer', bg: Colors.white.withValues(alpha: 0.06), fg: _requestMuted);
    }

    final tail = const Radius.circular(4);
    const round = Radius.circular(20);
    return Semantics(
      container: true,
      label: 'Session request: $topic',
      child: Container(
        width: phone ? null : 320,
        constraints: phone ? const BoxConstraints(maxWidth: 290) : null,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: HiveLook.propolis,
          borderRadius: BorderRadius.only(topLeft: round, topRight: round, bottomLeft: mine ? round : tail, bottomRight: mine ? tail : round),
          boxShadow: [BoxShadow(color: HiveLook.propolis.withValues(alpha: 0.15), blurRadius: 20, offset: const Offset(0, 8))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                if (!phone) const Positioned.fill(child: HexPattern(opacity: 0.14)),
                Padding(
                  padding: phone ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12) : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Hex(
                        width: phone ? 34 : 36,
                        height: phone ? 39 : 41,
                        color: HiveLook.honey,
                        child: Icon(Icons.calendar_month_outlined, size: phone ? 18 : 19, color: HiveLook.propolis),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('SESSION REQUEST', style: hiveText(phone ? 10 : 11, weight: FontWeight.w700, color: HiveLook.honeyBright).copyWith(letterSpacing: 0.66)),
                            const SizedBox(height: 2),
                            Text(topic, style: hiveText(phone ? 14 : 15, weight: FontWeight.w700, color: Colors.white)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              color: _requestBody,
              padding: phone ? const EdgeInsets.fromLTRB(14, 10, 14, 12) : const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line(Icons.schedule_rounded, when == null || when.isEmpty ? 'Any time' : when),
                  SizedBox(height: phone ? 5 : 6),
                  line(Icons.person_outline_rounded, '1 learner'),
                  SizedBox(height: phone ? 10 : 12),
                  answer,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The message box: Session (a request card, to tutors), the text, and the honey hexagon Send.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.phone,
    required this.placeholder,
    required this.onSend,
    required this.onTyping,
    required this.onRequest,
    required this.requestTooltip,
  });

  final TextEditingController controller;
  final bool phone;
  final String placeholder;
  final VoidCallback onSend;
  final ValueChanged<String> onTyping;

  /// Session: a request card (to a tutor), or Your hive (a tutor, to open a time for a learner).
  final VoidCallback? onRequest;
  final String requestTooltip;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final request = onRequest == null
        ? null
        : Tooltip(
            message: requestTooltip,
            child: Material(
              color: look.soft,
              borderRadius: BorderRadius.circular(phone ? 14 : 12),
              child: InkWell(
                key: const ValueKey('chat-request'),
                borderRadius: BorderRadius.circular(phone ? 14 : 12),
                onTap: onRequest,
                child: SizedBox(
                  height: phone ? 40 : 36,
                  width: phone ? 40 : null,
                  child: phone
                      ? Icon(Icons.event_outlined, size: 20, color: _honeyInk(look))
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.event_outlined, size: 17, color: _honeyInk(look)),
                              const SizedBox(width: 5),
                              Text('Session', style: hiveText(12, weight: FontWeight.w600, color: _honeyInk(look))),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          );

    final field = CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter): onSend},
      child: TextField(
        key: const ValueKey('chat-input'),
        controller: controller,
        minLines: 1,
        maxLines: 5,
        maxLength: 2000,
        onChanged: onTyping,
        textInputAction: TextInputAction.send,
        onSubmitted: (_) => onSend(),
        style: hiveText(phone ? 15 : 14, weight: FontWeight.w400, color: look.ink),
        decoration: InputDecoration(
          hintText: placeholder,
          hintStyle: hiveText(phone ? 15 : 14, weight: FontWeight.w400, color: look.muted),
          counterText: '',
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: phone ? 4 : 6, vertical: 10),
        ),
      ),
    );

    final send = ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final ready = value.text.trim().isNotEmpty;
        return Tooltip(
          message: 'Send',
          child: Semantics(
            button: true,
            label: 'Send',
            excludeSemantics: true,
            child: InkResponse(
              key: const ValueKey('chat-send'),
              onTap: onSend,
              radius: phone ? 26 : 28,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: ready ? HiveLook.honey : look.softBorder),
                duration: const Duration(milliseconds: 200),
                builder: (context, color, _) => Hex(
                  width: phone ? 44 : 48,
                  height: phone ? 50 : 54,
                  color: color,
                  child: Icon(Icons.send_rounded, size: phone ? 20 : 21, color: look.dark && !ready ? look.inkSoft : HiveLook.propolis),
                ),
              ),
            ),
          ),
        );
      },
    );

    final box = Container(
      padding: phone ? const EdgeInsets.fromLTRB(6, 5, 5, 5) : const EdgeInsets.fromLTRB(8, 6, 6, 6),
      decoration: BoxDecoration(
        color: look.card,
        border: Border.all(color: look.line),
        borderRadius: BorderRadius.circular(phone ? 22 : 20),
        boxShadow: [BoxShadow(color: const Color(0xFF8A5A10).withValues(alpha: look.dark ? 0.2 : 0.08), blurRadius: 20, offset: const Offset(0, 6))],
      ),
      child: Row(
        children: [
          if (request != null) ...[request, SizedBox(width: phone ? 6 : 8)],
          Expanded(child: field),
          SizedBox(width: phone ? 6 : 8),
          send,
        ],
      ),
    );

    return Container(
      padding: phone ? const EdgeInsets.fromLTRB(12, 8, 12, 0) : const EdgeInsets.fromLTRB(24, 12, 24, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [look.page.withValues(alpha: 0), look.page, look.page],
          stops: const [0, 0.35, 1],
        ),
      ),
      child: phone ? SafeArea(top: false, minimum: const EdgeInsets.only(bottom: 12), child: box) : box,
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Details

/// Who the chat is with (their bee type and level), Profile and Mute, and the sessions you have
/// had or asked for together. Beside a wide chat, or in a sheet on phones.
class _ChatDetails extends ConsumerWidget {
  const _ChatDetails({required this.conversation, required this.messages, required this.phone, required this.onRequest});

  final Conversation conversation;
  final List<ChatMessage> messages;
  final bool phone;

  /// Sends a session request; null when they aren't a tutor.
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = HiveLook.of(context);
    final me = ref.watch(meProvider);
    final c = conversation;
    final other = c.withPerson;
    final muted = ref.watch(mutedChatsProvider).contains(c.id);
    final role = other == null
        ? 'Ask us anything about SkillHive'
        : [if (other.schoolLine.isNotEmpty) other.schoolLine, other.isTutor ? 'Tutor' : 'Learner'].join(' · ');

    // The face, in a honey ring.
    final ring = phone ? 64.0 : 84.0;
    final faceWidth = phone ? 57.0 : 76.0;
    final avatar = Hex(
      width: ring,
      height: ring * 96 / 84,
      color: HiveLook.honey,
      child: other == null
          ? Icon(Icons.support_agent_rounded, size: ring * 0.42, color: HiveLook.propolis)
          : HexFace(id: other.id, initials: other.initials, name: other.fullName, avatarUrl: other.avatarUrl, width: faceWidth),
    );
    final chips = other == null
        ? null
        : Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: phone ? WrapAlignment.start : WrapAlignment.center,
            children: [
              _Chip(icon: Icons.emoji_nature_rounded, label: beeName(other).replaceFirst(' Bee', ''), bg: look.soft, fg: _honeyInk(look)),
              _Chip(label: 'Lv ${other.level}', bg: look.softer, fg: look.inkSoft),
            ],
          );
    final name = Text(c.title, textAlign: phone ? TextAlign.start : TextAlign.center, style: hiveTitle(phone ? 18 : 17, color: look.ink));
    final roleText = Text(role, textAlign: phone ? TextAlign.start : TextAlign.center, style: hiveText(12, weight: FontWeight.w400, color: look.muted));

    final who = phone
        ? Row(
            children: [
              avatar,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, const SizedBox(height: 4), roleText, if (chips != null) ...[const SizedBox(height: 6), chips]],
                ),
              ),
            ],
          )
        : Column(
            children: [
              avatar,
              const SizedBox(height: 12),
              name,
              const SizedBox(height: 4),
              roleText,
              if (chips != null) ...[const SizedBox(height: 8), chips],
            ],
          );

    final buttons = Row(
      children: [
        if (other != null && other.isTutor && other.id != me?.id) ...[
          Expanded(child: _DetailsButton(icon: Icons.person_outline_rounded, label: 'Profile', phone: phone, onTap: () => context.push('/tutor/${other.id}'))),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: _DetailsButton(
            key: const ValueKey('chat-mute'),
            icon: muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
            label: muted ? 'Unmute' : 'Mute',
            phone: phone,
            onTap: () => ref.read(mutedChatsProvider.notifier).toggle(c.id),
          ),
        ),
      ],
    );

    final together = other == null ? const <_Together>[] : _together(ref, other, me);
    final VoidCallback? invite = onRequest ?? (me?.isTutor == true && other != null && !other.isTutor ? () => context.go('/hive') : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        who,
        SizedBox(height: phone ? 16 : 20),
        buttons,
        if (other != null) ...[
          SizedBox(height: phone ? 16 : 20),
          Text('Sessions together', style: hiveText(phone ? 14 : 13, weight: FontWeight.w700, color: look.ink)),
          SizedBox(height: phone ? 8 : 10),
          if (together.isEmpty)
            CustomPaint(
              painter: _DashedBox(color: look.softBorder, radius: 14),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text('No sessions together yet', textAlign: TextAlign.center, style: hiveText(12, weight: FontWeight.w400, color: look.muted)),
                    if (invite != null) ...[
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: invite,
                        style: FilledButton.styleFrom(
                          backgroundColor: HiveLook.honey,
                          foregroundColor: HiveLook.propolis,
                          minimumSize: Size(0, phone ? 40 : 36),
                          padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(phone ? 12 : 10)),
                          textStyle: hiveText(phone ? 13 : 12),
                        ),
                        child: const Text('Invite to a session'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            for (var i = 0; i < together.length; i++) ...[if (i > 0) const SizedBox(height: 8), _TogetherTile(item: together[i], phone: phone)],
        ],
      ],
    );
  }

  /// Your bookings of their sessions (when they tutor) and the requests in this chat.
  List<_Together> _together(WidgetRef ref, Person other, Me? me) {
    final look = HiveLook.light;
    final items = <_Together>[];
    if (other.isTutor && other.id != me?.id) {
      final bookings = [
        ...?ref.watch(bookingsProvider('past')).value?.items,
        ...?ref.watch(bookingsProvider('upcoming')).value?.items,
      ].where((b) => b.tutor?.id == other.id).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      final day = DateFormat('MMM d', 'en_US');
      final when = DateFormat('EEE, MMM d · h:mm a', 'en_US');
      for (final b in bookings) {
        final at = HiveFormat.manila(b.startsAt);
        items.add(switch (b.status) {
          'completed' => _Together(
            Icons.check_rounded,
            const Color(0xFFD7F0E3),
            b.sessionTitle,
            ['Completed', day.format(at), if (b.paidHoney > 0) '${HiveFormat.count(b.paidHoney)} honey'].join(' · '),
          ),
          'confirmed' => _Together(Icons.event_available_outlined, HiveLook.honey, b.sessionTitle, 'Booked · ${when.format(at)}'),
          'declined' => _Together(Icons.block_rounded, look.softBorder, b.sessionTitle, 'Declined · ${day.format(at)}'),
          _ => _Together(Icons.block_rounded, look.softBorder, b.sessionTitle, 'Cancelled · ${day.format(at)}'),
        });
      }
    }
    for (final m in messages) {
      final r = m.sessionRequest;
      if (m.kind != 'session_request' || r == null) continue;
      final topic = '${r['topic'] ?? ''}';
      final time = (r['preferredTime'] as String?)?.trim();
      final asked = time == null || time.isEmpty ? 'any time' : time;
      items.add(switch (r['status']) {
        'accepted' => _Together(Icons.event_available_outlined, HiveLook.honey, topic, 'Accepted · $asked'),
        'declined' => _Together(Icons.block_rounded, look.softBorder, topic, 'Declined'),
        _ => _Together(Icons.hourglass_top_rounded, look.tile, topic, 'Requested · $asked'),
      });
    }
    return items;
  }
}

class _Together {
  const _Together(this.icon, this.tint, this.title, this.meta);
  final IconData icon;

  /// The hexagon's colour (as the light design has it).
  final Color tint;
  final String title;
  final String meta;
}

class _TogetherTile extends StatelessWidget {
  const _TogetherTile({required this.item, required this.phone});

  final _Together item;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final honey = item.tint == HiveLook.honey;
    final tint = look.dark && !honey ? Color.alphaBlend(item.tint.withValues(alpha: 0.25), look.card) : item.tint;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: look.page, border: Border.all(color: look.line), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Hex(
            width: phone ? 32 : 30,
            height: phone ? 37 : 34,
            color: tint,
            child: Icon(item.icon, size: phone ? 17 : 16, color: honey || !look.dark ? HiveLook.propolis : look.ink),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: hiveText(13, weight: FontWeight.w600, color: look.ink)),
                Text(item.meta, style: hiveText(11, weight: FontWeight.w400, color: look.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({this.icon, required this.label, required this.bg, required this.fg});

  final IconData? icon;
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
          Text(label, style: hiveText(11, weight: FontWeight.w700, color: fg)),
        ],
      ),
    );
  }
}

class _DetailsButton extends StatelessWidget {
  const _DetailsButton({super.key, required this.icon, required this.label, required this.phone, required this.onTap});

  final IconData icon;
  final String label;
  final bool phone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: look.card,
        foregroundColor: look.ink,
        minimumSize: Size(0, phone ? 46 : 40),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: BorderSide(color: look.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(phone ? 14 : 12)),
        textStyle: hiveText(phone ? 13 : 12, weight: FontWeight.w600),
      ),
      icon: Icon(icon, size: phone ? 18 : 17),
      label: Text(label),
    );
  }
}

/// A dashed rounded border (the empty "Sessions together").
class _DashedBox extends CustomPainter {
  const _DashedBox({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), Radius.circular(radius)));
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(metric.extractPath(d, min(d + 4, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBox old) => old.color != color || old.radius != radius;
}

// ---------------------------------------------------------------------------------------------
// Add friend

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
