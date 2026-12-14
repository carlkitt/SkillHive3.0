import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/live_events.dart';
import '../app/session.dart';
import '../models/feed.dart';
import '../models/models.dart';
import 'providers.dart';

/// The feed on Home (FEED_PLAN §3): one controller per tab, and the actions that change cards
/// (react, follow), which update every card they touch at once.

enum FeedTab { all, following }

class FeedState {
  const FeedState({
    this.items = const [],
    this.nextCursor,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.moreError,
    this.newPosts = false,
  });

  final List<FeedItem> items;
  final String? nextCursor;

  /// The first page is loading (or reloading).
  final bool loading;
  final bool loadingMore;

  /// The first page failed.
  final Object? error;

  /// A later page failed; the list stays and offers Try again.
  final Object? moreError;

  /// A followed tutor posted while this list was open ("New posts ↑").
  final bool newPosts;

  bool get hasMore => nextCursor != null;

  /// Nothing to show yet: the first load hasn't finished.
  bool get empty => items.isEmpty;

  FeedState copyWith({
    List<FeedItem>? items,
    Object? nextCursor = _keep,
    bool? loading,
    bool? loadingMore,
    Object? error = _keep,
    Object? moreError = _keep,
    bool? newPosts,
  }) => FeedState(
    items: items ?? this.items,
    nextCursor: identical(nextCursor, _keep) ? this.nextCursor : nextCursor as String?,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    error: identical(error, _keep) ? this.error : error,
    moreError: identical(moreError, _keep) ? this.moreError : moreError,
    newPosts: newPosts ?? this.newPosts,
  );
}

const _keep = Object();

/// Cards per page.
const feedPageSize = 10;

class FeedController extends Notifier<FeedState> {
  FeedController(this.tab);

  final FeedTab tab;

  @override
  FeedState build() {
    // Signing in or out changes what the cards say (your reaction, Following), so start over.
    final signedIn = ref.watch(sessionProvider.select((s) => s.signedIn));
    final sub = ref.read(liveEventsProvider.notifier).events.listen((event) {
      if (event.name != 'notification:new') return;
      if (event.map.obj('notification').str('type') == 'tutor.posted') state = state.copyWith(newPosts: true);
    });
    ref.onDispose(sub.cancel);
    if (tab == FeedTab.following && !signedIn) return const FeedState();
    Future.microtask(refresh);
    return const FeedState(loading: true);
  }

  Future<Map<String, dynamic>> _fetch(String? cursor) =>
      ref.read(apiProvider).get('/feed', query: {'tab': tab.name, 'limit': feedPageSize, 'cursor': cursor});

  /// Loads the first page again (pull to refresh, New posts, Try again).
  Future<void> refresh() async {
    if (tab == FeedTab.following && !ref.read(sessionProvider).signedIn) return;
    state = state.copyWith(loading: true, error: null, moreError: null);
    final mine = ref;
    try {
      final res = await _fetch(null);
      if (!mine.mounted) return;
      state = FeedState(items: [for (final j in res.objs('items')) FeedItem.fromJson(j)], nextCursor: res.optStr('nextCursor'));
    } catch (e) {
      if (!mine.mounted) return;
      state = state.copyWith(loading: false, error: e);
    }
  }

  /// The next page, once; called as the end of the list comes into view.
  Future<void> loadMore() async {
    final cursor = state.nextCursor;
    if (cursor == null || state.loadingMore || state.loading || state.moreError != null) return;
    state = state.copyWith(loadingMore: true);
    final mine = ref;
    try {
      final res = await _fetch(cursor);
      if (!mine.mounted) return;
      final seen = {for (final i in state.items) i.id};
      state = state.copyWith(
        items: [...state.items, for (final j in res.objs('items')) if (seen.add(j.str('id'))) FeedItem.fromJson(j)],
        nextCursor: res.optStr('nextCursor'),
        loadingMore: false,
      );
    } catch (e) {
      if (!mine.mounted) return;
      state = state.copyWith(loadingMore: false, moreError: e);
    }
  }

  /// After a failed page: try it again.
  Future<void> retryMore() async {
    state = state.copyWith(moreError: null);
    await loadMore();
  }

  /// Changes the cards that match, in place.
  void patch(bool Function(FeedItem item) where, FeedItem Function(FeedItem item) change) {
    if (!state.items.any(where)) return;
    state = state.copyWith(items: [for (final i in state.items) where(i) ? change(i) : i]);
  }
}

final feedProvider = NotifierProvider.family<FeedController, FeedState, FeedTab>(FeedController.new);

// ---------------------------------------------------------------------------------------------
// Following and reactions

/// The tutors I follow (Profile → Following, the wide Home's right rail).
final followingProvider = FutureProvider.autoDispose<List<FollowingEntry>>((ref) async {
  final res = await ref.read(apiProvider).get('/me/following', query: {'limit': 50});
  return [for (final e in res.objs('items')) FollowingEntry.fromJson(e)];
});

