import 'package:flutter/material.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'feed.dart';

/// The public API's views as typed Dart. Field names follow the server's JSON
/// (backend/src/modules/*/presenter.ts and the services' `…View` interfaces).

// ---------------------------------------------------------------------------------------------
// People

class Equipped {
  const Equipped({required this.itemId, required this.name, this.imageUrl});
  final String itemId;
  final String name;
  final String? imageUrl;

  static Equipped? maybe(Json? j) =>
      j == null ? null : Equipped(itemId: j.str('itemId'), name: j.str('name'), imageUrl: j.optStr('imageUrl'));
}

class TutorStats {
  const TutorStats({
    this.headline,
    this.skills = const [],
    this.categoryIds = const [],
    this.ratingAvg,
    this.ratingCount = 0,
    this.sessionsDone = 0,
    this.followerCount = 0,
    this.gcashNumber,
    this.gcashName,
  });

  final String? headline;
  final List<String> skills;
  final List<String> categoryIds;
  final double? ratingAvg;
  final int ratingCount;
  final int sessionsDone;
  final int followerCount;

  /// Only on the tutor's own account (`/me`).
  final String? gcashNumber;
  final String? gcashName;

  static TutorStats? maybe(Json? j) {
    if (j == null) return null;
    final gcash = j.optObj('gcash');
    return TutorStats(
      headline: j.optStr('headline'),
      skills: j.strs('skills'),
      categoryIds: j.strs('categoryIds'),
      ratingAvg: j.optNumber('ratingAvg'),
      ratingCount: j.integer('ratingCount'),
      sessionsDone: j.integer('sessionsDone'),
      followerCount: j.integer('followerCount'),
      gcashNumber: gcash?.optStr('number'),
      gcashName: gcash?.optStr('name'),
    );
  }
}

/// A person as anyone may see them: the shared [PublicUser] plus bee type, equipped border and
/// badge, and tutor stats.
class Person {
  const Person({required this.user, this.beeType = 'apprentice', this.border, this.badge, this.tutor});

  final PublicUser user;
  final String beeType;
  final Equipped? border;
  final Equipped? badge;
  final TutorStats? tutor;

  String get id => user.id;
  String get username => user.username;
  String get fullName => user.fullName;
  String get initials => user.initials;
  String? get avatarUrl => user.avatarUrl;
  int get level => user.level;
  bool get isTutor => user.isTutor;

  /// "BSIT · 3rd year".
  String get schoolLine {
    final parts = [
      if (user.course != null) user.course!,
      if (user.yearLevel != null) yearLabel(user.yearLevel!),
    ];
    return parts.join(' · ');
  }

  factory Person.fromJson(Json j) {
    final equipped = j.obj('equipped');
    return Person(
      user: PublicUser.fromJson(j),
      beeType: j.str('beeType', 'apprentice'),
      border: Equipped.maybe(equipped.optObj('border')),
      badge: Equipped.maybe(equipped.optObj('badge')),
      tutor: TutorStats.maybe(j.optObj('tutor')),
    );
  }

  static Person? maybe(Json? j) => j == null ? null : Person.fromJson(j);
}

String yearLabel(int year) => switch (year) {
  1 => '1st year',
  2 => '2nd year',
  3 => '3rd year',
  _ => '${year}th year',
};

class WalletState {
  const WalletState({required this.balance, required this.cashable, required this.cashoutHeld});
  final int balance;
  final int cashable;
  final int cashoutHeld;

  static const empty = WalletState(balance: 0, cashable: 0, cashoutHeld: 0);

  factory WalletState.fromJson(Json j) =>
      WalletState(balance: j.integer('balance'), cashable: j.integer('cashable'), cashoutHeld: j.integer('cashoutHeld'));
}

class TutorApplication {
  const TutorApplication({required this.status, this.submittedAt, this.reviewedAt, this.note});
  final String status;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final String? note;

  static TutorApplication? maybe(Json? j) => j == null
      ? null
      : TutorApplication(status: j.str('status'), submittedAt: j.date('submittedAt'), reviewedAt: j.date('reviewedAt'), note: j.optStr('note'));
}

/// The signed-in account (`SelfUser` from `/me` and sign-in).
class Me {
  const Me({
    required this.person,
    required this.status,
    required this.mustChangePassword,
    required this.wallet,
    required this.points,
    required this.xp,
    this.pointsEarned = 0,
    this.sessionsAttended = 0,
    this.studentId,
    this.email,
    this.referralCode,
    this.tutorApplication,
  });

  final Person person;
  final String status;
  final bool mustChangePassword;
  final WalletState wallet;
  final int points;
  final int xp;
  final int pointsEarned;
  final int sessionsAttended;
  final String? studentId;
  final String? email;
  final String? referralCode;
  final TutorApplication? tutorApplication;

  String get id => person.id;
  bool get isTutor => person.isTutor;

  Me copyWith({WalletState? wallet, int? points}) => Me(
    person: person,
    status: status,
    mustChangePassword: mustChangePassword,
    wallet: wallet ?? this.wallet,
    points: points ?? this.points,
    xp: xp,
    pointsEarned: pointsEarned,
    sessionsAttended: sessionsAttended,
    studentId: studentId,
    email: email,
    referralCode: referralCode,
    tutorApplication: tutorApplication,
  );

  factory Me.fromJson(Json j) => Me(
    person: Person.fromJson(j),
    status: j.str('status'),
    mustChangePassword: j.flag('mustChangePassword'),
    wallet: WalletState.fromJson(j.obj('wallet')),
    points: j.integer('points'),
    xp: j.integer('xp'),
    pointsEarned: j.integer('pointsEarned'),
    sessionsAttended: j.integer('sessionsAttended'),
    studentId: j.optStr('studentId'),
    email: j.optStr('email'),
    referralCode: j.optStr('referralCode'),
    tutorApplication: TutorApplication.maybe(j.optObj('tutorApplication')),
  );
}

