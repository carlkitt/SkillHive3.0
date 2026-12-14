import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// The bits of the platform the screens use, each behind a provider so tests can replace them.

// ---------------------------------------------------------------------------------------------
// Opening the GCash checkout (and other links) in the browser or the GCash app

typedef UrlOpener = Future<bool> Function(Uri uri);

final urlOpenerProvider = Provider<UrlOpener>((ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

// ---------------------------------------------------------------------------------------------
// skillhive:// links (the GCash return page reopens skillhive://wallet?topup=TU-...)

abstract class LinkSource {
  Future<Uri?> initial();
  Stream<Uri> get links;
}

class AppLinkSource implements LinkSource {
  final _links = AppLinks();

  @override
  Future<Uri?> initial() async {
    try {
      return await _links.getInitialLink();
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<Uri> get links => _links.uriLinkStream.handleError((Object _) {});
}

class NoLinks implements LinkSource {
  @override
  Future<Uri?> initial() async => null;

  @override
  Stream<Uri> get links => const Stream.empty();
}

final linkSourceProvider = Provider<LinkSource>((ref) => NoLinks());

/// Where a skillhive:// link goes in the app, or null if it isn't one of ours.
String? routeForLink(Uri uri) {
  if (uri.scheme != 'skillhive') return null;
  final place = uri.host.isNotEmpty ? uri.host : (uri.pathSegments.isEmpty ? '' : uri.pathSegments.first);
  if (place == 'wallet') {
    final ref = uri.queryParameters['topup'];
    return ref != null && RegExp(r'^TU-\d{8}-[A-Z0-9]{6}$').hasMatch(ref) ? '/wallet/topup/$ref' : '/wallet';
  }
  return null;
}

// ---------------------------------------------------------------------------------------------
// Pictures (ID photo at sign-up, profile photo, session pictures)

class PickedImage {
  const PickedImage(this.name, this.bytes);
  final String name;
  final List<int> bytes;
}

abstract class PhotoPicker {
  /// [camera]: take a photo (phones); otherwise pick a file.
  Future<PickedImage?> pick({bool camera = false});

  /// Several pictures from the gallery (a file dialog on Windows), at most [limit].
  Future<List<PickedImage>> pickMany({int limit = 6});

  /// Whether this device can take a photo (phones).
  bool get hasCamera;
}

class SystemImages implements PhotoPicker {
  final _picker = ImagePicker();

  @override
  Future<PickedImage?> pick({bool camera = false}) async {
    final file = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    if (file == null) return null;
    return PickedImage(file.name, await file.readAsBytes());
  }

  @override
  Future<List<PickedImage>> pickMany({int limit = 6}) async {
    // Phones shrink while picking (and turn HEIC into JPEG); the app shrinks again on every
    // platform before upload, which also drops the photo's other data.
    final files = await _picker.pickMultiImage(maxWidth: 2048, maxHeight: 2048, imageQuality: 90, limit: limit >= 2 ? limit : null);
    return [for (final f in files.take(limit)) PickedImage(f.name, await f.readAsBytes())];
  }

  @override
  bool get hasCamera => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
}

final imagesProvider = Provider<PhotoPicker>((ref) => SystemImages());
