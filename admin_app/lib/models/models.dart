import 'package:skillhive_core/skillhive_core.dart';

/// The admin API's views, as typed Dart. Field names follow the server's JSON.

class PersonRef {
  const PersonRef({required this.id, required this.username, required this.fullName});
  final String id;
  final String username;
  final String fullName;

  factory PersonRef.fromJson(Json j) => PersonRef(id: j.str('id'), username: j.str('username'), fullName: j.str('fullName', 'Unknown'));
}

class WalletState {
  const WalletState({required this.balance, required this.cashable, required this.cashoutHeld});
  final int balance;
  final int cashable;
  final int cashoutHeld;

  factory WalletState.fromJson(Json j) =>
      WalletState(balance: j.integer('balance'), cashable: j.integer('cashable'), cashoutHeld: j.integer('cashoutHeld'));
}

/// A student, tutor or admin account (`AdminUserView` / `AdminUserDetail`).
class AdminUser {
  const AdminUser({
    required this.profile,
    required this.status,
    required this.wallet,
    required this.points,
    required this.xp,
    required this.mustChangePassword,
    this.studentId,
    this.email,
    this.lastLoginAt,
    this.online = false,
    this.createdAt,
    this.referralCode,
    this.tutorHeadline,
    this.tutorRating,
    this.tutorRatingCount = 0,
    this.sessionsDone = 0,
    this.followerCount = 0,
    this.sessionsAttended = 0,
    this.gcashNumber,
    this.gcashName,
    this.tutorApplicationStatus,
    this.referredBy,
    this.stats,
  });

  final PublicUser profile;
  final String status;
  final WalletState wallet;
  final int points;
  final int xp;
  final bool mustChangePassword;
  final String? studentId;
  final String? email;
  final DateTime? lastLoginAt;
  final bool online;
  final DateTime? createdAt;
  final String? referralCode;
  final String? tutorHeadline;
  final double? tutorRating;
  final int tutorRatingCount;
  final int sessionsDone;

  /// Learners following this tutor (FEED_PLAN F2).
  final int followerCount;
  final int sessionsAttended;
  final String? gcashNumber;
  final String? gcashName;
  final String? tutorApplicationStatus;
  final PublicUser? referredBy;

  /// Only on the detail view.
  final Json? stats;

  String get id => profile.id;
  String get fullName => profile.fullName;
  String get username => profile.username;
  bool get active => status == 'active';

  String get roleLabel {
    if (profile.roles.contains('admin')) return 'Admin';
    if (profile.roles.contains('tutor')) return 'Tutor';
    return 'Learner';
  }

  factory AdminUser.fromJson(Json j) {
    final tutor = j.optObj('tutor');
    final gcash = tutor?.optObj('gcash');
    return AdminUser(
      profile: PublicUser.fromJson(j),
      status: j.str('status', 'active'),
      wallet: WalletState.fromJson(j.obj('wallet')),
      points: j.integer('points'),
      xp: j.integer('xp'),
      mustChangePassword: j.flag('mustChangePassword'),
      studentId: j.optStr('studentId'),
      email: j.optStr('email'),
      lastLoginAt: j.date('lastLoginAt'),
      online: j.flag('online'),
      createdAt: j.date('createdAt'),
      referralCode: j.optStr('referralCode'),
      tutorHeadline: tutor?.optStr('headline'),
      tutorRating: tutor?.optNumber('ratingAvg'),
      tutorRatingCount: tutor?.integer('ratingCount') ?? 0,
      sessionsDone: tutor?.integer('sessionsDone') ?? 0,
      followerCount: tutor?.integer('followerCount') ?? 0,
      sessionsAttended: j.integer('sessionsAttended'),
      gcashNumber: gcash?.optStr('number'),
      gcashName: gcash?.optStr('name'),
      tutorApplicationStatus: j.optObj('tutorApplication')?.optStr('status'),
      referredBy: PublicUser.maybe(j.optObj('referredBy')),
      stats: j.optObj('stats'),
    );
  }
}

class HoneyTx {
  const HoneyTx({required this.id, required this.type, required this.amount, required this.balanceAfter, this.note, this.createdAt});
  final String id;
  final String type;
  final int amount;
  final int balanceAfter;
  final String? note;
  final DateTime? createdAt;

