import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';

/// Session pictures' bytes (FEED_PLAN §6). Pictures are public, so they go out without the token.
/// Each is saved on disk under its name, which never changes, so a saved copy is never stale and
/// a picture is downloaded once. Flutter's image cache keeps the decoded ones in memory.
abstract class PictureStore {
  Future<Uint8List> load(String url);
}

class CachedPictureStore implements PictureStore {
  /// [directory] null: no disk cache (every load asks the server).
  CachedPictureStore(this._api, {this.directory, this.maxFiles = 600});

  final HiveApi _api;
  final Directory? directory;

  /// About 90 MB of card-sized pictures; the oldest go first.
  final int maxFiles;

  final _pending = <String, Future<Uint8List>>{};
  bool _trimmed = false;

  /// Only names the server makes are saved (no path tricks from a URL).
  static final _name = RegExp(r'^[A-Za-z0-9_-]{22}-(card|full)\.webp$');

  /// One download per picture, however many tiles ask for it at once.
  @override
  Future<Uint8List> load(String url) => _pending[url] ??= _load(url).whenComplete(() {
    // A block, not `=> _pending.remove(url)`: that returns this very future, and whenComplete
    // waits for a future its callback returns, so the picture would wait on itself forever.
    _pending.remove(url);
  });

  File? _fileFor(String url) {
    final directory = this.directory;
    final name = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
    if (directory == null || !_name.hasMatch(name)) return null;
    return File('${directory.path}${Platform.pathSeparator}$name');
  }

  Future<Uint8List> _load(String url) async {
    final file = _fileFor(url);
    if (file != null) {
      try {
        if (await file.exists()) return await file.readAsBytes();
      } on FileSystemException {
        // Fetch it again.
      }
    }
    final bytes = await _api.bytes(url, auth: false);
    if (file != null) unawaited(_save(file, bytes));
    return bytes;
  }

  Future<void> _save(File file, Uint8List bytes) async {
    try {
      await file.parent.create(recursive: true);
      // Written whole, then renamed: a half-written file is never read as a picture.
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      if (!_trimmed) {
        _trimmed = true;
        await _trim(file.parent);
      }
    } on FileSystemException {
      // The cache is only a speed-up.
    }
  }

  /// Keeps the folder to [maxFiles], dropping the least recently saved.
  Future<void> _trim(Directory directory) async {
    final files = [
      await for (final f in directory.list())
        if (f is File) f,
    ];
    if (files.length <= maxFiles) return;
    final dated = [for (final f in files) (f, (await f.stat()).modified)]..sort((a, b) => a.$2.compareTo(b.$2));
    for (final (f, _) in dated.take(files.length - maxFiles)) {
      await f.delete().catchError((Object _) => f);
    }
  }
}

final pictureStoreProvider = Provider<PictureStore>((ref) {
  final directory = kIsWeb ? null : Directory('${Directory.systemTemp.path}${Platform.pathSeparator}skillhive-pictures');
  return CachedPictureStore(ref.read(apiProvider), directory: directory);
});

/// A session picture as an [ImageProvider], loaded through the [PictureStore].
@immutable
class SessionPictureImage extends ImageProvider<SessionPictureImage> {
  const SessionPictureImage(this.url, this.store);

  final String url;
  final PictureStore store;

  @override
  Future<SessionPictureImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(SessionPictureImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await store.load(url);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is SessionPictureImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
