import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/hive_api.dart';

/// An image behind the API's signed-in file routes (`/api/v1/files/...`): avatars, shop art,
/// ID photos and receipts. Plain `Image.network` can't send the access token, so the bytes come
/// through [HiveApi] and a few dozen recent images are kept in memory.
class AuthImage extends StatefulWidget {
  const AuthImage({
    super.key,
    required this.api,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.placeholder,
  });

  final HiveApi api;
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final String? semanticLabel;
  final Widget? placeholder;

  // Map literals keep insertion order, so the first key is the least recently used.
  static final _cache = <String, Uint8List>{};
  static const _cacheSize = 60;

  /// Forget a cached image (after a new upload replaced it).
  static void evict(String url) => _cache.remove(url);

  @override
  State<AuthImage> createState() => _AuthImageState();
}

class _AuthImageState extends State<AuthImage> {
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = _load();
  }

  @override
  void didUpdateWidget(AuthImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _bytes = _load();
  }

  Future<Uint8List> _load() async {
    final cached = AuthImage._cache.remove(widget.url);
    if (cached != null) {
      AuthImage._cache[widget.url] = cached;
      return cached;
    }
    final bytes = await widget.api.bytes(widget.url);
    AuthImage._cache[widget.url] = bytes;
    while (AuthImage._cache.length > AuthImage._cacheSize) {
      AuthImage._cache.remove(AuthImage._cache.keys.first);
    }
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) {
        if (snap.hasData) {
          return Image.memory(
            snap.data!,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            semanticLabel: widget.semanticLabel,
            gaplessPlayback: true,
          );
        }
        return SizedBox(
          width: widget.width,
          height: widget.height,
          child:
              widget.placeholder ??
              ColoredBox(
                color: scheme.surfaceContainer,
                child: Center(
                  child: snap.hasError
                      ? Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant, semanticLabel: 'Image unavailable')
                      : const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              ),
        );
      },
    );
  }
}
