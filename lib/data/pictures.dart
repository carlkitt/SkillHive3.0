import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:skillhive_core/skillhive_core.dart';

import '../models/feed.dart';

/// Adding pictures to a session (FEED_PLAN §3 "Adding pictures", F8).

/// The most a session holds; the server refuses a seventh.
const maxSessionPictures = 6;

/// Pictures go up at most this big on their longer side.
const uploadMaxSide = 2048;

// ---------------------------------------------------------------------------------------------
// Shrinking before upload

class PictureProblem implements Exception {
  const PictureProblem(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Makes a picked photo small enough to send: at most [uploadMaxSide] px, as a JPEG, upright,
/// without the photo's other data (a phone's GPS location). Replaceable in tests.
abstract class PictureShrinker {
  Future<Uint8List> shrink(Uint8List input);
}

class DevicePictureShrinker implements PictureShrinker {
  @override
  Future<Uint8List> shrink(Uint8List input) async {
    final ui.Codec codec;
    try {
      // The platform's decoder turns the photo upright and scales it while decoding, which is
      // far quicker than decoding it whole.
      codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(input),
        getTargetSize: (w, h) {
          final longest = math.max(w, h);
          if (longest <= uploadMaxSide) return ui.TargetImageSize(width: w, height: h);
          final scale = uploadMaxSide / longest;
          return ui.TargetImageSize(width: (w * scale).round(), height: (h * scale).round());
        },
      );
    } catch (_) {
      throw PictureProblem(_isHeic(input) ? 'HEIC photos can’t be opened here. Save it as a JPEG first.' : 'That file isn’t a picture we can use. Choose a JPEG, PNG or WebP.');
    }
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    final height = image.height;
    image.dispose();
    codec.dispose();
    if (rgba == null) throw const PictureProblem('That picture couldn’t be read. Try another one.');
    // Encoding is the slow part: off the UI thread.
    return compute(_encodeJpeg, (rgba.buffer.asUint8List(), width, height));
  }

  static bool _isHeic(Uint8List b) {
    if (b.length < 12) return false;
    final brand = String.fromCharCodes(b.sublist(4, 12));
    return brand.startsWith('ftyp') && const ['heic', 'heix', 'mif1', 'msf1', 'hevc'].contains(brand.substring(4));
  }
}

/// RGBA (premultiplied) → a JPEG on white. Nothing but the pixels is written.
Uint8List _encodeJpeg((Uint8List, int, int) input) {
  final (rgba, width, height) = input;
  final out = img.Image(width: width, height: height);
  var i = 0;
  for (final p in out) {
    final a = rgba[i + 3];
    // Premultiplied over white: transparent parts of a PNG turn white, not black.
    p
      ..r = rgba[i] + 255 - a
      ..g = rgba[i + 1] + 255 - a
      ..b = rgba[i + 2] + 255 - a;
    i += 4;
  }
  return img.encodeJpg(out, quality: 85);
}

final pictureShrinkerProvider = Provider<PictureShrinker>((ref) => DevicePictureShrinker());

// ---------------------------------------------------------------------------------------------
// The editor's pictures

enum DraftStatus { preparing, waiting, uploading, done, failed }

/// One picture in the editor: being prepared, waiting to upload, uploading, on the server, or failed.
class PictureDraft {
  PictureDraft._(this.key, {this.uploaded, required this.status});

  final int key;

  /// The shrunk JPEG, until it's uploaded.
  Uint8List? bytes;

  /// The picture on the server, once uploaded.
  SessionPicture? uploaded;
  DraftStatus status;

  /// 0 to 1 while uploading.
  double progress = 0;
  String? error;

  bool get isDone => status == DraftStatus.done;
  bool get isBusy => status == DraftStatus.preparing || status == DraftStatus.uploading;
}

/// The pictures in the session editor. New sessions upload theirs after the session is created
/// ([uploadAll]); an existing session's go up as they're added ([sessionId] set).
class PictureDrafts extends ChangeNotifier {
  PictureDrafts({required this.api, required this.shrinker, this.sessionId, List<SessionPicture> existing = const []}) {
    for (final p in existing) {
      _items.add(PictureDraft._(_next++, uploaded: p, status: DraftStatus.done));
    }
  }

