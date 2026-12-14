import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../data/picture_cache.dart';
import '../data/pictures.dart';
import '../models/feed.dart';
import '../models/models.dart';
import 'hive_glow.dart';
import 'hive_look.dart';

/// Session pictures on screen (FEED_PLAN §3): the feed's grid, the full-screen viewer, the
/// session page's strip and the editor's picker.

const _gap = 2.0;

/// A session without pictures: its hive's colours, a honeycomb and the hive's icon on a disc;
/// honey and a bee while the hive isn't known.
class CategoryCover extends StatelessWidget {
  const CategoryCover({super.key, required this.category, this.wide = false});

  final CategoryRef? category;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = HiveLook.of(context);
    final base = category?.color ?? HiveLook.honey;
    final tint = categoryTint(context, base);
    final disc = look.dark ? look.card : Colors.white;
    return GlowCard(
      radius: 0,
      backdrop: Backdrop(
        degrees: 150,
        colors: [tint.bg, Color.lerp(tint.bg, base, look.dark ? 0.3 : 0.5)!],
        glows: [
          Glow(Colors.white.withValues(alpha: look.dark ? 0.08 : 0.5), x: 0.15, y: 0.1, rx: 0.6, ry: 0.7),
          Glow(base.withValues(alpha: 0.25), x: 1, y: 1, rx: 0.7, ry: 0.8),
        ],
      ),
      sparkles: Sparkles(
        hexes: [
          FloatingHex(x: 0.08, y: 0.14, width: 34, height: 39, color: Colors.white.withValues(alpha: 0.22), period: 9),
          FloatingHex(x: 0.78, y: 0.12, width: 54, height: 62, color: Colors.white.withValues(alpha: 0.18), period: 11, delay: 1),
          FloatingHex(x: 0.68, y: 0.58, width: 22, height: 25, color: Colors.white.withValues(alpha: 0.26), period: 8, delay: 2),
          FloatingHex(x: 0.2, y: 0.56, width: 18, height: 21, color: base.withValues(alpha: 0.16), period: 7, delay: 0.5),
        ],
      ),
      child: SizedBox.expand(
        child: Stack(
          children: [
            Positioned.fill(child: HexPattern(opacity: look.dark ? 0.08 : 0.22, color: Colors.white)),
            Align(
              alignment: const Alignment(0, -0.15),
              child: Container(
                width: wide ? 112 : 84,
                height: wide ? 112 : 84,
                decoration: BoxDecoration(
                  color: disc,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: base.withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 6))],
                ),
                child: Icon(
                  category == null ? Icons.emoji_nature_rounded : categoryIcon(category!.icon),
                  size: wide ? 54 : 40,
                  color: readableOn(base, disc, 3),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One picture filling its box: its main colour first, then the picture fading in. Lists and the
/// feed load the card-sized copy, decoded no bigger than shown; the viewer loads the full one.
class SessionPictureView extends ConsumerWidget {
  const SessionPictureView(this.picture, {super.key, this.full = false, this.fit = BoxFit.cover});

  final SessionPicture picture;
  final bool full;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(pictureStoreProvider);
    return LayoutBuilder(
      builder: (context, box) {
        ImageProvider image = SessionPictureImage(full ? picture.fullUrl : picture.cardUrl, store);
        if (!full && box.maxWidth.isFinite && box.maxHeight.isFinite) {
          // Wide enough to cover the box once cropped, and no wider.
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final width = (math.max(box.maxWidth, box.maxHeight * picture.aspectRatio) * dpr).ceil();
          if (width > 0) image = ResizeImage(image, width: width, allowUpscaling: false);
        }
        return ColoredBox(
          color: picture.color,
          child: Image(
            image: image,
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            semanticLabel: 'Session picture',
            frameBuilder: (context, child, frame, sync) => sync
                ? child
                : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 220), child: child),
            errorBuilder: (_, _, _) => Center(child: Icon(Icons.image_not_supported_outlined, color: Colors.white.withValues(alpha: 0.8))),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The feed's grid

/// The pictures across a card's width, laid out like the photos in a Facebook post: 1 keeps its
/// own shape (between 4:5 and 1.91:1); 2 side by side; 3 one big and two stacked; 4 a 2×2 grid;
/// 5 or 6 two over three, with "+1" on the fifth when there are 6.
class PictureGrid extends StatelessWidget {
  const PictureGrid({super.key, required this.pictures, required this.onOpen});

  final List<SessionPicture> pictures;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = pictures;
    if (p.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        Widget tile(int i, {String? more}) => _Tile(key: ValueKey('picture-tile-$i'), picture: p[i], more: more, onTap: () => onOpen(i));
        Widget row(List<Widget> children) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: _gap), Expanded(child: children[i])],
          ],
        );
        Widget column(List<Widget> children) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: _gap), Expanded(child: children[i])],
          ],
        );
        final (double height, Widget layout) = switch (p.length) {
          1 => (w / p[0].aspectRatio.clamp(0.8, 1.91), tile(0)),
          2 => (w * 0.62, row([tile(0), tile(1)])),
          3 => (w * 0.75, row([tile(0), column([tile(1), tile(2)])])),
          4 => (w * 0.85, column([row([tile(0), tile(1)]), row([tile(2), tile(3)])])),
          _ => (
            w * 0.85,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 6, child: row([tile(0), tile(1)])),
                const SizedBox(height: _gap),
                Expanded(flex: 4, child: row([tile(2), tile(3), tile(4, more: p.length > 5 ? '+${p.length - 5}' : null)])),
              ],
            ),
          ),
        };
        return SizedBox(height: height, width: w, child: layout);
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.picture, required this.onTap, this.more});

  final SessionPicture picture;
  final VoidCallback onTap;
  final String? more;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: more == null ? 'Open picture' : 'Open pictures, $more more',
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SessionPictureView(picture),
              if (more != null)
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: Center(
                    child: Text(more!, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The viewer

/// Opens the pictures full screen at [index]: swipe or arrow keys between them, pinch or the
/// mouse wheel to zoom, back or Esc to close.
Future<void> openPictureViewer(BuildContext context, {required List<SessionPicture> pictures, required int index, required String title, VoidCallback? onBook}) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      barrierColor: Colors.black,
      pageBuilder: (_, _, _) => PictureViewer(pictures: pictures, initialIndex: index, title: title, onBook: onBook),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ),
  );
}

