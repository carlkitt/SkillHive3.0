import 'package:flutter/material.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'models.dart';

/// The feed on Home, follows, reactions and session pictures (docs/FEED_PLAN.md). Field names
/// follow the server's JSON (backend/src/modules/social and catalog/presenter.ts).

// ---------------------------------------------------------------------------------------------
// Reactions

/// Facebook-style reactions; no Angry (criticism belongs in reviews).
enum ReactionKind {
  like('👍', 'Like', Color(0xFF2F6FED)),
  love('❤️', 'Love', Color(0xFFE5484D)),
  haha('😆', 'Haha', Color(0xFFD9900B)),
  wow('😮', 'Wow', Color(0xFFD9900B)),
  sad('😢', 'Sad', Color(0xFFD9900B));

  const ReactionKind(this.emoji, this.label, this.color);

  final String emoji;
  final String label;

  /// The label's colour on the button once chosen (as Facebook colours it).
  final Color color;

  static ReactionKind? parse(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }
}

/// A session's reaction counts, its three most-used reactions, and the viewer's own.
class ReactionSummary {
  const ReactionSummary({required this.counts, this.mine});

  static const empty = ReactionSummary(counts: {});

  final Map<ReactionKind, int> counts;
  final ReactionKind? mine;

  int get total => counts.values.fold(0, (a, b) => a + b);

  /// Most used first; ties keep the list order (Like first), as the server does.
  List<ReactionKind> get top {
    final used = [for (final k in ReactionKind.values) if ((counts[k] ?? 0) > 0) k];
    used.sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    return used.take(3).toList();
  }

  /// The summary after the viewer picks [kind] (or removes theirs, with null), worked out here so
  /// the card changes at once; the server's answer replaces it.
  ReactionSummary withMine(ReactionKind? kind) {
    final next = {...counts};
    if (mine != null) next[mine!] = ((next[mine!] ?? 0) - 1).clamp(0, 1 << 31);
    if (kind != null) next[kind] = (next[kind] ?? 0) + 1;
    return ReactionSummary(counts: next, mine: kind);
  }

  factory ReactionSummary.fromJson(Json j) {
    final counts = j.obj('counts');
    return ReactionSummary(
      counts: {for (final k in ReactionKind.values) k: counts.integer(k.name)},
      mine: ReactionKind.parse(j.optStr('mine')),
    );
  }
}

/// One person who reacted ("Who reacted").
class Reactor {
  const Reactor({required this.user, required this.kind});
  final Person user;
  final ReactionKind kind;

  factory Reactor.fromJson(Json j) => Reactor(user: Person.fromJson(j.obj('user')), kind: ReactionKind.parse(j.optStr('kind')) ?? ReactionKind.like);
}

// ---------------------------------------------------------------------------------------------
// Pictures

/// A session picture: a card-sized copy for the feed and lists, a full one for the viewer.
class SessionPicture {
  const SessionPicture({required this.id, required this.cardUrl, required this.fullUrl, required this.width, required this.height, required this.color});

  final String id;
  final String cardUrl;
  final String fullUrl;
  final int width;
  final int height;

  /// Its main colour, painted while it loads.
  final Color color;

  double get aspectRatio => height <= 0 || width <= 0 ? 1 : width / height;

  factory SessionPicture.fromJson(Json j) => SessionPicture(
    id: j.str('id'),
    cardUrl: j.str('cardUrl'),
    fullUrl: j.str('fullUrl'),
    width: j.integer('width', 1),
    height: j.integer('height', 1),
    color: colorFromHex(j.str('color', '#E4E4EC')),
  );

  static List<SessionPicture> list(Json j, [String key = 'images']) => [for (final p in j.objs(key)) SessionPicture.fromJson(p)];
}

// ---------------------------------------------------------------------------------------------
// Follows

class FollowState {
  const FollowState({required this.tutorId, required this.following, required this.notify, required this.followerCount});