  final HiveApi api;
  final PictureShrinker shrinker;

  /// Set once the session exists; from then on, changes reach the server straight away.
  String? sessionId;

  final _items = <PictureDraft>[];
  int _next = 0;
  bool _disposed = false;

  List<PictureDraft> get items => List.unmodifiable(_items);
  int get room => maxSessionPictures - _items.length;
  bool get busy => _items.any((d) => d.isBusy);
  bool get anyFailed => _items.any((d) => d.status == DraftStatus.failed);
  bool get allSettled => _items.every((d) => d.isDone || d.status == DraftStatus.failed);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Adds picked photos (as many as fit), shrinking each first. Returns how many didn't fit.
  Future<int> add(List<Uint8List> photos) async {
    final fit = photos.take(math.max(0, room)).toList();
    final drafts = [for (final _ in fit) PictureDraft._(_next++, status: DraftStatus.preparing)];
    _items.addAll(drafts);
    _changed();
    for (var i = 0; i < fit.length; i++) {
      final d = drafts[i];
      try {
        d.bytes = await shrinker.shrink(fit[i]);
        d.status = DraftStatus.waiting;
      } on PictureProblem catch (e) {
        _items.remove(d);
        d.error = e.message;
        _changed();
        rethrow;
      }
      _changed();
      if (sessionId != null) await _upload(d);
    }
    return photos.length - fit.length;
  }

  /// Uploads every picture not on the server yet, one at a time. A failure doesn't stop the rest.
  Future<void> uploadAll() async {
    for (final d in [..._items]) {
      if (d.status == DraftStatus.waiting || d.status == DraftStatus.failed) await _upload(d);
    }
    // The order chosen before upload is the order they were sent in: nothing more to do.
  }

  Future<void> retry(PictureDraft d) => _upload(d);

  Future<void> _upload(PictureDraft d) async {
    final id = sessionId;
    final bytes = d.bytes;
    if (id == null || bytes == null || !_items.contains(d)) return;
    d
      ..status = DraftStatus.uploading
      ..progress = 0
      ..error = null;
    _changed();
    try {
      final res = await api.upload(
        '/tutor/sessions/$id/images',
        fileField: 'image',
        fileBytes: bytes,
        filename: 'picture.jpg',
        onProgress: (sent, total) {
          d.progress = total > 0 ? sent / total : 0;
          _changed();
        },
      );
      d
        ..uploaded = SessionPicture.fromJson(res.obj('image'))
        ..bytes = null
        ..status = DraftStatus.done;
    } on ApiException catch (e) {
      d
        ..status = DraftStatus.failed
        ..error = e.displayMessage;
    }
    _changed();
    // Uploaded out of the order shown (a retry): put the server's order right.
    if (d.isDone && _items.indexOf(d) != _items.where((x) => x.isDone).length - 1) await _sendOrder();
  }

  /// Takes a picture away (from the server too, once it's there).
  Future<void> remove(PictureDraft d) async {
    final id = sessionId;
    final uploaded = d.uploaded;
    if (id != null && uploaded != null) await api.delete('/tutor/sessions/$id/images/${uploaded.id}');
    _items.remove(d);
    _changed();
  }

  /// Moves a picture; the first is the cover.
  Future<void> move(int from, int to) async {
    if (from == to || from < 0 || from >= _items.length) return;
    final d = _items.removeAt(from);
    _items.insert(to.clamp(0, _items.length), d);
    _changed();
    await _sendOrder();
  }

  /// The server's order follows the editor's (only the uploaded ones, and only once all are).
  Future<void> _sendOrder() async {
    final id = sessionId;
    if (id == null || _items.isEmpty || !_items.every((d) => d.isDone)) return;
    await api.put('/tutor/sessions/$id/images/order', body: {'ids': [for (final d in _items) d.uploaded!.id]});
  }
}
