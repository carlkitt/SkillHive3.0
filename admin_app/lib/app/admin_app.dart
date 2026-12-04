import 'package:flutter/material.dart';
import 'package:skillhive_core/skillhive_core.dart';

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SkillHive Admin',
      debugShowCheckedModeBanner: false,
      theme: HiveTheme.light(),
      // Phase 0 placeholder shell; the real pages arrive in Phase 9.
      home: const AdminShell(),
    );
  }
}

/// The 13 admin pages from the proposal (page 21).
enum AdminPage {
  dashboard('Dashboard', Icons.space_dashboard_outlined),
  registrations('Registrations', Icons.how_to_reg_outlined),
  enrolledStudents('Enrolled students', Icons.school_outlined),
  tutorApplications('Tutor applications', Icons.verified_outlined),
  users('Users', Icons.people_outline),
  sessions('Sessions', Icons.videocam_outlined),
  topUps('Top-ups', Icons.account_balance_wallet_outlined),
  cashOuts('Cash-outs', Icons.payments_outlined),
  reports('Reports', Icons.description_outlined),
  analytics('Analytics', Icons.bar_chart_outlined),
  notifications('Notifications', Icons.notifications_none),
  catalog('Catalog', Icons.sell_outlined),
  supportInbox('Support inbox', Icons.support_agent_outlined);

  const AdminPage(this.label, this.icon);

  final String label;
  final IconData icon;
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  AdminPage _page = AdminPage.dashboard;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: Row(
        children: [
          _Sidebar(selected: _page, onSelect: (page) => setState(() => _page = page)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_page.label, style: text.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    'SkillHive 2.0 set-up check. The admin pages arrive in Phase 9.',
                    style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.selected, required this.onSelect});

  final AdminPage selected;
  final ValueChanged<AdminPage> onSelect;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Container(
      width: 248,
      color: HiveColors.propolis,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                HiveBrand.logoMark(size: 32),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'SkillHive',
                    overflow: TextOverflow.ellipsis,
                    style: text.titleLarge?.copyWith(color: HiveColors.white),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: ListView(
              children: [
                for (final page in AdminPage.values)
                  _SidebarItem(page: page, selected: page == selected, onTap: () => onSelect(page)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({required this.page, required this.selected, required this.onTap});

  final AdminPage page;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? HiveColors.white : HiveColors.cloud.withValues(alpha: 0.78);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? HiveColors.honey.withValues(alpha: 0.18) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: selected ? const BorderSide(color: HiveColors.honey) : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 12),
                Icon(page.icon, size: 18, color: color),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    page.label,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
