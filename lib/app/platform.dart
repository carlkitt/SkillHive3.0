import 'dart:async';

import 'package:app_links/app_links.dart';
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
// Pictures (ID photo at sign-up, profile photo)

class PickedImage {
  const PickedImage(this.name, this.bytes);
  final String name;
  final List<int> bytes;
}

abstract class PhotoPicker {
  /// [camera]: take a photo (phones); otherwise pick a file.
  Future<PickedImage?> pick({bool camera = false});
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
}

final imagesProvider = Provider<PhotoPicker>((ref) => SystemImages());
