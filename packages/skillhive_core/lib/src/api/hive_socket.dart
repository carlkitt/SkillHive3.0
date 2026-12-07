import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'hive_api.dart';

/// One realtime event from the server, e.g. `cashout:new` with its payload.
class HiveEvent {
  const HiveEvent(this.name, this.data);

  final String name;
  final Object? data;

  Map<String, dynamic> get map => data is Map ? (data! as Map).cast<String, dynamic>() : const {};

  @override
  String toString() => 'HiveEvent($name)';
}

/// The Socket.IO connection of a signed-in user (`io(url, { auth: { token } })`).
///
/// The server checks the access token only when connecting, so a long-open socket keeps
/// working; when a reconnect is refused because the token expired, the token is renewed through
/// [HiveApi] and the socket connects again.
class HiveSocket {
  HiveSocket(this.api, {required this.events});

  final HiveApi api;

  /// The event names to listen for.
  final List<String> events;

  io.Socket? _socket;
  final _controller = StreamController<HiveEvent>.broadcast();
  final connected = ValueNotifier<bool>(false);
  int _authRetries = 0;

  Stream<HiveEvent> get stream => _controller.stream;

  void connect() {
    final token = api.accessToken;
    if (token == null || _socket != null) return;
    final socket = io.io(
      api.serverUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableForceNew()
          .enableReconnection()
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(15000)
          .setAuth({'token': token})
          .build(),
    );
    _socket = socket;
    for (final name in events) {
      socket.on(name, (data) => _controller.add(HiveEvent(name, data)));
    }
    socket.onConnect((_) {
      _authRetries = 0;
      connected.value = true;
      _controller.add(const HiveEvent('connect', null));
    });
    socket.onDisconnect((_) => connected.value = false);
    socket.onConnectError((error) => unawaited(_onConnectError(socket, error)));
    socket.connect();
  }

  Future<void> _onConnectError(io.Socket socket, Object? error) async {
    connected.value = false;
    final data = error is Map ? error['data'] : null;
    final code = data is Map ? data['code'] : null;
    // A refused token stops Socket.IO's own retries: renew it and connect again (a few times).
    if (code != 'unauthorized' && code != 'token_expired') return;
    if (_authRetries++ >= 3) return;
    final token = await api.refreshAccessToken();
    if (token == null || !identical(socket, _socket)) return;
    socket.auth = {'token': token};
    await Future<void>.delayed(Duration(seconds: _authRetries));
    if (identical(socket, _socket)) socket.connect();
  }

  /// Sends an event to the server (e.g. `typing` with `{conversationId}`); dropped while offline.
  void emit(String event, Object? data) {
    final socket = _socket;
    if (socket != null && connected.value) socket.emit(event, data);
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    connected.value = false;
  }

  void dispose() {
    disconnect();
    _controller.close();
    connected.dispose();
  }
}