// ---------------------------------------------------------------------------------------------
// Catalog

Color colorFromHex(String hex, [Color fallback = HiveColors.honey]) {
  final digits = hex.replaceFirst('#', '');
  final value = int.tryParse(digits.length == 6 ? 'FF$digits' : digits, radix: 16);
  return value == null ? fallback : Color(value);
}

/// Category icons are Material icon names chosen by the admin.
IconData categoryIcon(String name) => switch (name) {
  'code' => Icons.code_rounded,
  'calculate' => Icons.calculate_rounded,
  'science' => Icons.science_rounded,
  'translate' => Icons.translate_rounded,
  'palette' => Icons.palette_rounded,
  'business_center' => Icons.business_center_rounded,
  'music_note' => Icons.music_note_rounded,
  'sports' => Icons.sports_basketball_rounded,
  'book' || 'menu_book' => Icons.menu_book_rounded,
  'engineering' => Icons.engineering_rounded,
  'psychology' => Icons.psychology_rounded,
  'computer' => Icons.computer_rounded,
  _ => Icons.hexagon_rounded,
};

class Category {
  const Category({required this.id, required this.name, required this.icon, required this.color, this.description, this.slug = ''});
  final String id;
  final String slug;
  final String name;
  final String? description;
  final String icon;
  final Color color;

  factory Category.fromJson(Json j) => Category(
    id: j.str('id'),
    slug: j.str('slug'),
    name: j.str('name'),
    description: j.optStr('description'),
    icon: j.str('icon', 'hexagon'),
    color: colorFromHex(j.str('color')),
  );
}

/// "4:20 – 5:20 PM" on the Manila clock: AM or PM once when both ends share it, else
/// "11:30 AM – 12:30 PM".
String timeRange(DateTime start, DateTime end) {
  final from = HiveFormat.time(start);
  final to = HiveFormat.time(end);
  final half = to.substring(to.length - 2);
  return from.endsWith(half) ? '${from.substring(0, from.length - 3)} – $to' : '$from – $to';
}

/// "1 hr", "1 hr 30 min", "45 min".
String durationLabel(Duration d) {
  final minutes = d.inMinutes;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return [if (h > 0) '$h hr', if (m > 0 || h == 0) '$m min'].join(' ');
}

class Slot {
  const Slot({
    required this.id,
    required this.sessionId,
    required this.startsAt,
    required this.endsAt,
    required this.mode,
    required this.capacity,
    required this.seatsLeft,
    required this.full,
    required this.status,
    this.topic,
    this.description,
    this.priceHoney,
    this.venue,
    this.liveStartedAt,
  });

  final String id;
  final String sessionId;
  final DateTime startsAt;
  final DateTime endsAt;

  /// The topic's title. Each open time is one topic of the session.
  final String? topic;

  /// What the topic covers.
  final String? description;

  /// What this topic costs. Null only from a server that prices whole sessions: use the
  /// session's price then (see [priceOr]).
  final int? priceHoney;
  final String mode;
  final String? venue;
  final int capacity;
  final int seatsLeft;
  final bool full;
  final String status;
  final DateTime? liveStartedAt;

  bool get online => mode == 'online';
  bool get live => status == 'live';

  int priceOr(int sessionPrice) => priceHoney ?? sessionPrice;

  /// "Sat, Dec 12 · 2:00 PM – 3:00 PM".
  String get when => '${HiveFormat.calendarDay(HiveFormat.manilaYmd(startsAt))} · ${HiveFormat.time(startsAt)} – ${HiveFormat.time(endsAt)}';

  String get where => online ? 'Online' : (venue ?? 'Face to face');

  /// "4:20 – 5:20 PM" (see [timeRange]).
  String get hours => timeRange(startsAt, endsAt);

  factory Slot.fromJson(Json j) => Slot(
    id: j.str('id'),
    sessionId: j.str('sessionId'),
    startsAt: j.date('startsAt') ?? DateTime.now(),
    endsAt: j.date('endsAt') ?? DateTime.now(),
    topic: j.optStr('topic'),
    description: j.optStr('description'),
    priceHoney: j.optInt('priceHoney'),
    mode: j.str('mode', 'online'),
    venue: j.optStr('venue'),
    capacity: j.integer('capacity', 1),
    seatsLeft: j.integer('seatsLeft'),
    full: j.flag('full'),
    status: j.str('status'),
    liveStartedAt: j.date('liveStartedAt'),
  );

  static Slot? maybe(Json? j) => j == null ? null : Slot.fromJson(j);
}

class TutorCard {
  const TutorCard({
    required this.id,
    required this.fullName,
    required this.initials,
    this.avatarUrl,
    this.beeType = 'forager',
    this.course,
    this.yearLevel,
    this.ratingAvg,
    this.ratingCount = 0,
    this.sessionsDone = 0,
    this.followerCount = 0,
  });

  final String id;
  final String fullName;
  final String initials;
  final String? avatarUrl;
  final String beeType;
  final String? course;
  final int? yearLevel;
  final double? ratingAvg;
  final int ratingCount;
  final int sessionsDone;
  final int followerCount;

  TutorCard withFollowerCount(int count) => TutorCard(
    id: id,
    fullName: fullName,
    initials: initials,
    avatarUrl: avatarUrl,
    beeType: beeType,
    course: course,
    yearLevel: yearLevel,
    ratingAvg: ratingAvg,
    ratingCount: ratingCount,
    sessionsDone: sessionsDone,
    followerCount: count,
  );

