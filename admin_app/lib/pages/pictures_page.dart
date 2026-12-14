import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

/// Pictures appear as soon as tutors add them, so admins look through the newest here and remove
/// one that breaks the rules, with a reason the tutor is told (FEED_PLAN F9).
class PicturesPage extends ConsumerStatefulWidget {
  const PicturesPage({super.key});

  @override
  ConsumerState<PicturesPage> createState() => _PicturesPageState();
}

class _PicturesPageState extends ConsumerState<PicturesPage> {
  int _page = 1;

  Future<void> _remove(AdminPicture p) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Remove this picture?',
      intro: 'It leaves ${p.sessionTitle} at once. ${p.tutorName} is told why and can add another.',
      fields: const [
        TextSpec(
          'reason',
          'Reason',
          required: true,
          lines: 2,
          maxLength: 300,
          hint: 'e.g. Shows a student ID card',
          help: 'The tutor sees this. Kept in the audit log.',
        ),
      ],
      submit: 'Remove picture',
      danger: true,
      onSubmit: (v) => api.post('/admin/sessions/${p.sessionId}/images/${p.id}/remove', body: v),
    );
    if (values == null) return;
    ref.invalidate(adminPicturesProvider);
    if (mounted) showInfo(context, 'Picture removed. ${p.tutorName} was told.');
  }

  Future<void> _view(AdminPicture p) async {
    final api = ref.read(apiProvider);
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900, maxHeight: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: ColoredBox(
                  color: Colors.black,
                  child: AspectRatio(
                    aspectRatio: p.width / p.height,
                    child: AuthImage(api: api, url: p.fullUrl, fit: BoxFit.contain, semanticLabel: 'Picture on ${p.sessionTitle}'),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(child: TwoLine(p.sessionTitle, '${p.tutorName} · added ${HiveFormat.dateTime(p.addedAt)}')),
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: HiveColors.ember, foregroundColor: HiveColors.white),
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.hide_image_outlined),
                      label: const Text('Remove'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (remove == true && mounted) await _remove(p);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(adminPicturesProvider(_page));
    return PageFrame(
      title: 'Pictures',
      subtitle: 'Session pictures, newest first. No ID cards, nobody’s face without their permission, nothing you wouldn’t show in class.',
      child: AsyncView(
        value: list,
        onRetry: () => ref.invalidate(adminPicturesProvider(_page)),
        data: (page) {
          if (page.items.isEmpty) {
            return const EmptyState(
              icon: Icons.photo_library_outlined,
              title: 'No pictures yet',
              body: 'Pictures tutors add to their sessions show up here as soon as they’re added.',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 300,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: page.items.length,
                  itemBuilder: (context, i) {
                    final p = page.items[i];
                    return _PictureCard(key: ValueKey('picture-${p.id}'), picture: p, onOpen: () => _view(p), onRemove: () => _remove(p));
                  },
                ),
              ),
              Pager(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
            ],
          );
        },
      ),
    );
  }
}

class _PictureCard extends ConsumerWidget {
  const _PictureCard({super.key, required this.picture, required this.onOpen, required this.onRemove});

  final AdminPicture picture;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = picture;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: InkWell(
              key: ValueKey('picture-open-${p.id}'),
              onTap: onOpen,
              child: AuthImage(
                api: ref.watch(apiProvider),
                url: p.cardUrl,
                semanticLabel: 'Picture on ${p.sessionTitle}',
                placeholder: ColoredBox(color: _hex(p.color) ?? Theme.of(context).colorScheme.surfaceContainer),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.sessionTitle, style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        '${p.tutorName} · ${HiveFormat.ago(p.addedAt)}',
                        style: text.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (!p.sessionActive) ...[const SizedBox(height: 4), const StatusChip('Session hidden', tone: Tone.warn)],
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('picture-remove-${p.id}'),
                  tooltip: 'Remove',
                  onPressed: onRemove,
                  icon: const Icon(Icons.hide_image_outlined),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The picture's main colour ("#336699"), shown while it loads.
Color? _hex(String? hex) {
  final v = int.tryParse((hex ?? '').replaceFirst('#', ''), radix: 16);
  return v == null || hex!.length != 7 ? null : Color(0xFF000000 | v);
}