class PictureViewer extends StatefulWidget {
  const PictureViewer({super.key, required this.pictures, required this.initialIndex, required this.title, this.onBook});

  final List<SessionPicture> pictures;
  final int initialIndex;
  final String title;
  final VoidCallback? onBook;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer> {
  late final _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  final _focus = FocusNode();

  @override
  void dispose() {
    _pages.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final next = (_index + delta).clamp(0, widget.pictures.length - 1);
    if (next == _index) return;
    _pages.animateToPage(next, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.pictures.length;
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
      _ => false,
    };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              PageView.builder(
                key: const ValueKey('viewer-pages'),
                controller: _pages,
                itemCount: count,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: widget.pictures[i].aspectRatio,
                      child: SessionPictureView(widget.pictures[i], full: true, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('viewer-close'),
                        tooltip: 'Close',
                        color: Colors.white,
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                      ),
                      Text('${_index + 1} / $count', key: const ValueKey('viewer-position'), style: const TextStyle(color: Colors.white)),
                    ],
                  ),
                ),
              ),
              if (desktop && count > 1) ...[
                if (_index > 0) _Arrow(left: true, onPressed: () => _go(-1)),
                if (_index < count - 1) _Arrow(left: false, onPressed: () => _go(1)),
              ],
              if (widget.onBook != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onBook!();
                          },
                          icon: const Icon(Icons.event_available_rounded),
                          label: const Text('Book'),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.left, required this.onPressed});

  final bool left;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: left ? Alignment.centerLeft : Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: IconButton.filledTonal(
          tooltip: left ? 'Previous picture' : 'Next picture',
          onPressed: onPressed,
          icon: Icon(left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The session page's strip

/// The session page's pictures as a swipeable strip with dots; a tap opens the viewer.
class PictureStrip extends StatefulWidget {
  const PictureStrip({super.key, required this.pictures, required this.title, this.onBook});

  final List<SessionPicture> pictures;
  final String title;
  final VoidCallback? onBook;

  @override
  State<PictureStrip> createState() => _PictureStripState();
}

class _PictureStripState extends State<PictureStrip> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.pictures;
    if (p.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final height = (box.maxWidth * 0.62).clamp(180.0, 380.0);
        return Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(HiveTheme.cardRadius),
              child: SizedBox(
                height: height,
                child: PageView.builder(
                  key: const ValueKey('picture-strip'),
                  itemCount: p.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) => GestureDetector(
                    onTap: () => openPictureViewer(context, pictures: p, index: i, title: widget.title, onBook: widget.onBook),
                    child: MouseRegion(cursor: SystemMouseCursors.click, child: SessionPictureView(p[i])),
                  ),
                ),
              ),
            ),
            if (p.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < p.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _index ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i == _index ? HiveColors.honey : Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------------------------
// The editor's picker

/// The session editor's pictures: add (gallery, or camera on phones), remove, drag to reorder,
/// with each upload's progress and Retry. The first one is the cover.
class PicturePicker extends StatelessWidget {
  const PicturePicker({super.key, required this.drafts, required this.onAdd});

  final PictureDrafts drafts;

  /// Opens the picker; the screen shrinks and adds what was chosen.
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: drafts,
      builder: (context, _) {
        final items = drafts.items;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Pictures (optional, up to $maxSessionPictures)', style: theme.textTheme.titleSmall)),
                Text('Show what you’ll teach', style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 104,
              child: ReorderableListView.builder(
                key: const ValueKey('picture-picker'),
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                itemCount: items.length,
                onReorderItem: (from, to) => drafts.move(from, to),
                footer: items.length < maxSessionPictures ? _AddTile(onTap: onAdd) : null,
                itemBuilder: (context, i) => Padding(
                  key: ValueKey('draft-${items[i].key}'),
                  padding: const EdgeInsets.only(right: 8),
                  child: ReorderableDelayedDragStartListener(
                    index: i,
                    child: _DraftTile(draft: items[i], cover: i == 0, onRemove: () => _remove(context, items[i]), onRetry: () => drafts.retry(items[i])),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              items.length > 1 ? 'Drag to reorder. The first one is the cover.' : 'The first one is the cover.',
              style: theme.textTheme.bodySmall,
            ),
            Text(
              'No ID cards, nobody’s face without their permission, nothing you wouldn’t show in class.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        );
      },
    );
  }

  Future<void> _remove(BuildContext context, PictureDraft d) async {
    try {
      await drafts.remove(d);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is ApiException ? e.displayMessage : 'That picture couldn’t be removed.'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 96,
      height: 96,
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: scheme.outlineVariant)),
        child: InkWell(
          key: const ValueKey('picture-add'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Icon(Icons.add_photo_alternate_outlined, color: scheme.onSurfaceVariant), const SizedBox(height: 4), const Text('Add')],
          ),
        ),
      ),
    );
  }
}

