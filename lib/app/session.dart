import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../models/models.dart';

/// The API client; `main` overrides it with the real one, tests with a fake server.
final apiProvider = Provider<HiveApi>((ref) => throw UnimplementedError('apiProvider must be overridden'));

enum SessionStatus { starting, signedOut, guest, mustChangePassword, signedIn }

class SessionState {
  const SessionState(this.status, {this.me, this.notice, this.canRetry = false});

  final SessionStatus status;
  final Me? me;

  /// Why the user is on the login screen (session ended, server unreachable...).
  final String? notice;

  /// The saved session couldn't be checked (offline): "Try again" may still restore it.
  final bool canRetry;

  bool get signedIn => status == SessionStatus.signedIn;
  bool get guest => status == SessionStatus.guest;
}

/// Sign-in state for the whole app. A saved session is restored at start; a session that ends on
/// the server sends the user back to the login screen. Guests may browse the catalog.
class SessionController extends Notifier<SessionState> {
  StreamSubscription<String>? _ended;

  HiveApi get _api => ref.read(apiProvider);

  @override
  SessionState build() {
    _ended = ref.read(apiProvider).sessionEnded.listen((reason) {
      state = SessionState(SessionStatus.signedOut, notice: reason);
    });
    ref.onDispose(() => _ended?.cancel());
    Future.microtask(restore);
    return const SessionState(SessionStatus.starting);
  }

  Future<void> restore() async {
    state = const SessionState(SessionStatus.starting);
    if (!await _api.restore()) {
      state = const SessionState(SessionStatus.signedOut);
      return;
    }
    try {
      final me = await _api.get('/me');
      _accept(Me.fromJson(me.obj('user')));
    } on ApiException catch (e) {
      if (e.isNetwork) {
        state = SessionState(SessionStatus.signedOut, notice: e.message, canRetry: true);
      } else {
        await _api.logout();
        state = SessionState(SessionStatus.signedOut, notice: e.message);
      }
    }
  }

  Future<void> login(String username, String password) async {
    // The server refuses admin-only accounts here; they use the admin app.
    _accept(Me.fromJson(await _api.login(username, password)));
  }

  void browseAsGuest() => state = const SessionState(SessionStatus.guest);

  /// From guest browsing to the login screen.
  void showLogin() => state = const SessionState(SessionStatus.signedOut);

  Future<void> changePassword(String current, String next) async {
    _accept(Me.fromJson(await _api.changePassword(current, next)));
  }

  Future<void> logout() async {
    await _api.logout();
    state = const SessionState(SessionStatus.signedOut);
  }

  /// Reads `/me` again (after a purchase, a tutor approval, an equip...).
  Future<void> refreshMe() async {
    if (!state.signedIn) return;
    try {
      final me = await _api.get('/me');
      if (state.signedIn) state = SessionState(SessionStatus.signedIn, me: Me.fromJson(me.obj('user')));
    } on ApiException {
      // Kept as it was; the next refresh tries again.
    }
  }

  void setMe(Me me) {
    if (state.signedIn) state = SessionState(SessionStatus.signedIn, me: me);
  }

  void setWallet(WalletState wallet) {
    final me = state.me;
    if (me != null && state.signedIn) state = SessionState(SessionStatus.signedIn, me: me.copyWith(wallet: wallet));
  }

  void setPoints(int points) {
    final me = state.me;
    if (me != null && state.signedIn) state = SessionState(SessionStatus.signedIn, me: me.copyWith(points: points));
  }

  void _accept(Me me) {
    state = SessionState(me.mustChangePassword ? SessionStatus.mustChangePassword : SessionStatus.signedIn, me: me);
  }
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(SessionController.new);

/// The signed-in account, or null (guest, signed out).
final meProvider = Provider<Me?>((ref) {
  final s = ref.watch(sessionProvider);
  return s.signedIn ? s.me : null;
});
