import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

final _random = Random();

/// Students' messages to SkillHive support; every admin shares one inbox.
class SupportPage extends ConsumerStatefulWidget {
  const SupportPage({super.key});

  @override
  ConsumerState<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends ConsumerState<SupportPage> {
  bool _unreadOnly = false;
  String _q = '';
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final query = (unreadOnly: _unreadOnly, q: _q);
    final chats = ref.watch(supportChatsProvider(query));
    return PageFrame(
      title: 'Support inbox',
      subtitle: 'Students see replies as coming from SkillHive Support.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 340,
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: SearchBox(hint: 'Student name or ID', width: double.infinity, onChanged: (q) => setState(() => _q = q)),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Unread only'),
                    value: _unreadOnly,
                    onChanged: (v) => setState(() => _unreadOnly = v),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: AsyncView(
                      value: chats,
                      onRetry: () => ref.invalidate(supportChatsProvider(query)),
                      data: (page) => page.items.isEmpty
                          ? EmptyState(icon: Icons.support_agent_outlined, title: _unreadOnly ? 'All caught up' : 'No conversations')
                          : ListView.separated(
                              itemCount: page.items.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final c = page.items[i];
                                final last = c.lastMessage;
                                return ListTile(
                                  selected: c.id == _selected,
                                  selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
                                  onTap: () => setState(() => _selected = c.id),
                                  leading: HexAvatar(initials: c.student?.initials ?? '?', size: 36, borderColor: null, online: c.online),
                                  title: Text(c.student?.fullName ?? 'Removed account', overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: c.unread > 0 ? FontWeight.w700 : FontWeight.w500)),
                                  subtitle: Text(
                                    last == null ? 'No messages' : '${last.fromSupport ? 'You: ' : ''}${last.preview}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(HiveFormat.ago(c.lastActivityAt), style: Theme.of(context).textTheme.labelSmall),
                                      const SizedBox(height: 4),
                                      CountBadge(c.unread, label: '${c.unread} unread'),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: _selected == null
                ? const Card(child: EmptyState(icon: Icons.forum_outlined, title: 'Choose a conversation'))
                : _Thread(key: ValueKey(_selected), conversationId: _selected!, chat: chats.value?.items.where((c) => c.id == _selected).firstOrNull),
          ),
        ],
      ),
    );
  }
}

class _Thread extends ConsumerStatefulWidget {
  const _Thread({super.key, required this.conversationId, this.chat});

  final String conversationId;
  final SupportChat? chat;

  @override
  ConsumerState<_Thread> createState() => _ThreadState();
}

class _ThreadState extends ConsumerState<_Thread> {
  final _reply = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  bool _marking = false;

  @override
  void dispose() {
    _reply.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Opening a thread with unread messages marks it read for every admin.
  Future<void> _markRead() async {
    if (_marking || (widget.chat?.unread ?? 0) == 0) return;
    _marking = true;
    try {
      await ref.read(apiProvider).post('/admin/support/conversations/${widget.conversationId}/read');
      ref.invalidate(supportChatsProvider);
      ref.invalidate(dashboardProvider);
    } catch (_) {
      // Stays unread; the next refresh tries again.
    } finally {
      _marking = false;
    }
  }

  Future<void> _send() async {
    final body = _reply.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    // The same clientId on a retry can't post the reply twice.
    final clientId = 'admin-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';
    try {
      await ref.read(apiProvider).post('/admin/support/conversations/${widget.conversationId}/messages', body: {'clientId': clientId, 'body': body});
      _reply.clear();
      ref.invalidate(supportMessagesProvider(widget.conversationId));
      ref.invalidate(supportChatsProvider);
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(supportMessagesProvider(widget.conversationId));
    final chat = widget.chat;
    final text = Theme.of(context).textTheme;
    if (messages.hasValue) WidgetsBinding.instance.addPostFrameCallback((_) => _markRead());

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                HexAvatar(initials: chat?.student?.initials ?? '?', size: 36, borderColor: null, online: chat?.online ?? false),
                const SizedBox(width: 12),
                Expanded(
                  child: TwoLine(
                    chat?.student?.fullName ?? 'Student',
                    [if (chat?.student != null) '@${chat!.student!.username}', ?chat?.studentId, if (chat?.online ?? false) 'online now'].join(' · '),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: AsyncView(
              value: messages,
              onRetry: () => ref.invalidate(supportMessagesProvider(widget.conversationId)),
              data: (items) => items.isEmpty
                  ? const EmptyState(icon: Icons.forum_outlined, title: 'No messages yet')
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true, // newest at the bottom, and the list opens there
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final m = items[items.length - 1 - i];
                        final mine = m.fromSupport;
                        return Align(
                          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: mine ? HiveColors.honeySoft : HiveColors.cloud,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(m.body, style: text.bodyMedium),
                                  const SizedBox(height: 4),
                                  Text('${mine ? 'Support · ' : ''}${HiveFormat.dateTime(m.createdAt)}', style: text.labelSmall),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: CallbackShortcutsField(
                    controller: _reply,
                    enabled: !_sending,
                    onSubmit: _send,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _sending ? null : _send,
                  icon: _sending ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                  label: const Text('Send'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The reply box: Enter sends, Shift+Enter starts a new line.
class CallbackShortcutsField extends StatelessWidget {
  const CallbackShortcutsField({super.key, required this.controller, required this.enabled, required this.onSubmit});

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter): onSubmit},
      child: TextField(
        controller: controller,
        enabled: enabled,
        minLines: 1,
        maxLines: 5,
        maxLength: 2000,
        decoration: const InputDecoration(hintText: 'Write a reply (Enter sends, Shift+Enter for a new line)', counterText: ''),
      ),
    );
  }
}
