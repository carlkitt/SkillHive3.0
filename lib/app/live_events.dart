import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../data/providers.dart';
import '../models/models.dart';
import 'session.dart';

/// The events the app listens for (backend/src/realtime, BUILD_PLAN §8 "Realtime").
const appEvents = [
  'wallet:updated',
  'points:updated',
  'level:up',
  'notification:new',
  'notifications:unread',
  'message:new',
  'message:read',
  'message:updated',
  'typing',
  'presence',
  'topup:updated',
  'cashout:updated',
  'booking:new',
  'booking:updated',
  'slot:updated',
  'slot:cancelled',
  'slot:reminder',
  'slot:live',
  'slot:ended',
  'tutor_application:updated',
];

/// For snack bars raised outside a screen (live events).
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// The realtime connection, replaceable so widget tests never open a real socket.
abstract class LiveConnection {
  Stream<HiveEvent> get stream;
  ValueListenable<bool> get connected;
  void connect();
  void emit(String event, Object? data);
  void dispose();
}

class SocketConnection implements LiveConnection {
  SocketConnection(HiveApi api) : _socket = HiveSocket(api, events: appEvents);

  final HiveSocket _socket;

  @override
  Stream<HiveEvent> get stream => _socket.stream;

  @override
  ValueListenable<bool> get connected => _socket.connected;

  @override
  void connect() => _socket.connect();

  @override
  void emit(String event, Object? data) => _socket.emit(event, data);

  @override
  void dispose() => _socket.dispose();
}

final liveConnectionProvider = Provider<LiveConnection Function()>((ref) => () => SocketConnection(ref.read(apiProvider)));

/// Unread notifications (the bell's number).
class UnreadNotifications extends Notifier<int> {
  @override
  int build() => 0;

  void set(int count) => state = count < 0 ? 0 : count;
}

final unreadNotificationsProvider = NotifierProvider<UnreadNotifications, int>(UnreadNotifications.new);

/// Opens the socket while someone is signed in, keeps the wallet, points and badges current, and
/// passes every event on to the screens that want them (chat threads, the call screen).
class LiveEvents extends Notifier<bool> {
  LiveConnection? _connection;
  StreamSubscription<HiveEvent>? _sub;
  final _events = StreamController<HiveEvent>.broadcast();

  Stream<HiveEvent> get events => _events.stream;

  @override
  bool build() {
    ref.listen(sessionProvider.select((s) => s.signedIn), (_, signedIn) => signedIn ? _start() : _stop());
    // Not during build: starting changes other providers (the unread count).
    if (ref.read(sessionProvider).signedIn) Future.microtask(_start);
    ref.onDispose(() {
      _close();
      _events.close();
    });
    return false;
  }

  void emit(String event, Object? data) => _connection?.emit(event, data);

  void _start() {
    if (_connection != null) return;
    final connection = ref.read(liveConnectionProvider)();
    _connection = connection;
    connection.connected.addListener(_onConnected);
    _sub = connection.stream.listen(_onEvent);
    connection.connect();
    unawaited(_readUnread());
  }

  /// Signed out: close the socket and clear the counts.
  void _stop() {
    _close();
    state = false;
    ref.read(unreadNotificationsProvider.notifier).set(0);
  }

  /// Only the connection (also when the app closes, where providers can't be changed).
  void _close() {
    _sub?.cancel();
    _sub = null;
    _connection?.connected.removeListener(_onConnected);
    _connection?.dispose();
    _connection = null;
  }

  void _onConnected() => state = _connection?.connected.value ?? false;

  Future<void> _readUnread() async {
    try {
      final res = await ref.read(apiProvider).get('/notifications', query: {'limit': 1});
      ref.read(unreadNotificationsProvider.notifier).set(res.integer('unreadCount'));
    } on ApiException {
      // The next notification event brings the count.
    }
  }

  void _onEvent(HiveEvent event) {
    final data = event.map;
    final session = ref.read(sessionProvider.notifier);
    switch (event.name) {
      case 'connect':
        unawaited(_readUnread());
        unawaited(session.refreshMe());
      case 'wallet:updated':
        session.setWallet(WalletState.fromJson(data.obj('wallet')));
        ref.invalidate(walletProvider);
        ref.invalidate(transactionsProvider);
        ref.invalidate(tutorSummaryProvider);
      case 'points:updated':
        session.setPoints(data.integer('points'));
        ref.invalidate(missionsProvider);
        ref.invalidate(shopProvider);
      case 'level:up':
        unawaited(session.refreshMe());
        ref.invalidate(missionsProvider);
        _snack('Level up! You’re now level ${data.integer('to')}.');
      case 'notification:new':
        ref.read(unreadNotificationsProvider.notifier).set(data.integer('unreadCount'));
        ref.invalidate(notificationsProvider);
        final n = data.optObj('notification');
        if (n != null) _snack('${n.str('title')}: ${n.str('body')}');
      case 'notifications:unread':
        ref.read(unreadNotificationsProvider.notifier).set(data.integer('unreadCount'));
      case 'message:new' || 'message:read' || 'message:updated' || 'presence':
        ref.invalidate(conversationsProvider);
      case 'topup:updated':
        ref.invalidate(walletProvider);
        final ref0 = data.obj('topup').optStr('reference');
        if (ref0 != null) ref.invalidate(topupProvider(ref0));
      case 'cashout:updated':
        ref.invalidate(cashoutsProvider);
        ref.invalidate(tutorSummaryProvider);
      case 'booking:new' || 'booking:updated' || 'slot:updated' || 'slot:cancelled' || 'slot:live' || 'slot:ended' || 'slot:reminder':
        ref.invalidate(bookingsProvider);
        ref.invalidate(bookingProvider);
        ref.invalidate(ownSlotsProvider);
        ref.invalidate(slotBookingsProvider);
        ref.invalidate(tutorSummaryProvider);
        ref.invalidate(sessionSlotsProvider);
      case 'tutor_application:updated':
        unawaited(session.refreshMe());
    }
    _events.add(event);
  }

  void _snack(String text) {
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }
}

final liveEventsProvider = NotifierProvider<LiveEvents, bool>(LiveEvents.new);