  factory HoneyTx.fromJson(Json j) => HoneyTx(
    id: j.str('id'),
    type: j.str('type'),
    amount: j.integer('amount'),
    balanceAfter: j.integer('balanceAfter'),
    note: j.optStr('note'),
    createdAt: j.date('createdAt'),
  );
}

// ---------------------------------------------------------------------------------------------
// Sign-ups and the roster

class RosterEntry {
  const RosterEntry({
    required this.id,
    required this.studentId,
    required this.fullName,
    required this.active,
    this.course,
    this.yearLevel,
    this.college,
    this.section,
    this.updatedAt,
  });

  final String id;
  final String studentId;
  final String fullName;
  final bool active;
  final String? course;
  final int? yearLevel;
  final String? college;
  final String? section;
  final DateTime? updatedAt;

  String get courseYear => [?course, if (yearLevel != null) 'Year $yearLevel'].join(' · ');

  factory RosterEntry.fromJson(Json j) => RosterEntry(
    id: j.str('id'),
    studentId: j.str('studentId'),
    fullName: j.str('fullName'),
    active: j.flag('active', true),
    course: j.optStr('course'),
    yearLevel: j.optInt('yearLevel'),
    college: j.optStr('college'),
    section: j.optStr('section'),
    updatedAt: j.date('updatedAt'),
  );

  static RosterEntry? maybe(Json? j) => j == null ? null : RosterEntry.fromJson(j);
}

class RosterMatch {
  const RosterMatch({required this.rosterId, required this.score, required this.reasons, this.roster});
  final String rosterId;
  final int score;
  final List<String> reasons;
  final RosterEntry? roster;

  factory RosterMatch.fromJson(Json j) => RosterMatch(
    rosterId: j.str('rosterId'),
    score: j.integer('score'),
    reasons: j.strs('reasons'),
    roster: RosterEntry.maybe(j.optObj('roster')),
  );
}

class Registration {
  const Registration({
    required this.id,
    required this.studentId,
    required this.fullName,
    required this.username,
    required this.wantsToTutor,
    required this.bestScore,
    required this.strongMatch,
    required this.status,
    this.course,
    this.yearLevel,
    this.college,
    this.email,
    this.referralCode,
    this.idPhotoUrl,
    this.topMatch,
    this.linkedRosterId,
    this.reviewNote,
    this.reviewedAt,
    this.createdAt,
    this.matches = const [],
    this.linkedRoster,
    this.usernameTaken = false,
    this.studentIdRegistered = false,
    this.referrer,
  });

  final String id;
  final String studentId;
  final String fullName;
  final String username;
  final bool wantsToTutor;
  final int bestScore;
  final bool strongMatch;
  final String status;
  final String? course;
  final int? yearLevel;
  final String? college;
  final String? email;
  final String? referralCode;
  final String? idPhotoUrl;
  final RosterMatch? topMatch;
  final String? linkedRosterId;
  final String? reviewNote;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  // Detail only.
  final List<RosterMatch> matches;
  final RosterEntry? linkedRoster;
  final bool usernameTaken;
  final bool studentIdRegistered;
  final PersonRef? referrer;

  bool get pending => status == 'pending';
  String get courseYear => [?course, if (yearLevel != null) 'Year $yearLevel'].join(' · ');

  factory Registration.fromJson(Json j) {
    final conflicts = j.obj('conflicts');
    final review = j.obj('review');
    final referrer = j.optObj('referrer');
    return Registration(
      id: j.str('id'),
      studentId: j.str('studentId'),
      fullName: j.str('fullName'),
      username: j.str('username'),
      wantsToTutor: j.flag('wantsToTutor'),
      bestScore: j.integer('bestScore'),
      strongMatch: j.flag('strongMatch'),
      status: j.str('status'),
      course: j.optStr('course'),
      yearLevel: j.optInt('yearLevel'),
      college: j.optStr('college'),
      email: j.optStr('email'),
      referralCode: j.optStr('referralCode'),
      idPhotoUrl: j.optStr('idPhotoUrl'),
      topMatch: j.optObj('topMatch') == null ? null : RosterMatch.fromJson(j.obj('topMatch')),
      linkedRosterId: j.optStr('linkedRosterId'),
      reviewNote: review.optStr('note'),
      reviewedAt: review.date('at'),
      createdAt: j.date('createdAt'),
      matches: [for (final m in j.objs('matches')) RosterMatch.fromJson(m)],
      linkedRoster: RosterEntry.maybe(j.optObj('linkedRoster')),
      usernameTaken: conflicts.flag('usernameTaken'),
      studentIdRegistered: conflicts.flag('studentIdRegistered'),
      referrer: referrer == null ? null : PersonRef.fromJson(referrer),
    );
  }
}