  factory TutorCard.fromJson(Json j) => TutorCard(
    id: j.str('id'),
    fullName: j.str('fullName', 'Tutor'),
    initials: j.str('initials', '?'),
    avatarUrl: j.optStr('avatarUrl'),
    beeType: j.str('beeType', 'forager'),
    course: j.optStr('course'),
    yearLevel: j.optInt('yearLevel'),
    ratingAvg: j.optNumber('ratingAvg'),
    ratingCount: j.integer('ratingCount'),
    sessionsDone: j.integer('sessionsDone'),
    followerCount: j.integer('followerCount'),
  );
}

class CategoryRef {
  const CategoryRef({required this.id, required this.name, required this.color, required this.icon});
  final String id;
  final String name;
  final Color color;
  final String icon;

  factory CategoryRef.fromJson(Json j) =>
      CategoryRef(id: j.str('id'), name: j.str('name'), color: colorFromHex(j.str('color')), icon: j.str('icon', 'hexagon'));
}

class SessionCard {
  const SessionCard({
    required this.id,
    required this.title,
    required this.priceHoney,
    required this.skills,
    required this.category,
    required this.tutor,
    this.ratingAvg,
    this.ratingCount = 0,
    this.completedCount = 0,
    this.nextSlot,
    this.cover,
  });

  final String id;
  final String title;
  final int priceHoney;
  final List<String> skills;
  final CategoryRef category;
  final double? ratingAvg;
  final int ratingCount;
  final int completedCount;
  final TutorCard tutor;
  final Slot? nextSlot;

  /// The first picture's card-sized copy, for lists.
  final String? cover;

  SessionCard withFollowerCount(int count) => SessionCard(
    id: id,
    title: title,
    priceHoney: priceHoney,
    skills: skills,
    category: category,
    tutor: tutor.withFollowerCount(count),
    ratingAvg: ratingAvg,
    ratingCount: ratingCount,
    completedCount: completedCount,
    nextSlot: nextSlot,
    cover: cover,
  );

  factory SessionCard.fromJson(Json j) => SessionCard(
    id: j.str('id'),
    title: j.str('title'),
    priceHoney: j.integer('priceHoney'),
    skills: j.strs('skills'),
    category: CategoryRef.fromJson(j.obj('category')),
    ratingAvg: j.optNumber('ratingAvg'),
    ratingCount: j.integer('ratingCount'),
    completedCount: j.integer('completedCount'),
    tutor: TutorCard.fromJson(j.obj('tutor')),
    nextSlot: Slot.maybe(j.optObj('nextSlot')),
    cover: j.optStr('cover'),
  );
}

class SessionDetail {
  const SessionDetail({
    required this.id,
    required this.title,
    required this.description,
    required this.priceHoney,
    required this.skills,
    required this.category,
    required this.tutor,
    this.ratingAvg,
    this.ratingCount = 0,
    this.completedCount = 0,
    this.images = const [],
    this.reactions = ReactionSummary.empty,
    this.following,
  });

  final String id;
  final String title;
  final String description;
  final int priceHoney;
  final List<String> skills;
  final CategoryRef category;
  final double? ratingAvg;
  final int ratingCount;
  final int completedCount;
  final Person tutor;
  final List<SessionPicture> images;
  final ReactionSummary reactions;

  /// Null for guests and on your own session.
  final bool? following;

  factory SessionDetail.fromJson(Json j) => SessionDetail(
    id: j.str('id'),
    title: j.str('title'),
    description: j.str('description'),
    priceHoney: j.integer('priceHoney'),
    skills: j.strs('skills'),
    category: CategoryRef.fromJson(j.obj('category')),
    ratingAvg: j.optNumber('ratingAvg'),
    ratingCount: j.integer('ratingCount'),
    completedCount: j.integer('completedCount'),
    tutor: Person.fromJson(j.obj('tutor')),
    images: SessionPicture.list(j),
    reactions: ReactionSummary.fromJson(j.obj('reactions')),
    following: j['following'] is bool ? j['following'] as bool : null,
  );
}

class Review {
  const Review({required this.id, required this.rating, required this.comment, required this.helpfulCount, this.learner, this.createdAt});
  final String id;
  final Person? learner;
  final int rating;
  final String comment;
  final int helpfulCount;
  final DateTime? createdAt;

  factory Review.fromJson(Json j) => Review(
    id: j.str('id'),
    learner: Person.maybe(j.optObj('learner')),
    rating: j.integer('rating'),
    comment: j.str('comment'),
    helpfulCount: j.integer('helpfulCount'),
    createdAt: j.date('createdAt'),
  );
}

// ---------------------------------------------------------------------------------------------
// Bookings and HiveCart

class Voucher {
  const Voucher({required this.id, required this.name, this.code, this.percentOff, this.honeyOff, this.discountHoney});

  /// The inventory item's ID (what `voucherItemId` takes).
  final String id;
  final String name;
  final String? code;
  final int? percentOff;
  final int? honeyOff;

  /// What it takes off this price (quote and cart only).
  final int? discountHoney;

  String get terms => percentOff != null ? '$percentOff% off' : (honeyOff != null ? '${HiveFormat.honey(honeyOff!)} off' : name);

  factory Voucher.fromJson(Json j) => Voucher(
    id: j.str('id'),
    name: j.str('name', 'Voucher'),
    code: j.optStr('code'),
    percentOff: j.optInt('percentOff'),
    honeyOff: j.optInt('honeyOff'),
    discountHoney: j.optInt('discountHoney'),
  );

  static Voucher? maybe(Json? j) => j == null ? null : Voucher.fromJson(j);
}

class Problem {
  const Problem(this.code, this.message);
  final String code;
  final String message;

  static Problem? maybe(Json? j) => j == null ? null : Problem(j.str('code'), j.str('message'));
}

