import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../data/admin_data.dart';
import 'router.dart';
import 'session.dart';

// ---------------------------------------------------------------------------------------------
// Windows toasts

/// A notification in the Windows notification centre.
abstract class DesktopToasts {
  Future<void> show(String title, String body, {void Function()? onClick});
}

/// Windows toasts through local_notifier (set up once in `main`).
class WindowsToasts implements DesktopToasts {
  WindowsToasts._();

  static Future<DesktopToasts> create() async {
    if (!Platform.isWindows) return NoToasts();
    try {
      await localNotifier.setup(appName: 'SkillHive Admin', shortcutPolicy: ShortcutPolicy.requireCreate);
      return WindowsToasts._();
    } catch (_) {
      return NoToasts();
    }
  }

  @override
  Future<void> show(String title, String body, {void Function()? onClick}) async {
    final toast = LocalNotification(title: title, body: body);
    if (onClick != null) toast.onClick = onClick;
    try {
      await toast.show();
    } catch (_) {
      // The in-app pop-up still shows; a missing toast isn't worth an error.
    }
  }
}

class NoToasts implements DesktopToasts {
  @override
  Future<void> show(String title, String body, {void Function()? onClick}) async {}
}

final desktopToastsProvider = Provider<DesktopToasts>((ref) => NoToasts());

// ---------------------------------------------------------------------------------------------
// In-app pop-ups

class AdminAlert {
  AdminAlert({required this.title, required this.body, required this.route, this.urgent = false}) : id = _next++;

  static int _next = 0;
  final int id;
  final String title;
  final String body;

  /// The page it opens.
  final String route;

  /// Money waiting (shown in Honey colours, stays longer).
  final bool urgent;
}

/// The pop-ups in the corner of the window; each closes by itself after a while.
class AlertsController extends Notifier<List<AdminAlert>> {
  final _timers = <int, Timer>{};

  @override
  List<AdminAlert> build() {
    ref.onDispose(() {
      for (final t in _timers.values) {
        t.cancel();
      }
    });
    return const [];
  }

  void add(AdminAlert alert) {
    state = [alert, ...state].take(4).toList();
    _timers[alert.id] = Timer(Duration(seconds: alert.urgent ? 20 : 10), () => dismiss(alert.id));
  }

  void dismiss(int id) {
    _timers.remove(id)?.cancel();
    state = [for (final a in state) if (a.id != id) a];
  }
}

final alertsProvider = NotifierProvider<AlertsController, List<AdminAlert>>(AlertsController.new);

// ---------------------------------------------------------------------------------------------
// The admin socket

/// The realtime connection; tests swap in a fake.
abstract class LiveConnection {
  Stream<HiveEvent> get stream;
  ValueListenable<bool> get connected;
  void connect();
  void dispose();
}

class SocketConnection implements LiveConnection {
  SocketConnection(HiveApi api) : _socket = HiveSocket(api, events: adminEvents);

  final HiveSocket _socket;

  @override
  Stream<HiveEvent> get stream => _socket.stream;

  @override
  ValueListenable<bool> get connected => _socket.connected;

  @override
  void connect() => _socket.connect();

  @override
  void dispose() => _socket.dispose();
}

final liveConnectionProvider = Provider<LiveConnection Function()>((ref) => () => SocketConnection(ref.read(apiProvider)));

/// The admin listener's realtime events (see BUILD_PLAN §8 "Realtime").
const adminEvents = [
  'cashout:new',
  'cashout:updated',
  'registration:new',
  'registrations:changed',
  'tutor_application:new',
  'support:new',
  'support:read',
  'support:updated',
  'slot:live',
  'slot:ended',
  'notification:new',
];

/// Connects the admin socket while signed in and turns events into pop-ups, Windows toasts and
/// fresh data. The dashboard (and so the red counts) is also re-read every minute, in case an
/// event was missed while the connection was down.
class LiveEvents {
  LiveEvents(this.ref, {required this.openRoute});

  final Ref ref;