class ApprovalBatch {
  const ApprovalBatch({required this.id, required this.approvedCount, required this.isLatest, this.createdAt, this.undoneAt});
  final String id;
  final int approvedCount;
  final bool isLatest;
  final DateTime? createdAt;
  final DateTime? undoneAt;

  factory ApprovalBatch.fromJson(Json j) => ApprovalBatch(
    id: j.str('id'),
    approvedCount: j.integer('approvedCount'),
    isLatest: j.flag('isLatest'),
    createdAt: j.date('createdAt'),
    undoneAt: j.date('undoneAt'),
  );
}

class RosterImportReport {
  const RosterImportReport({
    required this.dryRun,
    required this.rows,
    required this.created,
    required this.updated,
    required this.unchanged,
    required this.deactivated,
    required this.rematched,
    required this.errors,
  });

  final bool dryRun;
  final int rows;
  final int created;
  final int updated;
  final int unchanged;
  final int deactivated;
  final int rematched;
  final List<({int line, String message})> errors;

  factory RosterImportReport.fromJson(Json j) => RosterImportReport(
    dryRun: j.flag('dryRun'),
    rows: j.integer('rows'),
    created: j.integer('created'),
    updated: j.integer('updated'),
    unchanged: j.integer('unchanged'),
    deactivated: j.integer('deactivated'),
    rematched: j.integer('rematched'),
    errors: [for (final e in j.objs('errors')) (line: e.integer('line'), message: e.str('message'))],
  );
}

class TutorApplication {
  const TutorApplication({
    required this.user,
    required this.status,
    required this.skills,
    required this.categories,
    this.studentId,
    this.sessionsAttended = 0,
    this.headline,
    this.about,
    this.submittedAt,
    this.reviewNote,
  });

  final PublicUser user;
  final String status;
  final List<String> skills;
  final List<String> categories;
  final String? studentId;
  final int sessionsAttended;
  final String? headline;
  final String? about;
  final DateTime? submittedAt;
  final String? reviewNote;

  factory TutorApplication.fromJson(Json j) {
    final user = j.obj('user');
    return TutorApplication(
      user: PublicUser.fromJson(user),
      status: j.str('status'),
      skills: j.strs('skills'),
      categories: [for (final c in j.objs('categories')) c.str('name')],
      studentId: user.optStr('studentId'),
      sessionsAttended: user.integer('sessionsAttended'),
      headline: j.optStr('headline'),
      about: j.optStr('about'),
      submittedAt: j.date('submittedAt'),
      reviewNote: j.obj('review').optStr('note'),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Money

class Topup {
  const Topup({
    required this.reference,
    required this.pesos,
    required this.honey,
    required this.status,
    required this.user,
    this.createdAt,
    this.expiresAt,
    this.honeyAddedAt,
    this.failureReason,
    this.intentId,
    this.paymentId,
    this.livemode,
    this.lastCheckedAt,
  });

  final String reference;
  final double pesos;
  final int honey;
  final String status;
  final PersonRef user;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final DateTime? honeyAddedAt;
  final String? failureReason;
  final String? intentId;
  final String? paymentId;
  final bool? livemode;
  final DateTime? lastCheckedAt;

  factory Topup.fromJson(Json j) {
    final pm = j.obj('paymongo');
    return Topup(
      reference: j.str('reference'),
      pesos: j.number('pesos'),
      honey: j.integer('honey'),
      status: j.str('status'),
      user: PersonRef.fromJson(j.obj('user')),
      createdAt: j.date('createdAt'),
      expiresAt: j.date('expiresAt'),
      honeyAddedAt: j.date('honeyAddedAt'),
      failureReason: j.optStr('failureReason'),
      intentId: pm.optStr('intentId'),
      paymentId: pm.optStr('paymentId'),
      livemode: pm['livemode'] is bool ? pm['livemode'] as bool : null,
      lastCheckedAt: j.date('lastCheckedAt'),
    );
  }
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
    required this.tutor,
    required this.due,
    required this.overdue,
    this.gcashReference,
    this.receiptUrl,
    this.paidAt,
    this.rejectReason,
    this.rejectedAt,
    this.createdAt,
  });

  final String id;
  final int honey;
  final double pesos;
  final String gcashNumber;
  final String gcashName;
  final String payoutDate;
  final String status;
  final PersonRef tutor;
  final bool due;
  final bool overdue;
  final String? gcashReference;
  final String? receiptUrl;
  final DateTime? paidAt;
  final String? rejectReason;
  final DateTime? rejectedAt;
  final DateTime? createdAt;

  bool get requested => status == 'requested';

  factory Cashout.fromJson(Json j) {
    final gcash = j.obj('gcash');
    return Cashout(
      id: j.str('id'),
      honey: j.integer('honey'),
      pesos: j.number('pesos'),
      gcashNumber: gcash.str('number'),
      gcashName: gcash.str('name'),
      payoutDate: j.str('payoutDate'),
      status: j.str('status'),
      tutor: PersonRef.fromJson(j.obj('tutor')),
      due: j.flag('due'),
      overdue: j.flag('overdue'),
      gcashReference: j.optStr('gcashReference'),
      receiptUrl: j.optStr('receiptUrl'),
      paidAt: j.date('paidAt'),
      rejectReason: j.optStr('rejectReason'),
      rejectedAt: j.date('rejectedAt'),
      createdAt: j.date('createdAt'),
    );
  }
}

class MoneyBucket {
  const MoneyBucket({required this.count, required this.honey, required this.pesos});
  final int count;
  final int honey;
  final double pesos;

