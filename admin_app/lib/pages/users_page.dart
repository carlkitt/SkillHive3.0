import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

const txLabels = {
  'topup': 'GCash top-up',
  'cashout_hold': 'Cash-out requested',
  'cashout_paid': 'Cash-out paid',
  'cashout_returned': 'Cash-out returned',
  'admin_adjust': 'Admin correction',
  'opening_balance': 'Brought over from v1',
  'booking_payment': 'Booked a session',
  'booking_refund': 'Booking refunded',
  'earning': 'Earned from teaching',
};

/// Every student and tutor account: find, correct, deactivate, reset a password, fix Honey.
class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({super.key});

  @override
  ConsumerState<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends ConsumerState<UsersPage> {
  String _q = '';
  String? _role;
  String? _status;
  String _sort = 'newest';
  int _page = 1;
  String? _selected;

  UserQuery get _query => (q: _q, role: _role, status: _status, sort: _sort, page: _page);

  void _set(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(usersProvider(_query));
    return PageFrame(
      title: 'Users',
      subtitle: 'Students, tutors and admins.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SearchBox(hint: 'Name, username, student ID or email', width: 320, onChanged: (q) => _set(() => _q = q)),
              FilterDropdown<String?>(
                label: 'Role',
                value: _role,
                options: const [(null, 'Everyone'), ('learner', 'Learners'), ('tutor', 'Tutors'), ('admin', 'Admins')],
                onChanged: (v) => _set(() => _role = v),
              ),
              FilterDropdown<String?>(
                label: 'Status',
                value: _status,
                options: const [(null, 'Any status'), ('active', 'Active'), ('deactivated', 'Deactivated')],
                onChanged: (v) => _set(() => _status = v),
              ),
              FilterDropdown<String>(
                label: 'Order',
                value: _sort,
                options: const [('newest', 'Newest first'), ('name', 'By name'), ('last_login', 'Last login')],
                onChanged: (v) => _set(() => _sort = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SplitView(
              detailWidth: 460,
              list: AsyncView(
                value: list,
                onRetry: () => ref.invalidate(usersProvider(_query)),
                data: (page) => HiveTable<AdminUser>(
                  columns: const [
                    TableCol('Name', flex: 3),
                    TableCol('Role', flex: 1),
                    TableCol('Honey', flex: 2, numeric: true),
                    TableCol('Last login', flex: 2),
                    TableCol('Status', flex: 2),
                  ],
                  rows: page.items,
                  isSelected: (u) => u.id == _selected,
                  onTap: (u) => setState(() => _selected = u.id),
                  empty: const EmptyState(icon: Icons.people_outline, title: 'Nobody found'),
                  cells: (u) => [
                    Row(
                      children: [
                        HexAvatar(initials: u.profile.initials, size: 32, borderColor: null, online: u.online),
                        const SizedBox(width: 10),
                        Expanded(child: TwoLine(u.fullName, '@${u.username}${u.studentId == null ? '' : ' · ${u.studentId}'}')),
                      ],
                    ),
                    Text(u.roleLabel),
                    Text(HiveFormat.count(u.wallet.balance)),
                    Text(u.online ? 'Online now' : HiveFormat.ago(u.lastLoginAt)),
                    StatusChip(u.active ? 'Active' : 'Deactivated', tone: u.active ? Tone.good : Tone.bad),
                  ],
                  footer: Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
                ),
              ),
              detail: _selected == null ? null : UserDetail(id: _selected!, onClose: () => setState(() => _selected = null)),
            ),
          ),
        ],
      ),
    );
  }
}

class UserDetail extends ConsumerStatefulWidget {
  const UserDetail({super.key, required this.id, required this.onClose});

  final String id;
  final VoidCallback onClose;

  @override
  ConsumerState<UserDetail> createState() => _UserDetailState();
}

class _UserDetailState extends ConsumerState<UserDetail> {
  int _txPage = 1;

  @override
  void didUpdateWidget(UserDetail old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _txPage = 1;
  }

  void _refresh() {
    ref.invalidate(userDetailProvider(widget.id));
    ref.invalidate(userTransactionsProvider);
    ref.invalidate(usersProvider);
  }