  /// Opens a page (from a toast click).
  final void Function(String route) openRoute;

  LiveConnection? _socket;
  StreamSubscription<HiveEvent>? _sub;
  Timer? _poll;
  final _offline = ValueNotifier<bool>(false);

  /// Whether the live connection is up (the top bar shows "Live" or "Reconnecting").
  ValueListenable<bool> get connected => _socket?.connected ?? _offline;

  void start() {
    final socket = ref.read(liveConnectionProvider)();
    _socket = socket;
    _sub = socket.stream.listen(handle);
    socket.connect();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => ref.invalidate(dashboardProvider));
  }

  void dispose() {
    _poll?.cancel();
    _sub?.cancel();
    _socket?.dispose();
  }

  void _alert(AdminAlert alert, {bool toast = false}) {
    ref.read(alertsProvider.notifier).add(alert);
    if (toast) unawaited(ref.read(desktopToastsProvider).show(alert.title, alert.body, onClick: () => openRoute(alert.route)));
  }

  /// Public so tests can feed events without a server.
  void handle(HiveEvent event) {
    final data = event.map;
    switch (event.name) {
      case 'connect':
        ref.invalidate(dashboardProvider);
      case 'cashout:new':
        final c = data.obj('cashout');
        final name = c.obj('gcash').str('name', 'A tutor');
        _alert(
          AdminAlert(
            title: 'New cash-out request',
            body: '$name asked for ${HiveFormat.pesos(c.number('pesos'))} (${HiveFormat.honey(c.integer('honey'))}), paid ${HiveFormat.calendarDay(c.optStr('payoutDate'))}.',
            route: '/cashouts',
            urgent: true,
          ),
          toast: true,
        );
        _refreshMoney();
      case 'cashout:updated':
        _refreshMoney();
      case 'registration:new':
        _alert(AdminAlert(title: 'New sign-up', body: 'Waiting for review (roster match ${data.integer('bestScore')}).', route: '/registrations'));
        ref.invalidate(registrationsProvider);
        ref.invalidate(dashboardProvider);
      case 'registrations:changed':
        ref.invalidate(registrationsProvider);
        ref.invalidate(registrationDetailProvider);
        ref.invalidate(dashboardProvider);
      case 'tutor_application:new':
        _alert(AdminAlert(title: 'New tutor application', body: 'A student applied to be a Forager Bee.', route: '/tutor-applications'));
        ref.invalidate(tutorApplicationsProvider);
        ref.invalidate(dashboardProvider);
      case 'support:new':
        final message = data.obj('message');
        _alert(
          AdminAlert(title: 'New support message', body: message.str('body', 'A student wrote to support.'), route: '/support'),
          toast: true,
        );
        _refreshSupport(data.optStr('conversationId'));
      case 'support:read' || 'support:updated':
        _refreshSupport(data.optStr('conversationId'));
      case 'slot:live' || 'slot:ended':
        ref.invalidate(liveRoomsProvider);
        ref.invalidate(dashboardProvider);
      case 'notification:new':
        ref.invalidate(notificationsProvider);
    }
  }

  void _refreshMoney() {
    ref.invalidate(cashoutsProvider);
    ref.invalidate(cashoutSummaryProvider);
    ref.invalidate(cashoutDetailProvider);
    ref.invalidate(dashboardProvider);
  }

  void _refreshSupport(String? conversationId) {
    ref.invalidate(supportChatsProvider);
    if (conversationId != null) ref.invalidate(supportMessagesProvider(conversationId));
    ref.invalidate(dashboardProvider);
  }
}

/// Opens a page from outside the widget tree (a Windows toast click).
final openRouteProvider = Provider<void Function(String)>((ref) => (route) => ref.read(routerProvider).go(route));

/// Lives while the signed-in shell is on screen.
final liveEventsProvider = Provider<LiveEvents>((ref) {
  final live = LiveEvents(ref, openRoute: (route) => ref.read(openRouteProvider)(route));
  live.start();
  ref.onDispose(live.dispose);
  return live;
});