  factory MoneyBucket.fromJson(Json j) => MoneyBucket(count: j.integer('count'), honey: j.integer('honey'), pesos: j.number('pesos'));
}

class CashoutSummary {
  const CashoutSummary({required this.today, required this.due, required this.overdue, required this.byPayoutDate});
  final String today;
  final MoneyBucket due;
  final MoneyBucket overdue;
  final List<({String payoutDate, MoneyBucket bucket})> byPayoutDate;

  factory CashoutSummary.fromJson(Json j) => CashoutSummary(
    today: j.str('today'),
    due: MoneyBucket.fromJson(j.obj('due')),
    overdue: MoneyBucket.fromJson(j.obj('overdue')),
    byPayoutDate: [for (final b in j.objs('byPayoutDate')) (payoutDate: b.str('payoutDate'), bucket: MoneyBucket.fromJson(b))],
  );
}

// ---------------------------------------------------------------------------------------------
// Dashboard and analytics

class Attention {
  const Attention({
    this.pendingRegistrations = 0,
    this.strongMatches = 0,
    this.pendingTutorApplications = 0,
    this.cashoutsDue = 0,
    this.cashoutsOverdue = 0,
    this.unreadSupport = 0,
  });

  final int pendingRegistrations;
  final int strongMatches;
  final int pendingTutorApplications;
  final int cashoutsDue;
  final int cashoutsOverdue;
  final int unreadSupport;

  factory Attention.fromJson(Json j) => Attention(
    pendingRegistrations: j.integer('pendingRegistrations'),
    strongMatches: j.integer('strongMatches'),
    pendingTutorApplications: j.integer('pendingTutorApplications'),
    cashoutsDue: j.integer('cashoutsDue'),
    cashoutsOverdue: j.integer('cashoutsOverdue'),
    unreadSupport: j.integer('unreadSupport'),
  );
}

class Dashboard {
  const Dashboard({
    required this.attention,
    required this.cashouts,
    required this.awaitingTopups,
    required this.liveSessions,
    required this.users,
    required this.today,
    this.generatedAt,
  });

  final Attention attention;
  final CashoutSummary cashouts;
  final int awaitingTopups;
  final int liveSessions;
  final Json users;
  final Json today;
  final DateTime? generatedAt;

