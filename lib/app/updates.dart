import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../models/app_update.dart';
import 'session.dart';
import 'update_host.dart';

export 'update_host.dart' show UpdateException, UpdateHost;

/// Updating SkillHive from inside the app, the way the NinoTech POS till does it.
///
/// The app asks the server for the newest build of its kind (`GET /updates/latest`) when it opens
/// and every hour after. When that is newer than itself, a card offers it (lib/widgets/
/// update_card.dart) and Settings shows it. Install now downloads the build, checks every byte
/// against the SHA-256 the server published, and hands it to the Windows installer or to
/// Android's. Builds are published with `tool\build-installer.ps1 -Publish`.
///
/// Nothing here ever shows the server's address: it is private.

final updateHostProvider = Provider<UpdateHost>((ref) => const SystemUpdateHost());

/// Downloads a build and checks it.
class Updater {
  Updater({required this.api, required this.host});

  final HiveApi api;
  final UpdateHost host;

  /// The newest build for this machine when it is newer than [installed], else null.
  Future<AppUpdate?> check(AppVersion installed) async {
    final platform = host.platform;
    if (platform == null) return null;
    final body = await api.get('/updates/latest', query: {'platform': platform}, auth: false);
    final latest = body['latest'];
    if (latest is! Map) return null;
    final update = AppUpdate.fromJson(latest.cast<String, dynamic>());
    return update.version.isNewerThan(installed) ? update : null;
  }

  /// Downloads [update] and returns where it was saved. A file whose SHA-256 doesn't match what
  /// the server published is deleted and refused: the app never runs what it can't vouch for.
  Future<String> download(AppUpdate update, {void Function(double fraction)? onProgress}) async {
    final directory = await host.downloadDirectory();
    final separator = directory.contains('\\') ? '\\' : '/';
    final path = '$directory$separator${update.file}';
    await host.deleteFile(path);

    final StreamedDownload download;
    try {
      download = await api.openDownload(update.url);
    } on ApiException {
      throw const UpdateException("The update couldn't be downloaded. Check your connection and try again.");
    }

    final total = download.length ?? update.size;
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    var received = 0;
    // A download that stops arriving ends in an error from the API client: dio's receive timeout
    // (90 seconds in HiveApi) runs between every two chunks of a streamed body.
    try {
      await host.writeFile(
        path,
        download.bytes.map((chunk) {
          hasher.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call((received / total).clamp(0.0, 1.0));
          return chunk;
        }),
      );
    } on FileSystemException {
      await host.deleteFile(path);
      throw const UpdateException("The update couldn't be saved on this device. Free some space and try again.");
    } catch (_) {
      await host.deleteFile(path);
      throw const UpdateException('The download stopped before it finished. Try again.');
    }
    hasher.close();

    if (digest.value?.toString() != update.sha256) {
      await host.deleteFile(path);
      throw const UpdateException("The download didn't match the update SkillHive published, so it wasn't installed. Try again.");
    }
    onProgress?.call(1);
    return path;
  }
}

/// Collects the one digest a chunked SHA-256 conversion emits when it closes.
class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

class UpdateState {
  const UpdateState({
    this.supported = false,
    this.installed,
    this.available,
    this.putOff,
    this.checking = false,
    this.checked = false,
    this.installing = false,
    this.handedOver = false,
    this.progress,
    this.error,
  });

  /// False where the app can't update itself (iOS, tests): nothing is checked or offered.
  final bool supported;

  /// This app's version, once read.
  final AppVersion? installed;

  /// A newer build the server has, or null while this app is the newest.
  final AppUpdate? available;

  /// The version put off with "Later": the card stays down for it until the app restarts or a
  /// newer one is published (Settings still offers it).
  final AppVersion? putOff;

  /// A check asked for by hand is under way.
  final bool checking;

  /// A check has come back at least once, so "you have the latest version" can be said.
  final bool checked;

  /// From Install now until the build is handed over, or the attempt gives up and says why.
  final bool installing;

