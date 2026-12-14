import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../models/models.dart';

/// Every screen's data, read from the API. Lists are autoDispose: a screen opened again reads
/// them fresh; live events invalidate the ones they change.

HiveApi _api(Ref ref) => ref.read(apiProvider);

// ---------------------------------------------------------------------------------------------
// Catalog (public: guests can browse)

final categoriesProvider = FutureProvider<List<Category>>((ref) async {
  final res = await _api(ref).get('/categories');
  return [for (final c in res.objs('categories')) Category.fromJson(c)];
});

final featuredTutorsProvider = FutureProvider.autoDispose<List<TutorCard>>((ref) async {
  final res = await _api(ref).get('/featured-tutors', query: {'limit': 10});
  return [for (final t in res.objs('tutors')) TutorCard.fromJson(t)];
});

class CategoryPage {
  const CategoryPage(this.category, this.sessions);
  final Category category;
  final PageOf<SessionCard> sessions;
}

final categorySessionsProvider = FutureProvider.autoDispose.family<CategoryPage, (String, String)>((ref, key) async {
  final (id, sort) = key;
  final res = await _api(ref).get('/categories/$id/sessions', query: {'sort': sort, 'limit': 50});
  return CategoryPage(Category.fromJson(res.obj('category')), PageOf.fromJson(res, SessionCard.fromJson));
});

class SearchResult {
  const SearchResult(this.sessions, this.tutors);
  final List<SessionCard> sessions;
  final List<TutorCard> tutors;
}

final searchProvider = FutureProvider.autoDispose.family<SearchResult, String>((ref, q) async {
  if (q.trim().length < 2) return const SearchResult([], []);
  final res = await _api(ref).get('/search', query: {'q': q.trim()});
  return SearchResult(
    [for (final s in res.objs('sessions')) SessionCard.fromJson(s)],
    [for (final t in res.objs('tutors')) TutorCard.fromJson(t)],
  );
});

final sessionDetailProvider = FutureProvider.autoDispose.family<SessionDetail, String>((ref, id) async {
  return SessionDetail.fromJson((await _api(ref).get('/sessions/$id')).obj('session'));
});

final sessionSlotsProvider = FutureProvider.autoDispose.family<List<Slot>, String>((ref, id) async {
  final res = await _api(ref).get('/sessions/$id/slots');
  return [for (final s in res.objs('slots')) Slot.fromJson(s)];
});

final sessionReviewsProvider = FutureProvider.autoDispose.family<PageOf<Review>, String>((ref, id) async {
  return PageOf.fromJson(await _api(ref).get('/sessions/$id/reviews', query: {'limit': 10}), Review.fromJson);
});

class TutorProfile {
  const TutorProfile(this.tutor, this.sessions, {this.following});
  final Person tutor;
  final List<SessionCard> sessions;

  /// Null for guests and on your own profile.
  final bool? following;
}

final tutorProfileProvider = FutureProvider.autoDispose.family<TutorProfile, String>((ref, id) async {
  final res = await _api(ref).get('/tutors/$id');
  return TutorProfile(
    Person.fromJson(res.obj('tutor')),
    [for (final s in res.objs('sessions')) SessionCard.fromJson(s)],
    following: res['following'] is bool ? res['following'] as bool : null,
  );
});

/// Picture bytes behind the bearer token (avatars, shop items), kept while the app runs.
final imageBytesProvider = FutureProvider.family<Uint8List, String>((ref, url) => _api(ref).bytes(url));

// ---------------------------------------------------------------------------------------------
// Bookings and HiveCart

final bookingsProvider = FutureProvider.autoDispose.family<PageOf<Booking>, String>((ref, when) async {
  return PageOf.fromJson(await _api(ref).get('/bookings', query: {'when': when, 'limit': 50}), Booking.fromJson);
});

final bookingProvider = FutureProvider.autoDispose.family<Booking, String>((ref, id) async {
  return Booking.fromJson((await _api(ref).get('/bookings/$id')).obj('booking'));
});

final quoteProvider = FutureProvider.autoDispose.family<Quote, (String, String?)>((ref, key) async {
  final (slotId, voucherId) = key;
  return Quote.fromJson(await _api(ref).get('/bookings/quote', query: {'slotId': slotId, 'voucherItemId': voucherId}));
});

final cartProvider = FutureProvider.autoDispose<Cart>((ref) async {
  return Cart.fromJson((await _api(ref).get('/cart')).obj('cart'));
});

// ---------------------------------------------------------------------------------------------
// Wallet

class WalletPage {
  const WalletPage(this.wallet, this.options, this.pending);
  final WalletState wallet;
  final TopupOptions options;
  final List<Topup> pending;
}

final walletProvider = FutureProvider.autoDispose<WalletPage>((ref) async {
  final res = await _api(ref).get('/wallet');
  return WalletPage(
    WalletState.fromJson(res.obj('wallet')),
    TopupOptions.fromJson(res.obj('topups')),
    [for (final t in res.objs('pendingTopups')) Topup.fromJson(t)],
  );
});

final transactionsProvider = FutureProvider.autoDispose<PageOf<HoneyTx>>((ref) async {
  return PageOf.fromJson(await _api(ref).get('/wallet/transactions', query: {'limit': 30}), HoneyTx.fromJson);
});