  factory Dashboard.fromJson(Json j) => Dashboard(
    attention: Attention.fromJson(j.obj('attention')),
    cashouts: CashoutSummary.fromJson(j.obj('cashouts')),
    awaitingTopups: j.obj('topups').integer('awaiting'),
    liveSessions: j.obj('live').integer('sessions'),
    users: j.obj('users'),
    today: j.obj('today'),
    generatedAt: j.date('generatedAt'),
  );
}

class DayPoint {
  const DayPoint({
    required this.date,
    required this.newUsers,
    required this.bookings,
    required this.completedSessions,
    required this.topupPesos,
    required this.honeyIssued,
    required this.cashoutPesos,
  });

  final String date;
  final int newUsers;
  final int bookings;
  final int completedSessions;
  final double topupPesos;
  final int honeyIssued;
  final double cashoutPesos;

  factory DayPoint.fromJson(Json j) => DayPoint(
    date: j.str('date'),
    newUsers: j.integer('newUsers'),
    bookings: j.integer('bookings'),
    completedSessions: j.integer('completedSessions'),
    topupPesos: j.number('topupPesos'),
    honeyIssued: j.integer('honeyIssued'),
    cashoutPesos: j.number('cashoutPesos'),
  );
}

class Analytics {
  const Analytics({
    required this.from,
    required this.to,
    required this.days,
    required this.totals,
    required this.daily,
    required this.topTutors,
    required this.topCategories,
    required this.topSessions,
  });

  final String from;
  final String to;
  final int days;
  final Json totals;
  final List<DayPoint> daily;
  final List<Json> topTutors;
  final List<Json> topCategories;
  final List<Json> topSessions;

  factory Analytics.fromJson(Json j) {
    final range = j.obj('range');
    return Analytics(
      from: range.str('from'),
      to: range.str('to'),
      days: range.integer('days'),
      totals: j.obj('totals'),
      daily: [for (final d in j.objs('daily')) DayPoint.fromJson(d)],
      topTutors: j.objs('topTutors'),
      topCategories: j.objs('topCategories'),
      topSessions: j.objs('topSessions'),
    );
  }
}

class AuditEntry {
  const AuditEntry({required this.id, required this.action, this.actor, this.targetKind, this.details, this.ip, this.createdAt});
  final String id;
  final String action;
  final PersonRef? actor;
  final String? targetKind;
  final Object? details;
  final String? ip;
  final DateTime? createdAt;

