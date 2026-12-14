import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../models/models.dart';

/// Every list and detail the admin pages show, read from the admin API. Pages watch these;
/// actions and live events invalidate them so the screen refreshes.

HiveApi _api(Ref ref) => ref.watch(apiProvider);

// ---------------------------------------------------------------------------------------------
// Dashboard (also the sidebar's red counts)

final dashboardProvider = FutureProvider<Dashboard>((ref) async => Dashboard.fromJson(await _api(ref).get('/admin/dashboard')));

final ledgerAuditProvider = FutureProvider.autoDispose<Json>((ref) => _api(ref).get('/admin/ledger-audit'));

// ---------------------------------------------------------------------------------------------
// Sign-ups, roster, tutor applications

typedef RegistrationQuery = ({String status, String q, int? minScore, String sort, int page});

final registrationsProvider = FutureProvider.autoDispose.family<PageOf<Registration>, RegistrationQuery>((ref, q) async {
  final json = await _api(ref).get('/admin/registrations', query: {
    'status': q.status,
    'q': q.q,
    'minScore': q.minScore,
    'sort': q.sort,
    'page': q.page,
    'limit': 25,
  });
  return PageOf.fromJson(json, Registration.fromJson);
});

final registrationDetailProvider = FutureProvider.autoDispose.family<Registration, String>((ref, id) async {
  return Registration.fromJson((await _api(ref).get('/admin/registrations/$id')).obj('registration'));
});

final batchesProvider = FutureProvider.autoDispose<PageOf<ApprovalBatch>>((ref) async {
  return PageOf.fromJson(await _api(ref).get('/admin/registrations/batches', query: {'limit': 10}), ApprovalBatch.fromJson);
});

typedef RosterQuery = ({String q, String active, int page});

final rosterProvider = FutureProvider.autoDispose.family<PageOf<RosterEntry>, RosterQuery>((ref, q) async {
  final json = await _api(ref).get('/admin/roster', query: {'q': q.q, 'active': q.active, 'page': q.page, 'limit': 30});
  return PageOf.fromJson(json, RosterEntry.fromJson);
});

final tutorApplicationsProvider = FutureProvider.autoDispose.family<PageOf<TutorApplication>, ({String status, int page})>((ref, q) async {
  final json = await _api(ref).get('/admin/tutor-applications', query: {'status': q.status, 'page': q.page, 'limit': 20});
  return PageOf.fromJson(json, TutorApplication.fromJson);
});

// ---------------------------------------------------------------------------------------------
// Users

typedef UserQuery = ({String q, String? role, String? status, String sort, int page});

final usersProvider = FutureProvider.autoDispose.family<PageOf<AdminUser>, UserQuery>((ref, q) async {
  final json = await _api(ref).get('/admin/users', query: {
    'q': q.q,
    'role': q.role,
    'status': q.status,
    'sort': q.sort,
    'page': q.page,
    'limit': 30,
  });
  return PageOf.fromJson(json, AdminUser.fromJson);
});

final userDetailProvider = FutureProvider.autoDispose.family<AdminUser, String>((ref, id) async {
  return AdminUser.fromJson((await _api(ref).get('/admin/users/$id')).obj('user'));
});

final userTransactionsProvider = FutureProvider.autoDispose.family<PageOf<HoneyTx>, ({String userId, int page})>((ref, q) async {
  final json = await _api(ref).get('/admin/users/${q.userId}/transactions', query: {'page': q.page, 'limit': 15});
  return PageOf.fromJson(json, HoneyTx.fromJson);
});

// ---------------------------------------------------------------------------------------------
// Live rooms

final liveRoomsProvider = FutureProvider.autoDispose<({List<LiveRoom> rooms, bool videoAvailable})>((ref) async {
  final json = await _api(ref).get('/admin/sessions/live');
  return (rooms: [for (final r in json.objs('sessions')) LiveRoom.fromJson(r)], videoAvailable: json.flag('videoAvailable'));
});

// ---------------------------------------------------------------------------------------------
// Reviews and pictures (FEED_PLAN F7, F9)

/// [hidden]: 'false' shown only, 'true' hidden only, null all.
typedef ReviewQuery = ({String? hidden, int page});

final adminReviewsProvider = FutureProvider.autoDispose.family<PageOf<AdminReview>, ReviewQuery>((ref, q) async {
  final json = await _api(ref).get('/admin/reviews', query: {'hidden': q.hidden, 'page': q.page, 'limit': 30});
  return PageOf.fromJson(json, AdminReview.fromJson);
});