class _DraftTile extends StatelessWidget {
  const _DraftTile({required this.draft, required this.cover, required this.onRemove, required this.onRetry});

  final PictureDraft draft;
  final bool cover;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final Widget picture = d.uploaded != null
        ? SessionPictureView(d.uploaded!)
        : d.bytes != null
        ? Image.memory(d.bytes!, fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, _, _) => const ColoredBox(color: HiveColors.line))
        : const ColoredBox(color: HiveColors.line);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 96,
        height: 96,
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture,
            if (d.status == DraftStatus.preparing || d.status == DraftStatus.uploading)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.4),
                child: Center(
                  child: d.status == DraftStatus.uploading
                      ? Text('${(d.progress * 100).round()} %', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))
                      : const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                ),
              ),
            if (d.status == DraftStatus.failed)
              ColoredBox(
                color: HiveColors.ember.withValues(alpha: 0.75),
                child: Center(
                  child: TextButton(
                    key: ValueKey('draft-retry-${d.key}'),
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: onRetry,
                    child: const Text('Retry'),
                  ),
                ),
              ),
            if (cover)
              Positioned(
                left: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: HiveColors.honey, borderRadius: BorderRadius.circular(6)),
                  child: const Text('COVER', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: HiveColors.propolis)),
                ),
              ),
            if (!d.isBusy)
              Positioned(
                right: 2,
                top: 2,
                child: IconButton.filled(
                  key: ValueKey('draft-remove-${d.key}'),
                  tooltip: 'Remove picture',
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                  onPressed: onRemove,
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Lists

/// A session's cover as a small square beside it in category and search lists.
class CoverThumb extends ConsumerWidget {
  const CoverThumb({super.key, required this.url, this.size = 56});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(pictureStoreProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: HiveColors.line,
          child: Image(
            image: ResizeImage(SessionPictureImage(url, store), width: (size * dpr * 2).ceil(), allowUpscaling: false),
            fit: BoxFit.cover,
            semanticLabel: 'Session picture',
            errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, color: HiveColors.muted),
          ),
        ),
      ),
    );
  }
}