  factory AuditEntry.fromJson(Json j) {
    final actor = j.optObj('actor');
    return AuditEntry(
      id: j.str('id'),
      action: j.str('action'),
      actor: actor == null ? null : PersonRef.fromJson(actor),
      targetKind: j.obj('target').optStr('kind'),
      details: j['details'],
      ip: j.optStr('ip'),
      createdAt: j.date('createdAt'),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Live rooms

class LiveRoom {
  const LiveRoom({
    required this.slotId,
    required this.sessionTitle,
    required this.mode,
    required this.bookedCount,
    required this.overtime,
    required this.participantsError,
    this.tutor,
    this.venue,
    this.startsAt,
    this.endsAt,
    this.liveStartedAt,
    this.participants,
  });

  final String slotId;
  final String sessionTitle;
  final String mode;
  final int bookedCount;
  final bool overtime;
  final bool participantsError;
  final PublicUser? tutor;
  final String? venue;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? liveStartedAt;
  final List<({String name, String role})>? participants;

  bool get online => mode == 'online';

  factory LiveRoom.fromJson(Json j) {
    final slot = j.obj('slot');
    final people = j['participants'];
    return LiveRoom(
      slotId: slot.str('id'),
      sessionTitle: j.obj('session').str('title'),
      mode: slot.str('mode', 'online'),
      bookedCount: j.integer('bookedCount'),
      overtime: j.flag('overtime'),
      participantsError: j.flag('participantsError'),
      tutor: PublicUser.maybe(j.optObj('tutor')),
      venue: slot.optStr('venue'),
      startsAt: slot.date('startsAt'),
      endsAt: slot.date('endsAt'),
      liveStartedAt: slot.date('liveStartedAt'),
      participants: people is List ? [for (final p in j.objs('participants')) (name: p.str('name'), role: p.str('role'))] : null,
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Catalog

class Category {
  const Category({
    required this.id,
    required this.slug,
    required this.name,
    required this.icon,
    required this.color,
    required this.sortOrder,
    required this.active,
    required this.sessionCount,
    required this.featuredCount,
    this.description,
  });

  final String id;
  final String slug;
  final String name;
  final String icon;
  final String color;
  final int sortOrder;
  final bool active;
  final int sessionCount;
  final int featuredCount;
  final String? description;

  factory Category.fromJson(Json j) => Category(
    id: j.str('id'),
    slug: j.str('slug'),
    name: j.str('name'),
    icon: j.str('icon', 'hexagon'),
    color: j.str('color', '#F7A21B'),
    sortOrder: j.integer('sortOrder'),
    active: j.flag('active', true),
    sessionCount: j.integer('sessionCount'),
    featuredCount: j.integer('featuredCount'),
    description: j.optStr('description'),
  );
}

class FeaturedPick {
  const FeaturedPick({
    required this.id,
    required this.categoryId,
    required this.categoryName,
    required this.sortOrder,
    required this.active,
    required this.showing,
    this.tutor,
    this.startsAt,
    this.endsAt,
  });

  final String id;
  final String categoryId;
  final String categoryName;
  final int sortOrder;
  final bool active;
  final bool showing;
  final PublicUser? tutor;
  final DateTime? startsAt;
  final DateTime? endsAt;

  factory FeaturedPick.fromJson(Json j) => FeaturedPick(
    id: j.str('id'),
    categoryId: j.str('categoryId'),
    categoryName: j.str('categoryName'),
    sortOrder: j.integer('sortOrder'),
    active: j.flag('active', true),
    showing: j.flag('showing'),
    tutor: PublicUser.maybe(j.optObj('tutor')),
    startsAt: j.date('startsAt'),
    endsAt: j.date('endsAt'),
  );
}

class ShopItem {
  const ShopItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.pricePoints,
    required this.minLevel,
    required this.active,
    required this.sortOrder,
    required this.sold,
    this.description,
    this.imageUrl,
    this.percentOff,
    this.honeyOff,
    this.code,
  });

  final String id;
  final String kind;
  final String name;
  final int pricePoints;
  final int minLevel;
  final bool active;
  final int sortOrder;
  final int sold;
  final String? description;
  final String? imageUrl;
  final int? percentOff;
  final int? honeyOff;
  final String? code;

  String get voucherTerms => percentOff != null ? '$percentOff% off' : (honeyOff != null ? '$honeyOff Honey off' : '');

  factory ShopItem.fromJson(Json j) {
    final v = j.obj('voucher');
    return ShopItem(
      id: j.str('id'),
      kind: j.str('kind'),
      name: j.str('name'),
      pricePoints: j.integer('pricePoints'),
      minLevel: j.integer('minLevel', 1),
      active: j.flag('active', true),
      sortOrder: j.integer('sortOrder'),
      sold: j.integer('sold'),
      description: j.optStr('description'),
      imageUrl: j.optStr('imageUrl'),
      percentOff: v.optInt('percentOff'),
      honeyOff: v.optInt('honeyOff'),
      code: v.optStr('code'),
    );
  }
}

class Mission {
  const Mission({
    required this.id,
    required this.key,
    required this.title,
    required this.period,
    required this.event,
    required this.target,
    required this.rewardPoints,
    required this.rewardXp,
    required this.audience,
    required this.active,
    required this.sortOrder,
  });

  final String id;
  final String key;
  final String title;
  final String period;
  final String event;
  final int target;
  final int rewardPoints;
  final int rewardXp;
  final String audience;
  final bool active;
  final int sortOrder;

  factory Mission.fromJson(Json j) => Mission(
    id: j.str('id'),
    key: j.str('key'),
    title: j.str('title'),
    period: j.str('period'),
    event: j.str('event'),
    target: j.integer('target', 1),
    rewardPoints: j.integer('rewardPoints'),
    rewardXp: j.integer('rewardXp'),
    audience: j.str('audience', 'all'),
    active: j.flag('active', true),
    sortOrder: j.integer('sortOrder'),
  );
}

// ---------------------------------------------------------------------------------------------
// Support and announcements

class SupportChat {
  const SupportChat({required this.id, required this.unread, this.student, this.studentId, this.online = false, this.lastMessage, this.lastActivityAt});
  final String id;
  final int unread;
  final PublicUser? student;
  final String? studentId;
  final bool online;
  final ({bool fromSupport, String preview, DateTime? at})? lastMessage;
  final DateTime? lastActivityAt;

  factory SupportChat.fromJson(Json j) {
    final student = j.optObj('student');
    final last = j.optObj('lastMessage');
    return SupportChat(
      id: j.str('id'),
      unread: j.integer('unread'),
      student: PublicUser.maybe(student),
      studentId: student?.optStr('studentId'),
      online: student?.flag('online') ?? false,
      lastMessage: last == null ? null : (fromSupport: last.flag('fromSupport'), preview: last.str('preview'), at: last.date('at')),
      lastActivityAt: j.date('lastActivityAt'),
    );
  }
}

class Announcement {
  const Announcement({required this.id, required this.title, required this.body, required this.audience, required this.recipientCount, this.college, this.createdAt});
  final String id;
  final String title;
  final String body;
  final String audience;
  final int recipientCount;
  final String? college;
  final DateTime? createdAt;

  factory Announcement.fromJson(Json j) => Announcement(
    id: j.str('id'),
    title: j.str('title'),
    body: j.str('body'),
    audience: j.str('audience', 'all'),
    recipientCount: j.integer('recipientCount'),
    college: j.optStr('college'),
    createdAt: j.date('createdAt'),
  );
}

// ---------------------------------------------------------------------------------------------
// What learners write and tutors show (FEED_PLAN F7, F9)

/// A review as the admin sees it (`AdminReviewView`): shown or hidden, with its session and tutor.
class AdminReview {
  const AdminReview({
    required this.id,
    required this.learner,
    required this.rating,
    required this.comment,
    required this.helpfulCount,
    required this.sessionId,
    required this.sessionTitle,
    required this.tutorId,
    required this.tutorName,
    required this.hidden,
    this.hiddenAt,
    this.hiddenReason,
    this.createdAt,
  });

  final String id;
  final PublicUser? learner;
  final int rating;
  final String comment;
  final int helpfulCount;
  final String sessionId;
  final String sessionTitle;
  final String tutorId;
  final String tutorName;
  final bool hidden;
  final DateTime? hiddenAt;
  final String? hiddenReason;
  final DateTime? createdAt;

  String get learnerName => learner?.fullName ?? 'Deleted account';

  factory AdminReview.fromJson(Json j) => AdminReview(
    id: j.str('id'),
    learner: PublicUser.maybe(j.optObj('learner')),
    rating: j.integer('rating'),
    comment: j.str('comment'),
    helpfulCount: j.integer('helpfulCount'),
    sessionId: j.obj('session').str('id'),
    sessionTitle: j.obj('session').str('title', 'Removed session'),
    tutorId: j.obj('tutor').str('id'),
    tutorName: j.obj('tutor').str('fullName', 'Unknown'),
    hidden: j.flag('hidden'),
    hiddenAt: j.date('hiddenAt'),
    hiddenReason: j.optStr('hiddenReason'),
    createdAt: j.date('createdAt'),
  );
}

/// A session picture, newest first on the Pictures page (`AdminPictureView`).
class AdminPicture {
  const AdminPicture({
    required this.id,
    required this.cardUrl,
    required this.fullUrl,
    required this.width,
    required this.height,
    required this.sessionId,
    required this.sessionTitle,
    required this.sessionActive,
    required this.tutorId,
    required this.tutorName,
    this.color,
    this.addedAt,
  });

  final String id;
  final String cardUrl;
  final String fullUrl;
  final int width;
  final int height;
  final String? color;
  final String sessionId;
  final String sessionTitle;
  final bool sessionActive;
  final String tutorId;
  final String tutorName;
  final DateTime? addedAt;

  factory AdminPicture.fromJson(Json j) => AdminPicture(
    id: j.str('id'),
    cardUrl: j.str('cardUrl'),
    fullUrl: j.str('fullUrl'),
    width: j.integer('width', 1),
    height: j.integer('height', 1),
    color: j.optStr('color'),
    sessionId: j.obj('session').str('id'),
    sessionTitle: j.obj('session').str('title'),
    sessionActive: j.obj('session').flag('active', true),
    tutorId: j.obj('tutor').str('id'),
    tutorName: j.obj('tutor').str('fullName', 'Unknown'),
    addedAt: j.date('addedAt'),
  );
}