  Future<void> _edit(AdminUser u) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Correct ${u.fullName}\'s details',
      intro: 'Every change is kept in the audit trail.',
      fields: [
        TextSpec('fullName', 'Full name', initial: u.fullName, required: true, maxLength: 100),
        TextSpec('studentId', 'Student ID', initial: u.studentId, maxLength: 20, nullIfEmpty: true),
        TextSpec('email', 'Email', initial: u.email, maxLength: 254, nullIfEmpty: true),
        TextSpec('college', 'College', initial: u.profile.college, maxLength: 80, nullIfEmpty: true),
        TextSpec('course', 'Course', initial: u.profile.course, maxLength: 40, nullIfEmpty: true),
        IntSpec('yearLevel', 'Year level', initial: u.profile.yearLevel, min: 1, max: 6),
      ],
      onSubmit: (v) => api.patch('/admin/users/${u.id}', body: {...v, 'yearLevel': v['yearLevel']}),
    );
    if (values != null) {
      _refresh();
      if (mounted) showInfo(context, 'Saved.');
    }
  }

  Future<void> _setStatus(AdminUser u) async {
    final api = ref.read(apiProvider);
    final deactivate = u.active;
    final values = await showFormDialog(
      context,
      title: deactivate ? 'Deactivate ${u.fullName}?' : 'Reactivate ${u.fullName}?',
      intro: deactivate ? 'They are logged out everywhere and can\'t log in until reactivated. Their Honey stays in their wallet.' : 'They can log in again.',
      fields: const [TextSpec('reason', 'Reason', required: true, lines: 2, maxLength: 300)],
      submit: deactivate ? 'Deactivate' : 'Reactivate',
      danger: deactivate,
      onSubmit: (v) => api.post('/admin/users/${u.id}/status', body: {...v, 'status': deactivate ? 'deactivated' : 'active'}),
    );
    if (values != null) {
      _refresh();
      ref.invalidate(dashboardProvider);
      if (mounted) showInfo(context, deactivate ? '${u.fullName} was deactivated.' : '${u.fullName} can log in again.');
    }
  }

  Future<void> _resetPassword(AdminUser u) async {
    final ok = await confirm(
      context,
      title: 'Reset ${u.fullName}\'s password?',
      body: 'They are logged out everywhere. You get a temporary password to give them; they must choose a new one when they log in.',
      action: 'Reset password',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      final result = await ref.read(apiProvider).post('/admin/users/${u.id}/reset-password');
      if (!mounted) return;
      await showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _TemporaryPassword(user: u, password: result.str('temporaryPassword')));
      _refresh();
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  Future<void> _adjustHoney(AdminUser u) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Correct ${u.fullName}\'s Honey',
      intro: 'Balance now: ${HiveFormat.honey(u.wallet.balance)}. Use a minus sign to take Honey away.',
      fields: [
        const IntSpec('honey', 'Honey to add or take away', required: true, allowNegative: true, min: -100000, max: 100000),
        const TextSpec('reason', 'Reason', required: true, lines: 2, maxLength: 300, hint: 'e.g. Refund for a session the tutor missed.'),
        if (u.profile.isTutor) const SwitchSpec('cashable', 'Counts as earned', help: 'Added Honey the tutor can cash out.'),
      ],
      submit: 'Apply',
      onSubmit: (v) => api.post('/admin/users/${u.id}/honey-adjust', body: v),
    );
    if (values != null) {
      _refresh();
      if (mounted) showInfo(context, 'Honey corrected.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(userDetailProvider(widget.id));
    return AsyncView(
      value: detail,
      onRetry: () => ref.invalidate(userDetailProvider(widget.id)),
      data: (u) {
        final stats = u.stats ?? const {};
        final isAdmin = u.profile.isAdmin;
        return DetailPanel(
          title: u.fullName,
          subtitle: '@${u.username} · ${u.roleLabel} · level ${u.profile.level}',
          onClose: widget.onClose,
          actions: [
            if (!isAdmin) ...[
              OutlinedButton(onPressed: () => _resetPassword(u), child: const Text('Reset password')),
              OutlinedButton(onPressed: () => _setStatus(u), child: Text(u.active ? 'Deactivate' : 'Reactivate')),
              OutlinedButton(onPressed: () => _adjustHoney(u), child: const Text('Correct Honey')),
            ],
            FilledButton(onPressed: () => _edit(u), child: const Text('Edit')),
          ],
          children: [
            Wrap(
              spacing: 8,
              children: [
                StatusChip(u.active ? 'Active' : 'Deactivated', tone: u.active ? Tone.good : Tone.bad),
                if (u.online) const StatusChip('Online', tone: Tone.good, icon: Icons.circle),
                if (u.mustChangePassword) const StatusChip('Must change password', tone: Tone.warn),
                if (u.tutorApplicationStatus == 'pending') const StatusChip('Applied to tutor', tone: Tone.info),
              ],
            ),
            const PanelHeading('Wallet'),
            Fact('Honey', HiveFormat.honey(u.wallet.balance)),
            if (u.profile.isTutor) ...[
              Fact('Can cash out', HiveFormat.honey(u.wallet.cashable)),
              Fact('Held for cash-out', HiveFormat.honey(u.wallet.cashoutHeld)),
              Fact('GCash', u.gcashNumber == null ? null : '${u.gcashName} · ${HiveFormat.gcash(u.gcashNumber!)}'),
            ],
            Fact('Points · XP', '${HiveFormat.count(u.points)} · ${HiveFormat.count(u.xp)}'),
            const PanelHeading('Profile'),
            Fact('Student ID', u.studentId),
            Fact('Email', u.email),
            Fact('Course', [?u.profile.course, if (u.profile.yearLevel != null) 'Year ${u.profile.yearLevel}'].join(' · ')),
            Fact('College', u.profile.college),
            Fact('Joined', HiveFormat.date(u.createdAt)),
            Fact('Last login', HiveFormat.dateTime(u.lastLoginAt)),
            Fact('Referral code', u.referralCode),
            if (u.referredBy != null) Fact('Invited by', '${u.referredBy!.fullName} (@${u.referredBy!.username})'),
            if (u.profile.isTutor) ...[
              const PanelHeading('Teaching'),
              Fact('Headline', u.tutorHeadline),
              Fact('Rating', u.tutorRating == null ? 'No reviews yet' : '${u.tutorRating!.toStringAsFixed(1)} from ${u.tutorRatingCount} reviews'),
              Fact('Sessions taught', '${u.sessionsDone}'),
              Fact('Followers', HiveFormat.count(u.followerCount)),
              Fact('Upcoming classes', '${stats.integer('upcomingSlots')}'),
              Fact('Cash-outs waiting', '${stats.integer('pendingCashouts')}'),
            ],
            const PanelHeading('Learning'),
            Fact('Sessions attended', '${u.sessionsAttended}'),
            Fact('Bookings', '${stats.integer('bookings')} (${stats.integer('upcomingBookings')} upcoming)'),
            const PanelHeading('Honey history'),
            _Transactions(userId: u.id, page: _txPage, onPage: (p) => setState(() => _txPage = p)),
          ],
        );
      },
    );
  }
}

