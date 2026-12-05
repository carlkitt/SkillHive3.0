import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

/// The page an admin notification leads to.
String? routeForNotification(NotificationItem n) {
  final t = n.type;
  if (t.contains('cashout')) return '/cashouts';
  if (t.contains('registration') || t.contains('signup')) return '/registrations';
  if (t.contains('tutor_application')) return '/tutor-applications';
  if (t.contains('support')) return '/support';
  if (t.contains('topup')) return '/topups';
  return null;
}

/// The admin's own inbox, and announcements to students.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  int _page = 1;

  Future<void> _open(NotificationItem n) async {
    if (!n.read) {
      try {
        await ref.read(apiProvider).post('/notifications/${n.id}/read');
        ref.invalidate(notificationsProvider);
      } catch (_) {
        // Opening the page matters more than the read mark.
      }
    }
    final route = routeForNotification(n);
    if (route != null && mounted) context.go(route);
  }

  Future<void> _readAll() async {
    final ok = await runAction(context, () => ref.read(apiProvider).post('/notifications/read-all'));
    if (ok) ref.invalidate(notificationsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(notificationsProvider(_page));
    return PageFrame(
      title: 'Notifications',
      subtitle: 'Your inbox, and announcements to students.',
      child: LayoutBuilder(
        builder: (context, box) {
          final list = _ExpandedCard(
            title: 'Inbox',
            trailing: TextButton(onPressed: (inbox.value?.unread ?? 0) > 0 ? _readAll : null, child: const Text('Mark all read')),
            child: Expanded(
              child: AsyncView(
                value: inbox,
                onRetry: () => ref.invalidate(notificationsProvider(_page)),
                data: (data) => Column(
                  children: [
                    Expanded(
                      child: data.page.items.isEmpty
                          ? const EmptyState(icon: Icons.notifications_none, title: 'No notifications')
                          : ListView.separated(
                              itemCount: data.page.items.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final n = data.page.items[i];
                                return ListTile(
                                  onTap: () => _open(n),
                                  leading: Icon(n.read ? Icons.notifications_none : Icons.notifications_active, color: n.read ? null : HiveColors.honey),
                                  title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.w400 : FontWeight.w700)),
                                  subtitle: Text('${n.body}\n${HiveFormat.ago(n.createdAt)}'),
                                  isThreeLine: true,
                                  trailing: routeForNotification(n) == null ? null : const Icon(Icons.chevron_right),
                                );
                              },
                            ),
                    ),
                    Pager(page: data.page.page, hasMore: data.page.hasMore, onPage: (p) => setState(() => _page = p)),
                  ],
                ),
              ),
            ),
          );
          const composer = _Announcements();
          if (box.maxWidth < 1000) {
            return ListView(children: [SizedBox(height: 480, child: list), const SizedBox(height: 16), const SizedBox(height: 720, child: composer)]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Expanded(child: list), const SizedBox(width: 16), const Expanded(child: composer)],
          );
        },
      ),
    );
  }
}

/// A titled card whose body fills the height it is given.
class _ExpandedCard extends StatelessWidget {
  const _ExpandedCard({required this.title, required this.child, this.trailing});

  final String title;
  final Widget? trailing;

  /// Usually an [Expanded]: it gets the height left under the title.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)), ?trailing]),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _Announcements extends ConsumerStatefulWidget {
  const _Announcements();

  @override
  ConsumerState<_Announcements> createState() => _AnnouncementsState();
}

class _AnnouncementsState extends ConsumerState<_Announcements> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _college = TextEditingController();
  String _audience = 'all';
  bool _busy = false;
  Map<String, String> _errors = const {};
  int _page = 1;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _college.dispose();
    super.dispose();
  }

  Map<String, Object?> get _payload => {
    'title': _title.text.trim(),
    'body': _body.text.trim(),
    'audience': _audience,
    if (_college.text.trim().isNotEmpty) 'college': _college.text.trim(),
  };

  Future<void> _send() async {
    setState(() => _errors = const {});
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final api = ref.read(apiProvider);
    try {
      final count = (await api.post('/admin/announcements/preview', body: _payload)).integer('recipients');
      if (!mounted) return;
      if (count == 0) {
        showInfo(context, 'Nobody matches that audience.');
        return;
      }
      final ok = await confirm(
        context,
        title: 'Send to $count ${count == 1 ? 'person' : 'people'}?',
        body: '"${_title.text.trim()}" appears in their notifications at once. It can\'t be taken back.',
        action: 'Send',
      );
      if (!ok || !mounted) return;
      await api.post('/admin/announcements', body: _payload);
      _title.clear();
      _body.clear();
      _college.clear();
      ref.invalidate(announcementsProvider);
      if (mounted) showInfo(context, 'Announcement sent to $count ${count == 1 ? 'person' : 'people'}.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errors = e.fieldErrors);
      if (e.fieldErrors.isEmpty) showProblem(context, e);
      _form.currentState!.validate();
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(announcementsProvider(_page));
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('New announcement', style: text.titleMedium),
            const SizedBox(height: 12),
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _title,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Title'),
                    validator: (v) => _errors['title'] ?? ((v ?? '').trim().length < 3 ? 'At least 3 characters.' : null),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _body,
                    maxLength: 500,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(labelText: 'Message'),
                    validator: (v) => _errors['body'] ?? ((v ?? '').trim().length < 3 ? 'At least 3 characters.' : null),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _audience,
                          decoration: const InputDecoration(labelText: 'Send to'),
                          items: const [
                            DropdownMenuItem(value: 'all', child: Text('Everyone')),
                            DropdownMenuItem(value: 'learners', child: Text('Learners only')),
                            DropdownMenuItem(value: 'tutors', child: Text('Tutors only')),
                          ],
                          onChanged: (v) => setState(() => _audience = v ?? 'all'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _college,
                          decoration: const InputDecoration(labelText: 'Only this college (optional)', hintText: 'e.g. CCS'),
                          validator: (_) => _errors['college'],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _send,
                      icon: _busy ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.campaign_outlined),
                      label: const Text('Send…'),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 32),
            Text('Sent', style: text.titleMedium),
            const SizedBox(height: 8),
            Expanded(
              child: AsyncView(
                value: history,
                onRetry: () => ref.invalidate(announcementsProvider(_page)),
                data: (page) => Column(
                  children: [
                    Expanded(
                      child: page.items.isEmpty
                          ? const EmptyState(icon: Icons.campaign_outlined, title: 'No announcements yet')
                          : ListView.separated(
                              itemCount: page.items.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, i) => _AnnouncementTile(page.items[i]),
                            ),
                    ),
                    if (page.page > 1 || page.hasMore) Pager(page: page.page, hasMore: page.hasMore, onPage: (p) => setState(() => _page = p)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnnouncementTile extends StatelessWidget {
  const _AnnouncementTile(this.a);

  final Announcement a;

  @override
  Widget build(BuildContext context) {
    final audience = switch (a.audience) {
      'learners' => 'Learners',
      'tutors' => 'Tutors',
      _ => 'Everyone',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(a.title),
      subtitle: Text('${a.body}\n$audience${a.college == null ? '' : ' in ${a.college}'} · ${a.recipientCount} people · ${HiveFormat.dateTime(a.createdAt)}'),
      isThreeLine: true,
    );
  }
}