class Booking {
  const Booking({
    required this.id,
    required this.status,
    required this.priceHoney,
    required this.discountHoney,
    required this.paidHoney,
    required this.startsAt,
    required this.endsAt,
    required this.sessionId,
    required this.sessionTitle,
    required this.canCancel,
    required this.canReview,
    this.escrow = '',
    this.voucher,
    this.slot,
    this.sessionDescription = '',
    this.sessionSkills = const [],
    this.category,
    this.picture,
    this.tutor,
    this.cancelDeadline,
    this.cancelledBy,
    this.cancelReason,
    this.cancelledAt,
    this.declinedAt,
    this.completedAt,
    this.reviewRating,
    this.reviewComment,
    this.createdAt,
  });

  final String id;
  final String status;
  final String escrow;
  final int priceHoney;
  final int discountHoney;
  final int paidHoney;
  final Voucher? voucher;
  final DateTime startsAt;
  final DateTime endsAt;
  final Slot? slot;
  final String sessionId;
  final String sessionTitle;
  final String sessionDescription;
  final List<String> sessionSkills;

  /// The session's hive and its first picture: null from a server that doesn't send them yet,
  /// and [picture] is null for a session without pictures.
  final CategoryRef? category;
  final SessionPicture? picture;
  final Person? tutor;
  final bool canCancel;
  final DateTime? cancelDeadline;
  final String? cancelledBy;
  final String? cancelReason;
  final DateTime? cancelledAt;
  final DateTime? declinedAt;
  final DateTime? completedAt;
  final int? reviewRating;
  final String? reviewComment;
  final bool canReview;
  final DateTime? createdAt;

  factory Booking.fromJson(Json j) {
    final cancel = j.obj('cancel');
    final review = j.optObj('review');
    final session = j.obj('session');
    final category = session.optObj('category');
    final picture = session.optObj('picture');
    return Booking(
      id: j.str('id'),
      status: j.str('status'),
      escrow: j.str('escrow'),
      priceHoney: j.integer('priceHoney'),
      discountHoney: j.integer('discountHoney'),
      paidHoney: j.integer('paidHoney'),
      voucher: Voucher.maybe(j.optObj('voucher')),
      startsAt: j.date('startsAt') ?? DateTime.now(),
      endsAt: j.date('endsAt') ?? DateTime.now(),
      slot: Slot.maybe(j.optObj('slot')),
      sessionId: session.str('id'),
      sessionTitle: session.str('title', 'Session'),
      sessionDescription: session.str('description'),
      sessionSkills: session.strs('skills'),
      category: category == null ? null : CategoryRef.fromJson(category),
      picture: picture == null ? null : SessionPicture.fromJson(picture),
      tutor: Person.maybe(j.optObj('tutor')),
      canCancel: cancel.flag('allowed'),
      cancelDeadline: cancel.date('deadline'),
      cancelledBy: j.optStr('cancelledBy'),
      cancelReason: j.optStr('cancelReason'),
      cancelledAt: j.date('cancelledAt'),
      declinedAt: j.date('declinedAt'),
      completedAt: j.date('completedAt'),
      reviewRating: review?.optInt('rating'),
      reviewComment: review?.optStr('comment'),
      canReview: j.flag('canReview'),
      createdAt: j.date('createdAt'),
    );
  }
}

/// The checkout sheet (`GET /bookings/quote`).
class Quote {
  const Quote({
    required this.slot,
    required this.sessionTitle,
    required this.priceHoney,
    required this.discountHoney,
    required this.paidHoney,
    required this.balance,
    required this.balanceAfter,
    required this.shortBy,
    required this.canBook,
    required this.vouchers,
    this.voucher,
    this.problem,
    this.cancelDeadline,
  });

  final Slot slot;
  final String sessionTitle;
  final int priceHoney;
  final Voucher? voucher;
  final int discountHoney;
  final int paidHoney;
  final int balance;
  final int balanceAfter;
  final int shortBy;
  final bool canBook;
  final Problem? problem;
  final List<Voucher> vouchers;
  final DateTime? cancelDeadline;

  factory Quote.fromJson(Json j) => Quote(
    slot: Slot.fromJson(j.obj('slot')),
    sessionTitle: j.obj('session').str('title'),
    priceHoney: j.integer('priceHoney'),
    voucher: Voucher.maybe(j.optObj('voucher')),
    discountHoney: j.integer('discountHoney'),
    paidHoney: j.integer('paidHoney'),
    balance: j.integer('balance'),
    balanceAfter: j.integer('balanceAfter'),
    shortBy: j.integer('shortBy'),
    canBook: j.flag('canBook'),
    problem: Problem.maybe(j.optObj('problem')),
    vouchers: [for (final v in j.objs('vouchers')) Voucher.fromJson(v)],
    cancelDeadline: j.date('cancelDeadline'),
  );
}

class CartItem {
  const CartItem({
    required this.id,
    required this.priceHoney,
    required this.discountHoney,
    required this.paidHoney,
    this.slot,
    this.sessionId,
    this.sessionTitle,
    this.tutor,
    this.voucher,
    this.problem,
  });

  final String id;
  final Slot? slot;
  final String? sessionId;
  final String? sessionTitle;
  final Person? tutor;
  final Voucher? voucher;
  final int priceHoney;
  final int discountHoney;
  final int paidHoney;
  final Problem? problem;

  factory CartItem.fromJson(Json j) {
    final session = j.optObj('session');
    return CartItem(
      id: j.str('id'),
      slot: Slot.maybe(j.optObj('slot')),
      sessionId: session?.str('id'),
      sessionTitle: session?.str('title'),
      tutor: Person.maybe(j.optObj('tutor')),
      voucher: Voucher.maybe(j.optObj('voucher')),
      priceHoney: j.integer('priceHoney'),
      discountHoney: j.integer('discountHoney'),
      paidHoney: j.integer('paidHoney'),
      problem: Problem.maybe(j.optObj('problem')),
    );
  }
}

