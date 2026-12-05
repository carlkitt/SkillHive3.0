import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../models/models.dart';

/// The API client; `main` overrides it with the real one, tests with a fake server.
final apiProvider = Provider<HiveApi>((ref) => throw UnimplementedError('apiProvider must be overridden'));

enum SessionStatus { starting, signedOut, mustChangePassword, signedIn }

class SessionState {
  const SessionState(this.status, {this.user, this.notice, this.canRetry = false});

  final SessionStatus status;
  final AdminUser? user;

  /// Why the user is on the login screen (session ended, server unreachable...).
  final String? notice;

  /// The saved session couldn't be checked (offline): "Try again" may still restore it.
  final bool canRetry;
}

/// Sign-in state for the whole app. A saved session is restored at start; a session that ends
/// on the server (refresh refused, account deactivated) sends the admin back to the login screen.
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
      _accept(AdminUser.fromJson(me.obj('user')));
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
    final user = AdminUser.fromJson(await _api.login(username, password));
    if (!user.profile.isAdmin) {
      await _api.logout();
      throw const ApiException(code: 'not_admin', message: 'This account is not an admin account.');
    }
    _accept(user);
  }

  Future<void> changePassword(String current, String next) async {
    _accept(AdminUser.fromJson(await _api.changePassword(current, next)));
  }

  Future<void> logout() async {
    await _api.logout();
    state = const SessionState(SessionStatus.signedOut);
  }

  void _accept(AdminUser user) {
    state = SessionState(user.mustChangePassword ? SessionStatus.mustChangePassword : SessionStatus.signedIn, user: user);
  }
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(SessionController.new);
