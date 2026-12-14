import 'package:flutter/material.dart';

import '../models/models.dart';
import '../pages/analytics_page.dart';
import '../pages/cashouts_page.dart';
import '../pages/catalog_page.dart';
import '../pages/dashboard_page.dart';
import '../pages/live_sessions_page.dart';
import '../pages/notifications_page.dart';
import '../pages/pictures_page.dart';
import '../pages/registrations_page.dart';
import '../pages/reports_page.dart';
import '../pages/reviews_page.dart';
import '../pages/roster_page.dart';
import '../pages/support_page.dart';
import '../pages/topups_page.dart';
import '../pages/tutor_applications_page.dart';
import '../pages/users_page.dart';

/// The admin pages, in sidebar order: the 13 of the proposal (page 21), and Reviews and Pictures
/// for the Home feed (FEED_PLAN F7, F9).
enum AdminPage {
  dashboard('Dashboard', Icons.space_dashboard_outlined, '/dashboard'),
  registrations('Registrations', Icons.how_to_reg_outlined, '/registrations'),
  enrolledStudents('Enrolled students', Icons.school_outlined, '/roster'),
  tutorApplications('Tutor applications', Icons.verified_outlined, '/tutor-applications'),
  users('Users', Icons.people_outline, '/users'),
  sessions('Live sessions', Icons.videocam_outlined, '/sessions'),
  reviews('Reviews', Icons.rate_review_outlined, '/reviews'),
  pictures('Pictures', Icons.photo_library_outlined, '/pictures'),
  topUps('Top-ups', Icons.account_balance_wallet_outlined, '/topups'),
  cashOuts('Cash-outs', Icons.payments_outlined, '/cashouts'),
  reports('Reports', Icons.description_outlined, '/reports'),
  analytics('Analytics', Icons.bar_chart_outlined, '/analytics'),
  notifications('Notifications', Icons.notifications_none, '/notifications'),
  catalog('Catalog', Icons.sell_outlined, '/catalog'),
  supportInbox('Support inbox', Icons.support_agent_outlined, '/support');

  const AdminPage(this.label, this.icon, this.path);

  final String label;
  final IconData icon;
  final String path;

  /// The red count beside the page in the sidebar.
  int badge(Dashboard? d) {
    if (d == null) return 0;
    final a = d.attention;
    return switch (this) {
      AdminPage.registrations => a.pendingRegistrations,
      AdminPage.tutorApplications => a.pendingTutorApplications,
      AdminPage.cashOuts => a.cashoutsDue,
      AdminPage.supportInbox => a.unreadSupport,
      _ => 0,
    };
  }

  Widget build() => switch (this) {
    AdminPage.dashboard => const DashboardPage(),
    AdminPage.registrations => const RegistrationsPage(),
    AdminPage.enrolledStudents => const RosterPage(),
    AdminPage.tutorApplications => const TutorApplicationsPage(),
    AdminPage.users => const UsersPage(),
    AdminPage.sessions => const LiveSessionsPage(),
    AdminPage.reviews => const ReviewsPage(),
    AdminPage.pictures => const PicturesPage(),
    AdminPage.topUps => const TopupsPage(),
    AdminPage.cashOuts => const CashoutsPage(),
    AdminPage.reports => const ReportsPage(),
    AdminPage.analytics => const AnalyticsPage(),
    AdminPage.notifications => const NotificationsPage(),
    AdminPage.catalog => const CatalogPage(),
    AdminPage.supportInbox => const SupportPage(),
  };

  static AdminPage? forPath(String path) {
    for (final p in values) {
      if (path == p.path || path.startsWith('${p.path}/')) return p;
    }
    return null;
  }
}
