import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/app_update.dart';

/// Something went wrong while updating, in a sentence for the person who pressed Install now.
/// Never mentions the server's address: that is private.
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The part of updating that touches the machine, behind a provider so tests can stand in for it.
abstract class UpdateHost {
  /// `windows` or `android`, the two builds the server publishes. Null where the app can't
  /// replace itself (iOS installs come from the App Store): nothing is checked there.
  String? get platform;

  /// This app's version, or null when it can't tell (then it is never told it is behind).
  Future<AppVersion?> installedVersion();

  /// A folder the download can be written to and handed on from.
  Future<String> downloadDirectory();

  Future<void> writeFile(String path, Stream<List<int>> bytes);

  /// Deletes the file if it is there.
  Future<void> deleteFile(String path);

  /// Hands the downloaded build to the machine. On Windows the installer is started and the app
  /// closes (this never returns); on Android, Android's installer takes the APK and asks the
  /// person to confirm, and this returns with the app still open behind it.
  Future<void> install(String path);
}

/// The real machine.
///
/// Windows: the build is the Inno Setup installer (`tool\build-installer.ps1`). Run silently it
/// replaces the app in place and, told `/relaunch=1`, opens the new one when it is done; so from
/// the app an update is: the app closes, a progress bar, the app is back.
///
/// Android: the APK goes to Android's own installer through MainActivity.kt
/// ([_channel]), which shares it from the app's cache folder.
class SystemUpdateHost implements UpdateHost {
  const SystemUpdateHost();

  static const _channel = MethodChannel('ph.skillhive/updates');

  /// What the installer is told: silent, but with its progress bar showing; closing any SkillHive
  /// still open rather than failing on a locked file; and `/relaunch=1`, which skillhive.iss
  /// reads as "open the new SkillHive when you are done".
  static const installerArguments = ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/relaunch=1'];

  @override
  String? get platform => Platform.isWindows ? 'windows' : (Platform.isAndroid ? 'android' : null);

  @override
  Future<AppVersion?> installedVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return AppVersion.tryParse(info.version, build: info.buildNumber);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> downloadDirectory() async {
    // Android shares files with its installer only from the folder the manifest's provider names
    // (the app's cache), which isn't the folder Dart calls temp there.
    if (Platform.isAndroid) {
      try {
        final directory = await _channel.invokeMethod<String>('downloadDirectory');
        if (directory != null && directory.isNotEmpty) return directory;
      } on PlatformException {
        // Falls back to the temp folder below.
      } on MissingPluginException {
        // Likewise.
      }
    }
    return Directory.systemTemp.path;
  }

  @override
  Future<void> writeFile(String path, Stream<List<int>> bytes) async {
    final sink = File(path).openWrite();
    try {
      await sink.addStream(bytes);
    } finally {
      await sink.close();
    }
  }

  @override
  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> install(String path) async {
    if (Platform.isAndroid) return _handOverToAndroid(path);
    if (!Platform.isWindows) throw const UpdateException("This device can't install updates from inside SkillHive.");
    // The installer writes what it did here: where to look when SkillHive didn't come back.
    final log = '${Directory.systemTemp.path}${Platform.pathSeparator}SkillHive-update.log';
    try {
      await Process.start(path, [...installerArguments, '/LOG=$log'], mode: ProcessStartMode.detached);
    } on ProcessException {
      throw const UpdateException("Windows wouldn't start the installer. Try again in a moment.");
    }
    // The installer can't replace a program that is running.
    exit(0);
  }

  Future<void> _handOverToAndroid(String path) async {
    try {
      await _channel.invokeMethod<void>('installApk', {'path': path});
    } on MissingPluginException {
      throw const UpdateException("This version of SkillHive can't install updates by itself. Install the new one by hand once.");
    } on PlatformException catch (error) {
      throw UpdateException(error.message ?? "Android wouldn't install the update.");
    }
  }
}