class Cart {
  const Cart({required this.items, required this.payableTotalHoney, required this.balance, required this.shortBy});
  final List<CartItem> items;
  final int payableTotalHoney;
  final int balance;
  final int shortBy;

  static const empty = Cart(items: [], payableTotalHoney: 0, balance: 0, shortBy: 0);

  List<CartItem> get payable => [for (final i in items) if (i.problem == null) i];

  factory Cart.fromJson(Json j) => Cart(
    items: [for (final i in j.objs('items')) CartItem.fromJson(i)],
    payableTotalHoney: j.integer('payableTotalHoney'),
    balance: j.integer('balance'),
    shortBy: j.integer('shortBy'),
  );
}

// ---------------------------------------------------------------------------------------------
// Wallet, top-ups, cash-outs

class TopupPack {
  const TopupPack(this.pesos, this.honey);
  final int pesos;
  final int honey;
}

class TopupOptions {
  const TopupOptions({
    required this.available,
    required this.honeyPer100Pesos,
    required this.minPesos,
    required this.maxPesos,
    required this.stepPesos,
    required this.packs,
  });

  final bool available;
  final int honeyPer100Pesos;
  final int minPesos;
  final int maxPesos;
  final int stepPesos;
  final List<TopupPack> packs;

  /// The Honey a top-up of [pesos] gives (whole Honey, rounded down as the server does).
  int honeyFor(int pesos) => pesos * honeyPer100Pesos ~/ 100;

  String? problemWith(int pesos) {
    if (pesos < minPesos) return 'The smallest top-up is ${HiveFormat.pesos(minPesos)}.';
    if (pesos > maxPesos) return 'The largest top-up is ${HiveFormat.pesos(maxPesos)}.';
    if (pesos % stepPesos != 0) return 'Top up in steps of ${HiveFormat.pesos(stepPesos)}.';
    return null;
  }

  factory TopupOptions.fromJson(Json j) => TopupOptions(
    available: j.flag('available'),
    honeyPer100Pesos: j.integer('honeyPer100Pesos', 95),
    minPesos: j.integer('minPesos', 100),
    maxPesos: j.integer('maxPesos', 5000),
    stepPesos: j.integer('stepPesos', 20),
    packs: [for (final p in j.objs('packs')) TopupPack(p.integer('pesos'), p.integer('honey'))],
  );
}

class Topup {
  const Topup({
    required this.reference,
    required this.pesos,
    required this.honey,
    required this.status,
    this.checkoutUrl,
    this.expiresAt,
    this.createdAt,
    this.honeyAddedAt,
    this.failureReason,
  });

  final String reference;
  final num pesos;
  final int honey;

  /// awaiting_gcash · honey_added · failed · expired (backend/src/models/payment.ts).
  final String status;
  final String? checkoutUrl;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final DateTime? honeyAddedAt;
  final String? failureReason;

  bool get waiting => status == 'awaiting_gcash';
  bool get paid => status == 'honey_added';

  factory Topup.fromJson(Json j) => Topup(
    reference: j.str('reference'),
    pesos: j['pesos'] is num ? j['pesos'] as num : 0,
    honey: j.integer('honey'),
    status: j.str('status'),
    checkoutUrl: j.optStr('checkoutUrl'),
    expiresAt: j.date('expiresAt'),
    createdAt: j.date('createdAt'),
    honeyAddedAt: j.date('honeyAddedAt'),
    failureReason: j.optStr('failureReason'),
  );
}

class HoneyTx {
  const HoneyTx({required this.id, required this.type, required this.amount, required this.balanceAfter, this.note, this.createdAt});
  final String id;
  final String type;
  final int amount;
  final int balanceAfter;
  final String? note;
  final DateTime? createdAt;

  String get label => switch (type) {
    'topup' => 'GCash top-up',
    'booking_payment' => 'Booked a session',
    'booking_refund' => 'Refund',
    'earning' => 'Session earnings',
    'cashout_hold' => 'Cash-out requested',
    'cashout_paid' => 'Cash-out sent',
    'cashout_returned' => 'Cash-out returned',
    'admin_adjust' => 'Correction by SkillHive',
    'opening_balance' => 'Balance from SkillHive 1.0',
    _ => type,
  };

  factory HoneyTx.fromJson(Json j) => HoneyTx(
    id: j.str('id'),
    type: j.str('type'),
    amount: j.integer('amount'),
    balanceAfter: j.integer('balanceAfter'),
    note: j.optStr('note'),
    createdAt: j.date('createdAt'),
  );
}

class Cashout {
  const Cashout({
    required this.id,
    required this.honey,
    required this.pesos,
    required this.gcashNumber,
    required this.gcashName,
    required this.payoutDate,
    required this.status,
    this.gcashReference,
    this.receiptUrl,
    this.paidAt,
    this.rejectReason,
    this.createdAt,
  });

  final String id;
  final int honey;
  final num pesos;
  final String gcashNumber;
  final String gcashName;
  final String payoutDate;

  /// requested · paid · rejected.
  final String status;
  final String? gcashReference;
  final String? receiptUrl;
  final DateTime? paidAt;
  final String? rejectReason;
  final DateTime? createdAt;

  factory Cashout.fromJson(Json j) {
    final gcash = j.obj('gcash');
    return Cashout(
      id: j.str('id'),
      honey: j.integer('honey'),
      pesos: j['pesos'] is num ? j['pesos'] as num : 0,
      gcashNumber: gcash.str('number'),
      gcashName: gcash.str('name'),
      payoutDate: j.str('payoutDate'),
      status: j.str('status'),
      gcashReference: j.optStr('gcashReference'),
      receiptUrl: j.optStr('receiptUrl'),
      paidAt: j.date('paidAt'),
      rejectReason: j.optStr('rejectReason'),
      createdAt: j.date('createdAt'),
    );
  }
}