  final String tutorId;
  final bool following;

  /// False: following, but muted.
  final bool notify;
  final int followerCount;

  factory FollowState.fromJson(Json j) => FollowState(
    tutorId: j.str('tutorId'),
    following: j.flag('following'),
    notify: j.flag('notify'),
    followerCount: j.integer('followerCount'),
  );
}

/// A tutor I follow (Profile → Following).
class FollowingEntry {
  const FollowingEntry({required this.tutor, required this.notify, this.followedAt});
  final TutorCard tutor;
  final bool notify;
  final DateTime? followedAt;

  FollowingEntry copyWith({bool? notify}) => FollowingEntry(tutor: tutor, notify: notify ?? this.notify, followedAt: followedAt);

  factory FollowingEntry.fromJson(Json j) =>
      FollowingEntry(tutor: TutorCard.fromJson(j.obj('tutor')), notify: j.flag('notify', true), followedAt: j.date('followedAt'));
}

// ---------------------------------------------------------------------------------------------
// The feed

/// Why a card is in the feed: the session was posted, or got new times.
class FeedPost {
  const FeedPost({required this.isNew, required this.at, required this.newTimes});

  /// True: "posted a new session"; false: "added 3 new times".
  final bool isNew;
  final DateTime? at;
  final int newTimes;

  String get label => isNew ? 'posted a new session' : 'added $newTimes new ${newTimes == 1 ? 'time' : 'times'}';

  factory FeedPost.fromJson(Json j) => FeedPost(isNew: j.str('kind') != 'new_times', at: j.date('at'), newTimes: j.integer('newTimes'));
}

/// One post: a session card with its pictures, open times, reactions and top review.
class FeedItem {
  const FeedItem({
    required this.session,
    required this.description,
    required this.descriptionTruncated,
    required this.images,
    required this.post,
    required this.following,
    required this.openSlots,
    required this.moreOpenSlots,
    required this.reactions,
    this.topReview,
  });

  final SessionCard session;
  final String description;
  final bool descriptionTruncated;
  final List<SessionPicture> images;
  final FeedPost post;

  /// Null for guests and on your own posts.
  final bool? following;

  /// The next few open times; [moreOpenSlots] counts the rest.
  final List<Slot> openSlots;
  final int moreOpenSlots;
  final ReactionSummary reactions;
  final Review? topReview;

  String get id => session.id;
  TutorCard get tutor => session.tutor;

  FeedItem copyWith({ReactionSummary? reactions, bool? following, int? followerCount}) => FeedItem(
    session: followerCount == null ? session : session.withFollowerCount(followerCount),
    description: description,
    descriptionTruncated: descriptionTruncated,
    images: images,
    post: post,
    following: following ?? this.following,
    openSlots: openSlots,
    moreOpenSlots: moreOpenSlots,
    reactions: reactions ?? this.reactions,
    topReview: topReview,
  );

  FeedItem withTopReview(Review review) => FeedItem(
    session: session,
    description: description,
    descriptionTruncated: descriptionTruncated,
    images: images,
    post: post,
    following: following,
    openSlots: openSlots,
    moreOpenSlots: moreOpenSlots,
    reactions: reactions,
    topReview: review,
  );

  factory FeedItem.fromJson(Json j) => FeedItem(
    session: SessionCard.fromJson(j),
    description: j.str('description'),
    descriptionTruncated: j.flag('descriptionTruncated'),
    images: SessionPicture.list(j),
    post: FeedPost.fromJson(j.obj('post')),
    following: j['following'] is bool ? j['following'] as bool : null,
    openSlots: [for (final s in j.objs('openSlots')) Slot.fromJson(s)],
    moreOpenSlots: j.integer('moreOpenSlots'),
    reactions: ReactionSummary.fromJson(j.obj('reactions')),
    topReview: j.optObj('topReview') == null ? null : Review.fromJson(j.obj('topReview')),
  );
}