final adminPicturesProvider = FutureProvider.autoDispose.family<PageOf<AdminPicture>, int>((ref, page) async {
  return PageOf.fromJson(await _api(ref).get('/admin/session-images', query: {'page': page, 'limit': 40}), AdminPicture.fromJson);
});

// ---------------------------------------------------------------------------------------------
// Money

typedef TopupQuery = ({String? status, String q, String? from, String? to, int page});

final topupsProvider = FutureProvider.autoDispose.family<({PageOf<Topup> page, MoneyBucket totals}), TopupQuery>((ref, q) async {
  final json = await _api(ref).get('/admin/topups', query: {
    'status': q.status,
    'q': q.q,
    'from': q.from,
    'to': q.to,
    'page': q.page,
    'limit': 30,
  });
  return (page: PageOf.fromJson(json, Topup.fromJson), totals: MoneyBucket.fromJson(json.obj('totals')));
});

typedef CashoutQuery = ({String status, String when, int page});

final cashoutsProvider = FutureProvider.autoDispose.family<PageOf<Cashout>, CashoutQuery>((ref, q) async {
  final json = await _api(ref).get('/admin/cashouts', query: {'status': q.status, 'when': q.when, 'page': q.page, 'limit': 30});
  return PageOf.fromJson(json, Cashout.fromJson);
});

final cashoutSummaryProvider = FutureProvider.autoDispose<CashoutSummary>((ref) async {
  return CashoutSummary.fromJson(await _api(ref).get('/admin/cashouts/summary'));
});

final cashoutDetailProvider = FutureProvider.autoDispose.family<Cashout, String>((ref, id) async {
  return Cashout.fromJson((await _api(ref).get('/admin/cashouts/$id')).obj('cashout'));
});

// ---------------------------------------------------------------------------------------------
// Insights

final analyticsProvider = FutureProvider.autoDispose.family<Analytics, ({String from, String to})>((ref, q) async {
  return Analytics.fromJson(await _api(ref).get('/admin/analytics', query: {'from': q.from, 'to': q.to}));
});

final auditLogProvider = FutureProvider.autoDispose.family<PageOf<AuditEntry>, ({String action, int page})>((ref, q) async {
  final json = await _api(ref).get('/admin/audit-logs', query: {'action': q.action, 'page': q.page, 'limit': 30});
  return PageOf.fromJson(json, AuditEntry.fromJson);
});

// ---------------------------------------------------------------------------------------------
// Notifications and announcements

final notificationsProvider = FutureProvider.autoDispose.family<({PageOf<NotificationItem> page, int unread}), int>((ref, page) async {
  final json = await _api(ref).get('/notifications', query: {'page': page, 'limit': 30});
  return (page: PageOf.fromJson(json, NotificationItem.fromJson), unread: json.integer('unreadCount'));
});

final announcementsProvider = FutureProvider.autoDispose.family<PageOf<Announcement>, int>((ref, page) async {
  return PageOf.fromJson(await _api(ref).get('/admin/announcements', query: {'page': page, 'limit': 20}), Announcement.fromJson);
});

// ---------------------------------------------------------------------------------------------
// Catalog

final categoriesProvider = FutureProvider.autoDispose<List<Category>>((ref) async {
  return [for (final c in (await _api(ref).get('/admin/catalog/categories')).objs('categories')) Category.fromJson(c)];
});

final featuredProvider = FutureProvider.autoDispose<List<FeaturedPick>>((ref) async {
  return [for (final f in (await _api(ref).get('/admin/catalog/featured')).objs('featured')) FeaturedPick.fromJson(f)];
});

final shopItemsProvider = FutureProvider.autoDispose<List<ShopItem>>((ref) async {
  return [for (final i in (await _api(ref).get('/admin/catalog/shop-items')).objs('items')) ShopItem.fromJson(i)];
});

final missionsProvider = FutureProvider.autoDispose<List<Mission>>((ref) async {
  return [for (final m in (await _api(ref).get('/admin/catalog/missions')).objs('missions')) Mission.fromJson(m)];
});

// ---------------------------------------------------------------------------------------------
// Support inbox

final supportChatsProvider = FutureProvider.autoDispose.family<PageOf<SupportChat>, ({bool unreadOnly, String q})>((ref, q) async {
  final json = await _api(ref).get('/admin/support/conversations', query: {'unread': q.unreadOnly ? 'true' : null, 'q': q.q, 'limit': 50});
  return PageOf.fromJson(json, SupportChat.fromJson);
});

final supportMessagesProvider = FutureProvider.autoDispose.family<List<ChatMessage>, String>((ref, id) async {
  final json = await _api(ref).get('/admin/support/conversations/$id/messages', query: {'limit': 100});
  return [for (final m in json.objs('items')) ChatMessage.fromJson(m)];
});