class CashoutRules {
  const CashoutRules({required this.minHoney, required this.pesosPerHoney, required this.saturdayCutoff, required this.payoutDateIfRequestedNow});
  final int minHoney;
  final double pesosPerHoney;
  final String saturdayCutoff;
  final String payoutDateIfRequestedNow;

  factory CashoutRules.fromJson(Json j) => CashoutRules(
    minHoney: j.integer('minHoney', 100),
    pesosPerHoney: j.number('pesosPerHoney', 1),
    saturdayCutoff: j.str('saturdayCutoff', '23:59'),
    payoutDateIfRequestedNow: j.str('payoutDateIfRequestedNow'),
  );
}

class GcashAccount {
  const GcashAccount(this.number, this.name);
  final String number;
  final String name;
}

/// "Your hive": `GET /tutor/summary`.
class TutorSummary {
  const TutorSummary({
    required this.wallet,
    required this.incomingHoney,
    required this.pendingCount,
    required this.pendingHoney,
    required this.rules,
    required this.canRequest,
    this.nextPayoutDate,
    this.nextPayoutHoney = 0,
    this.nextPayoutPesos = 0,
    this.followerCount = 0,
  });

  final WalletState wallet;
  final int incomingHoney;
  final String? nextPayoutDate;
  final int nextPayoutHoney;
  final num nextPayoutPesos;
  final int pendingCount;
  final int pendingHoney;
  final CashoutRules rules;
  final bool canRequest;
  final int followerCount;