  /// Android's installer has the APK (Android only; Windows closes the app instead).
  final bool handedOver;

  /// How much has been downloaded, 0 to 1, while installing.
  final double? progress;

  /// Why the last install didn't happen.
  final String? error;

  bool get showCard => available != null && available!.version != putOff;

  UpdateState copyWith({
    bool? supported,
    AppVersion? installed,
    AppUpdate? Function()? available,
    AppVersion? Function()? putOff,
    bool? checking,
    bool? checked,
    bool? installing,
    bool? handedOver,
    double? Function()? progress,
    String? Function()? error,
  }) => UpdateState(
    supported: supported ?? this.supported,
    installed: installed ?? this.installed,
    available: available == null ? this.available : available(),
    putOff: putOff == null ? this.putOff : putOff(),
    checking: checking ?? this.checking,
    checked: checked ?? this.checked,
    installing: installing ?? this.installing,
    handedOver: handedOver ?? this.handedOver,
    progress: progress == null ? this.progress : progress(),
    error: error == null ? this.error : error(),
  );
}

class UpdatesController extends Notifier<UpdateState> {
  /// How often the server is asked again while the app is open.
  static const checkEvery = Duration(hours: 1);

  Timer? _timer;
  late Updater _updater;

  @override
  UpdateState build() {
    final host = ref.watch(updateHostProvider);
    _updater = Updater(api: ref.watch(apiProvider), host: host);
    ref.onDispose(() => _timer?.cancel());
    unawaited(_start(host));
    return UpdateState(supported: host.platform != null);
  }

  Future<void> _start(UpdateHost host) async {
    final installed = await host.installedVersion();
    if (!ref.mounted || installed == null) return;
    state = state.copyWith(installed: installed);
    if (!state.supported) return;
    await check();
    if (!ref.mounted) return;
    _timer?.cancel();
    _timer = Timer.periodic(checkEvery, (_) => unawaited(check()));
  }

  /// Asks the server once. Quiet about failure (this runs on a timer, and a server that can't be
  /// reached this hour is asked again the next); true when it got an answer.
  Future<bool> check({bool byHand = false}) async {
    final installed = state.installed;
    if (!state.supported || installed == null || state.installing) return false;
    if (byHand) state = state.copyWith(checking: true);
    AppUpdate? update;
    var answered = true;
    try {
      update = await _updater.check(installed);
    } catch (_) {
      answered = false;
    }
    if (!ref.mounted) return answered;
    state = state.copyWith(
      checking: false,
      checked: state.checked || answered,
      available: answered ? () => update : null,
      error: byHand ? () => null : null,
    );
    return answered;
  }

  /// Folds the card away for this version.
  void later() => state = state.copyWith(putOff: () => state.available?.version, error: () => null);

  /// Downloads the newer build and hands over to its installer. On Windows the app closes.
  Future<void> install() async {
    final update = state.available;
    if (update == null || state.installing) return;
    state = state.copyWith(installing: true, handedOver: false, progress: () => 0, error: () => null);
    var shown = 0;
    try {
      final path = await _updater.download(
        update,
        onProgress: (fraction) {
          // One rebuild per percent, not per chunk.
          final percent = (fraction * 100).floor();
          if (percent == shown || !ref.mounted) return;
          shown = percent;
          state = state.copyWith(progress: () => fraction);
        },
      );
      if (!ref.mounted) return;
      state = state.copyWith(progress: () => 1);
      await _updater.host.install(path);
      if (!ref.mounted) return;
      state = state.copyWith(installing: false, handedOver: true, progress: () => null);
    } on UpdateException catch (e) {
      if (ref.mounted) state = state.copyWith(installing: false, progress: () => null, error: () => e.message);
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(installing: false, progress: () => null, error: () => "The update couldn't be installed. Try again.");
      }
    }
  }
}

final updatesProvider = NotifierProvider<UpdatesController, UpdateState>(UpdatesController.new);