final topupProvider = FutureProvider.autoDispose.family<Topup, String>((ref, reference) async {
  return Topup.fromJson((await _api(ref).get('/wallet/topups/$reference')).obj('topup'));
});

// ---------------------------------------------------------------------------------------------
// HiveChat and notifications

final conversationsProvider = FutureProvider.autoDispose<List<Conversation>>((ref) async {
  final res = await _api(ref).get('/conversations');
  return [for (final c in res.objs('conversations')) Conversation.fromJson(c)];
});

class NotificationsPage {
  const NotificationsPage(this.items, this.unreadCount);
  final List<NotificationItem> items;
  final int unreadCount;
}

final notificationsProvider = FutureProvider.autoDispose<NotificationsPage>((ref) async {
  final res = await _api(ref).get('/notifications', query: {'limit': 50});
  return NotificationsPage([for (final n in res.objs('items')) NotificationItem.fromJson(n)], res.integer('unreadCount'));
});

// ---------------------------------------------------------------------------------------------
// Missions, shop, inventory, leaderboard

final missionsProvider = FutureProvider.autoDispose<MissionsOverview>((ref) async {
  return MissionsOverview.fromJson(await _api(ref).get('/missions'));
});

class ShopPage {
  const ShopPage(this.points, this.level, this.items);
  final int points;
  final int level;
  final List<ShopItem> items;
}

final shopProvider = FutureProvider.autoDispose<ShopPage>((ref) async {
  final res = await _api(ref).get('/shop');
  return ShopPage(res.integer('points'), res.integer('level', 1), [for (final i in res.objs('items')) ShopItem.fromJson(i)]);
});

class Inventory {
  const Inventory(this.borders, this.badges, this.vouchers);
  final List<InventoryItem> borders;
  final List<InventoryItem> badges;
  final List<InventoryItem> vouchers;
}

final inventoryProvider = FutureProvider.autoDispose<Inventory>((ref) async {
  final res = await _api(ref).get('/inventory');
  List<InventoryItem> read(String key) => [for (final i in res.objs(key)) InventoryItem.fromJson(i)];
  return Inventory(read('borders'), read('badges'), read('vouchers'));
});

/// (board, role, sort, college).
typedef LeaderboardQuery = (String, String, String, String?);

final leaderboardProvider = FutureProvider.autoDispose.family<Leaderboard, LeaderboardQuery>((ref, q) async {
  final (board, role, sort, college) = q;
  return Leaderboard.fromJson(
    await _api(ref).get('/leaderboard', query: {'board': board, 'role': role, 'sort': sort, 'college': college, 'limit': 50}),
  );
});

/// The Hall of Fame: the past year's monthly champions, newest first.
final leaderboardSeasonsProvider = FutureProvider.autoDispose<List<Season>>((ref) async {
  final res = await _api(ref).get('/leaderboard/seasons', query: {'limit': 12});
  return [for (final s in res.objs('seasons')) Season.fromJson(s)];
});

// ---------------------------------------------------------------------------------------------
// Tutor

final tutorSummaryProvider = FutureProvider.autoDispose<TutorSummary>((ref) async {
  return TutorSummary.fromJson(await _api(ref).get('/tutor/summary'));
});

final ownSessionsProvider = FutureProvider.autoDispose<List<OwnSession>>((ref) async {
  final res = await _api(ref).get('/tutor/sessions');
  return [for (final s in res.objs('sessions')) OwnSession.fromJson(s)];
});

final ownSlotsProvider = FutureProvider.autoDispose.family<PageOf<OwnSlot>, String>((ref, when) async {
  return PageOf.fromJson(await _api(ref).get('/tutor/slots', query: {'when': when, 'limit': 50}), OwnSlot.fromJson);
});

class SlotBookings {
  const SlotBookings(this.slot, this.bookings);
  final Slot slot;
  final List<SlotBooking> bookings;
}

final slotBookingsProvider = FutureProvider.autoDispose.family<SlotBookings, String>((ref, slotId) async {
  final res = await _api(ref).get('/tutor/slots/$slotId/bookings');
  return SlotBookings(Slot.fromJson(res.obj('slot')), [for (final b in res.objs('bookings')) SlotBooking.fromJson(b)]);
});

final tutorLimitsProvider = FutureProvider.autoDispose<TutorLimits>((ref) async {
  return TutorLimits.fromJson(await _api(ref).get('/tutor/limits'));
});

class CashoutAccount {
  const CashoutAccount(this.gcash, this.rules);
  final GcashAccount? gcash;
  final CashoutRules rules;
}

final cashoutAccountProvider = FutureProvider.autoDispose<CashoutAccount>((ref) async {
  final res = await _api(ref).get('/cashouts/account');
  final g = res.optObj('gcash');
  return CashoutAccount(g == null ? null : GcashAccount(g.str('number'), g.str('name')), CashoutRules.fromJson(res.obj('rules')));
});

final cashoutsProvider = FutureProvider.autoDispose<PageOf<Cashout>>((ref) async {
  return PageOf.fromJson(await _api(ref).get('/cashouts', query: {'limit': 30}), Cashout.fromJson);
});