  factory TutorSummary.fromJson(Json j) {
    final next = j.optObj('nextPayout');
    final pending = j.obj('pendingCashouts');
    final cashout = j.obj('cashout');
    return TutorSummary(
      wallet: WalletState.fromJson(j.obj('wallet')),
      incomingHoney: j.integer('incomingHoney'),
      nextPayoutDate: next?.optStr('date'),
      nextPayoutHoney: next?.integer('honey') ?? 0,
      nextPayoutPesos: next?['pesos'] is num ? next!['pesos'] as num : 0,
      pendingCount: pending.integer('count'),
      pendingHoney: pending.integer('honey'),
      rules: CashoutRules.fromJson(cashout),
      canRequest: cashout.flag('canRequest'),
      followerCount: j.integer('followerCount'),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// HiveChat

class LastMessage {
  const LastMessage({required this.senderId, required this.kind, required this.preview, this.at});
  final String senderId;
  final String kind;
  final String preview;
  final DateTime? at;
}

class Conversation {
  const Conversation({
    required this.id,
    required this.type,
    required this.title,
    required this.online,
    required this.unread,
    this.withPerson,
    this.lastMessage,
  });

  final String id;

  /// direct · support.
  final String type;
  final Person? withPerson;
  final String title;
  final bool online;
  final LastMessage? lastMessage;
  final int unread;

  bool get support => type == 'support';

  Conversation copyWith({int? unread, bool? online, LastMessage? lastMessage}) => Conversation(
    id: id,
    type: type,
    title: title,
    online: online ?? this.online,
    unread: unread ?? this.unread,
    withPerson: withPerson,
    lastMessage: lastMessage ?? this.lastMessage,
  );

  factory Conversation.fromJson(Json j) {
    final last = j.optObj('lastMessage');
    return Conversation(
      id: j.str('id'),
      type: j.str('type', 'direct'),
      withPerson: Person.maybe(j.optObj('with')),
      title: j.str('title'),
      online: j.flag('online'),
      unread: j.integer('unread'),
      lastMessage: last == null
          ? null
          : LastMessage(senderId: last.str('senderId'), kind: last.str('kind'), preview: last.str('preview'), at: last.date('at')),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Missions, shop, inventory, leaderboard

class LevelProgress {
  const LevelProgress({required this.level, required this.xp, required this.levelXp, required this.maxLevel, required this.points, this.nextLevelXp});
  final int level;
  final int xp;
  final int levelXp;
  final int? nextLevelXp;
  final int maxLevel;
  final int points;

  double get fraction {
    final next = nextLevelXp;
    if (next == null || next <= levelXp) return 1;
    return ((xp - levelXp) / (next - levelXp)).clamp(0, 1).toDouble();
  }

  /// "340 / 600 XP" or "Top level".
  String get label => nextLevelXp == null ? 'Top level · ${HiveFormat.count(xp)} XP' : '${HiveFormat.count(xp)} / ${HiveFormat.count(nextLevelXp!)} XP';

  factory LevelProgress.fromJson(Json j) => LevelProgress(
    level: j.integer('level', 1),
    xp: j.integer('xp'),
    levelXp: j.integer('levelXp'),
    nextLevelXp: j.optInt('nextLevelXp'),
    maxLevel: j.integer('maxLevel', 10),
    points: j.integer('points'),
  );
}

class Mission {
  const Mission({
    required this.id,
    required this.title,
    required this.period,
    required this.target,
    required this.count,
    required this.rewardPoints,
    required this.rewardXp,
    required this.completed,
    required this.claimed,
    this.key = '',
    this.event = '',
    this.resetsAt,
  });

  final String id;
  final String title;

  /// "daily-login"; admins name the missions they add.
  final String key;

  /// What counts toward it: login, booking_made, message_sent... (empty from servers before 2.2).
  final String event;

  /// daily · weekly.
  final String period;
  final int target;
  final int count;
  final int rewardPoints;
  final int rewardXp;
  final bool completed;
  final bool claimed;
  final DateTime? resetsAt;

  bool get claimable => completed && !claimed;

  factory Mission.fromJson(Json j) => Mission(
    id: j.str('id'),
    title: j.str('title'),
    key: j.str('key'),
    event: j.str('event'),
    period: j.str('period', 'daily'),
    target: j.integer('target', 1),
    count: j.integer('count'),
    rewardPoints: j.integer('rewardPoints'),
    rewardXp: j.integer('rewardXp'),
    completed: j.flag('completed'),
    claimed: j.flag('claimed'),
    resetsAt: j.date('resetsAt'),
  );
}

/// Days in a row the user opened SkillHive, and which days of this week (Monday first).
class Streak {
  const Streak({required this.days, required this.today, required this.week});
  final int days;

  /// Today counts already.
  final bool today;
  final List<bool> week;

  factory Streak.fromJson(Json j) {
    final week = j['week'] is List ? [for (final d in j['week'] as List) d == true] : const <bool>[];
    return Streak(days: j.integer('days'), today: j.flag('today'), week: [for (var i = 0; i < 7; i++) i < week.length && week[i]]);
  }
}

class MissionsOverview {
  const MissionsOverview({required this.progress, required this.claimable, required this.missions, this.streak});
  final LevelProgress progress;
  final int claimable;
  final List<Mission> missions;

  /// Null from servers before 2.2, or while no daily login mission is on.
  final Streak? streak;

  factory MissionsOverview.fromJson(Json j) => MissionsOverview(
    progress: LevelProgress.fromJson(j.obj('progress')),
    claimable: j.integer('claimable'),
    missions: [for (final m in j.objs('missions')) Mission.fromJson(m)],
    streak: j.optObj('streak') == null ? null : Streak.fromJson(j.obj('streak')),
  );
}

String describeVoucher(Json? v) {
  if (v == null) return '';
  final percent = v.optInt('percentOff');
  final honey = v.optInt('honeyOff');
  return percent != null ? '$percent% off a session' : (honey != null ? '${HiveFormat.honey(honey)} off a session' : '');
}

class ShopItem {
  const ShopItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.pricePoints,
    required this.minLevel,
    required this.locked,
    required this.affordable,
    required this.owned,
    this.description,
    this.imageUrl,
    this.voucherTerms = '',
  });

  final String id;

  /// border · badge · voucher.
  final String kind;
  final String name;
  final String? description;
  final String? imageUrl;
  final int pricePoints;
  final int minLevel;
  final String voucherTerms;
  final bool locked;
  final bool affordable;
  final bool owned;

  factory ShopItem.fromJson(Json j) => ShopItem(
    id: j.str('id'),
    kind: j.str('kind'),
    name: j.str('name'),
    description: j.optStr('description'),
    imageUrl: j.optStr('imageUrl'),
    pricePoints: j.integer('pricePoints'),
    minLevel: j.integer('minLevel', 1),
    voucherTerms: describeVoucher(j.optObj('voucher')),
    locked: j.flag('locked'),
    affordable: j.flag('affordable'),
    owned: j.flag('owned'),
  );
}

class InventoryItem {
  const InventoryItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.status,
    required this.equipped,
    this.imageUrl,
    this.voucherTerms = '',
    this.usedAt,
    this.acquiredAt,
  });

  final String id;
  final String kind;
  final String name;
  final String? imageUrl;
  final String status;
  final bool equipped;
  final String voucherTerms;
  final DateTime? usedAt;
  final DateTime? acquiredAt;

  factory InventoryItem.fromJson(Json j) => InventoryItem(
    id: j.str('id'),
    kind: j.str('kind'),
    name: j.str('name'),
    imageUrl: j.optStr('imageUrl'),
    status: j.str('status'),
    equipped: j.flag('equipped'),
    voucherTerms: describeVoucher(j.optObj('voucher')),
    usedAt: j.date('usedAt'),
    acquiredAt: j.date('acquiredAt'),
  );
}

class LeaderboardEntry {
  const LeaderboardEntry({required this.rank, required this.person, required this.value});
  final int rank;
  final Person person;
  final num value;

  factory LeaderboardEntry.fromJson(Json j) =>
      LeaderboardEntry(rank: j.integer('rank'), person: Person.fromJson(j.obj('user')), value: j['value'] is num ? j['value'] as num : 0);
}

class Leaderboard {
  const Leaderboard({
    required this.board,
    required this.role,
    required this.sort,
    required this.entries,
    required this.meValue,
    required this.meInBoard,
    required this.colleges,
    this.college,
    this.meRank,
    this.periodFrom,
    this.periodTo,
  });

  final String board;
  final String role;
  final String sort;
  final String? college;
  final List<LeaderboardEntry> entries;
  final int? meRank;
  final num meValue;

  /// Whether you can be on this board at all (a Student isn't on the Tutors board).
  final bool meInBoard;
  final List<String> colleges;

  /// The month being ranked (the Hive only): the season.
  final DateTime? periodFrom;
  final DateTime? periodTo;

  factory Leaderboard.fromJson(Json j) {
    final me = j.obj('me');
    final period = j.optObj('period');
    return Leaderboard(
      periodFrom: period?.date('from'),
      periodTo: period?.date('to'),
      board: j.str('board', 'hive'),
      role: j.str('role', 'learner'),
      sort: j.str('sort', 'points'),
      college: j.optStr('college'),
      entries: [for (final e in j.objs('entries')) LeaderboardEntry.fromJson(e)],
      meRank: me.optInt('rank'),
      meValue: me['value'] is num ? me['value'] as num : 0,
      meInBoard: me.flag('inBoard'),
      colleges: j.strs('colleges'),
    );
  }
}

/// A season's champion: points earned (Students) or sessions taught (Tutors) in the month.
class SeasonChampion {
  const SeasonChampion({required this.person, required this.value});
  final Person person;
  final num value;

  static SeasonChampion? maybe(Json? j) =>
      j == null ? null : SeasonChampion(person: Person.fromJson(j.obj('user')), value: j['value'] is num ? j['value'] as num : 0);
}

/// A past month in the Hall of Fame, with its top Student and top Tutor.
class Season {
  const Season({required this.month, this.student, this.tutor});

  /// "2026-11".
  final String month;
  final SeasonChampion? student;
  final SeasonChampion? tutor;

  static const monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  /// "November 2026".
  String get label {
    final parts = month.split('-');
    final m = parts.length == 2 ? int.tryParse(parts[1]) : null;
    return m == null || m < 1 || m > 12 ? month : '${monthNames[m - 1]} ${parts[0]}';
  }

  factory Season.fromJson(Json j) =>
      Season(month: j.str('month'), student: SeasonChampion.maybe(j.optObj('student')), tutor: SeasonChampion.maybe(j.optObj('tutor')));
}

// ---------------------------------------------------------------------------------------------
// Tutor

class OwnSession {
  const OwnSession({
    required this.id,
    required this.title,
    required this.description,
    required this.skills,
    required this.priceHoney,
    required this.categoryId,
    required this.active,
    this.ratingAvg,
    this.ratingCount = 0,
    this.completedCount = 0,
    this.upcomingSlotCount = 0,
    this.nextSlot,
    this.images = const [],
    this.reactions = ReactionSummary.empty,
    this.postedAt,
  });

  final String id;
  final String title;
  final String description;
  final List<String> skills;
  final int priceHoney;
  final String categoryId;
  final bool active;
  final double? ratingAvg;
  final int ratingCount;
  final int completedCount;
  final int upcomingSlotCount;
  final Slot? nextSlot;
  final List<SessionPicture> images;
  final ReactionSummary reactions;

  /// When it was last posted to the feed; null until its first time opens.
  final DateTime? postedAt;

  factory OwnSession.fromJson(Json j) => OwnSession(
    id: j.str('id'),
    title: j.str('title'),
    description: j.str('description'),
    skills: j.strs('skills'),
    priceHoney: j.integer('priceHoney'),
    categoryId: j.str('categoryId'),
    active: j.flag('active', true),
    ratingAvg: j.optNumber('ratingAvg'),
    ratingCount: j.integer('ratingCount'),
    completedCount: j.integer('completedCount'),
    upcomingSlotCount: j.integer('upcomingSlotCount'),
    nextSlot: Slot.maybe(j.optObj('nextSlot')),
    images: SessionPicture.list(j),
    reactions: ReactionSummary.fromJson(j.obj('reactions')),
    postedAt: j.date('postedAt'),
  );
}

class OwnSlot {
  const OwnSlot({required this.slot, required this.bookedCount, required this.sessionId, required this.sessionTitle, required this.priceHoney});
  final Slot slot;
  final int bookedCount;
  final String sessionId;
  final String sessionTitle;

  /// This topic's price.
  final int priceHoney;

  String get id => slot.id;

  factory OwnSlot.fromJson(Json j) {
    final session = j.obj('session');
    return OwnSlot(
      slot: Slot.fromJson(j),
      bookedCount: j.integer('bookedCount'),
      sessionId: session.str('id'),
      sessionTitle: session.str('title'),
      priceHoney: j.optInt('priceHoney') ?? session.integer('priceHoney'),
    );
  }
}

class SlotBooking {
  const SlotBooking({required this.id, required this.status, required this.priceHoney, this.learner, this.createdAt});
  final String id;
  final String status;
  final Person? learner;
  final int priceHoney;
  final DateTime? createdAt;

  factory SlotBooking.fromJson(Json j) => SlotBooking(
    id: j.str('id'),
    status: j.str('status'),
    learner: Person.maybe(j.optObj('learner')),
    priceHoney: j.integer('priceHoney'),
    createdAt: j.date('createdAt'),
  );
}

class SeatTier {
  const SeatTier(this.maxSeats, this.nextLevel, this.nextSeats);
  final int maxSeats;
  final int? nextLevel;
  final int? nextSeats;

  factory SeatTier.fromJson(Json j) {
    final next = j.optObj('next');
    return SeatTier(j.integer('maxSeats', 1), next?.optInt('level'), next?.optInt('maxSeats'));
  }

  String? get hint => nextLevel == null ? null : 'Reach level $nextLevel to open $nextSeats seats.';
}

/// `GET /tutor/limits`.
class TutorLimits {
  const TutorLimits({
    required this.online,
    required this.faceToFace,
    required this.minMinutes,
    required this.maxMinutes,
    required this.maxDaysAhead,
    required this.maxPerRequest,
  });

  final SeatTier online;
  final SeatTier faceToFace;
  final int minMinutes;
  final int maxMinutes;
  final int maxDaysAhead;
  final int maxPerRequest;

  factory TutorLimits.fromJson(Json j) {
    final seats = j.obj('seats');
    final slot = j.obj('slot');
    return TutorLimits(
      online: SeatTier.fromJson(seats.obj('online')),
      faceToFace: SeatTier.fromJson(seats.obj('faceToFace')),
      minMinutes: slot.integer('minMinutes', 15),
      maxMinutes: slot.integer('maxMinutes', 240),
      maxDaysAhead: slot.integer('maxDaysAhead', 90),
      maxPerRequest: slot.integer('maxPerRequest', 20),
    );
  }
}

/// A way into a live call (`call` from go-live and join).
class CallAccess {
  const CallAccess({required this.url, required this.token, required this.roomName, required this.role});
  final String url;
  final String token;
  final String roomName;

  /// tutor · learner.
  final String role;

  bool get isTutor => role == 'tutor';

  static CallAccess? maybe(Json? j) =>
      j == null ? null : CallAccess(url: j.str('url'), token: j.str('token'), roomName: j.str('roomName'), role: j.str('role', 'learner'));
}