class _Transactions extends ConsumerWidget {
  const _Transactions({required this.userId, required this.page, required this.onPage});

  final String userId;
  final int page;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txs = ref.watch(userTransactionsProvider((userId: userId, page: page)));
    final text = Theme.of(context).textTheme;
    return AsyncView(
      value: txs,
      onRetry: () => ref.invalidate(userTransactionsProvider((userId: userId, page: page))),
      data: (p) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p.items.isEmpty) const Text('No Honey movements yet.'),
          for (final t in p.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txLabels[t.type] ?? t.type, style: text.bodyMedium),
                        Text([HiveFormat.dateTime(t.createdAt), ?t.note].join(' · '), style: text.bodySmall),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${t.amount > 0 ? '+' : ''}${HiveFormat.count(t.amount)}',
                        style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: t.amount < 0 ? const Color(0xFFB4232A) : const Color(0xFF1D6B42)),
                      ),
                      Text('= ${HiveFormat.count(t.balanceAfter)}', style: text.bodySmall),
                    ],
                  ),
                ],
              ),
            ),
          if (page > 1 || p.hasMore)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(tooltip: 'Newer', onPressed: page > 1 ? () => onPage(page - 1) : null, icon: const Icon(Icons.chevron_left)),
                Text('Page $page', style: text.bodySmall),
                IconButton(tooltip: 'Older', onPressed: p.hasMore ? () => onPage(page + 1) : null, icon: const Icon(Icons.chevron_right)),
              ],
            ),
        ],
      ),
    );
  }
}

/// The temporary password is shown once; it isn't stored anywhere readable.
class _TemporaryPassword extends StatelessWidget {
  const _TemporaryPassword({required this.user, required this.password});

  final AdminUser user;
  final String password;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Temporary password'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Give this to ${user.fullName} (@${user.username}). It is shown only now.'),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: HiveColors.honeySoft, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Expanded(child: SelectableText(password, style: const TextStyle(fontFamily: 'Consolas', fontSize: 20, letterSpacing: 1.5))),
                  IconButton(
                    tooltip: 'Copy',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: password));
                      if (context.mounted) showInfo(context, 'Copied.');
                    },
                    icon: const Icon(Icons.copy),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text('They must choose their own password when they log in.'),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}