class Reactors {
  const Reactors(this.people, this.summary, {required this.hasMore});
  final List<Reactor> people;
  final ReactionSummary summary;
  final bool hasMore;
}

/// Who reacted to a session, all kinds (null) or one.
final reactorsProvider = FutureProvider.autoDispose.family<Reactors, (String, ReactionKind?)>((ref, key) async {
  final (sessionId, kind) = key;
  final res = await ref.read(apiProvider).get('/sessions/$sessionId/reactions', query: {'kind': kind?.name, 'limit': 50});
  return Reactors(
    [for (final r in res.objs('items')) Reactor.fromJson(r)],
    ReactionSummary.fromJson(res.obj('reactions')),
    hasMore: res.flag('hasMore'),
  );
});

/// Reacting and following, from any screen: the server is asked, and every card and page that
/// shows the session or tutor follows along.
class SocialActions {
  SocialActions(this._ref);

  final Ref _ref;

  HiveApi get _api => _ref.read(apiProvider);

  void _patchFeeds(bool Function(FeedItem item) where, FeedItem Function(FeedItem item) change) {
    for (final tab in FeedTab.values) {
      if (_ref.read(feedProvider(tab).exists)) _ref.read(feedProvider(tab).notifier).patch(where, change);
    }
  }

  /// Sets the viewer's reaction ([kind] null removes it). Cards change at once and change back if
  /// the server refuses; the error is rethrown for the screen to show.
  Future<ReactionSummary> react(String sessionId, ReactionSummary before, ReactionKind? kind) async {
    final guess = before.withMine(kind);
    _patchFeeds((i) => i.id == sessionId, (i) => i.copyWith(reactions: guess));
    try {
      final res = kind == null
          ? await _api.delete('/sessions/$sessionId/reaction')
          : await _api.put('/sessions/$sessionId/reaction', body: {'kind': kind.name});
      final after = ReactionSummary.fromJson(res.obj('reactions'));
      _patchFeeds((i) => i.id == sessionId, (i) => i.copyWith(reactions: after));
      _ref.invalidate(reactorsProvider);
      return after;
    } catch (_) {
      _patchFeeds((i) => i.id == sessionId, (i) => i.copyWith(reactions: before));
      rethrow;
    }
  }

  /// Follows or unfollows; every card from that tutor changes with it.
  Future<FollowState> setFollowing(String tutorId, bool follow) async {
    final res = follow ? await _api.put('/tutors/$tutorId/follow') : await _api.delete('/tutors/$tutorId/follow');
    final state = FollowState.fromJson(res.obj('follow'));
    _followChanged(tutorId, state);
    // The Following tab now has more (or fewer) tutors in it.
    if (_ref.read(feedProvider(FeedTab.following).exists)) unawaited(_ref.read(feedProvider(FeedTab.following).notifier).refresh());
    return state;
  }

  /// Mutes or unmutes a tutor I follow.
  Future<FollowState> setNotify(String tutorId, bool notify) async {
    final res = await _api.patch('/tutors/$tutorId/follow', body: {'notify': notify});
    final state = FollowState.fromJson(res.obj('follow'));
    _ref.invalidate(followingProvider);
    return state;
  }

  void _followChanged(String tutorId, FollowState state) {
    _patchFeeds((i) => i.tutor.id == tutorId, (i) => i.copyWith(following: state.following, followerCount: state.followerCount));
    _ref.invalidate(followingProvider);
    _ref.invalidate(tutorProfileProvider(tutorId));
    _ref.invalidate(sessionDetailProvider);
  }

  /// A tutor changed a session (its pictures, or new times that post it): everything showing it loads again.
  void sessionChanged(String sessionId) {
    _ref.invalidate(ownSessionsProvider);
    _ref.invalidate(sessionDetailProvider(sessionId));
    _ref.invalidate(categorySessionsProvider);
    _ref.invalidate(searchProvider);
    for (final tab in FeedTab.values) {
      if (_ref.read(feedProvider(tab).exists)) unawaited(_ref.read(feedProvider(tab).notifier).refresh());
    }
  }

  /// Marks a review helpful (or not) from a feed card.
  Future<void> toggleHelpful(String sessionId, Review review) async {
    final res = await _api.post('/reviews/${review.id}/helpful');
    final updated = Review(
      id: review.id,
      learner: review.learner,
      rating: review.rating,
      comment: review.comment,
      helpfulCount: res.integer('helpfulCount', review.helpfulCount),
      createdAt: review.createdAt,
    );
    _patchFeeds((i) => i.id == sessionId && i.topReview?.id == review.id, (i) => i.withTopReview(updated));
    _ref.invalidate(sessionReviewsProvider(sessionId));
  }
}

final socialActionsProvider = Provider<SocialActions>(SocialActions.new);
