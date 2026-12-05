import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../app/files.dart';
import '../app/session.dart';
import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';

const _missionEvents = [
  ('login', 'Logs in'),
  ('booking_made', 'Books a session'),
  ('session_attended', 'Attends a session'),
  ('session_taught', 'Teaches a session'),
  ('message_sent', 'Sends a message'),
  ('review_posted', 'Posts a review'),
  ('leaderboard_viewed', 'Opens the leaderboard'),
  ('friend_referred', 'Invites a friend'),
];

Color? _hex(String s) {
  final v = int.tryParse(s.replaceFirst('#', ''), radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// "2026-12-06" → the start of that Manila day, as the API expects; empty clears it.
String? _manilaDay(Object? ymd) {
  final s = (ymd as String?)?.trim() ?? '';
  return s.isEmpty ? null : '${s}T00:00:00+08:00';
}

String _ymd(DateTime? at) => at == null ? '' : HiveFormat.manilaYmd(at);

/// Categories (the honeycomb), featured tutors, the points shop and missions.
class CatalogPage extends StatelessWidget {
  const CatalogPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 4,
      child: PageFrame(
        title: 'Catalog',
        subtitle: 'What students see on the home screen and in the shop.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [Tab(text: 'Categories'), Tab(text: 'Featured tutors'), Tab(text: 'Shop items'), Tab(text: 'Missions')],
              ),
            ),
            SizedBox(height: 16),
            Expanded(child: TabBarView(children: [_CategoriesTab(), _FeaturedTab(), _ShopTab(), _MissionsTab()])),
          ],
        ),
      ),
    );
  }
}

class _TabFrame extends StatelessWidget {
  const _TabFrame({required this.intro, required this.action, required this.child});

  final String intro;
  final Widget action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [Expanded(child: Text(intro, style: Theme.of(context).textTheme.bodyMedium)), action]),
        const SizedBox(height: 12),
        Expanded(child: child),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Categories

class _CategoriesTab extends ConsumerWidget {
  const _CategoriesTab();

  List<FieldSpec> _fields([Category? c]) => [
    TextSpec('name', 'Name', initial: c?.name, required: true, maxLength: 60),
    TextSpec('slug', 'Web name', initial: c?.slug, maxLength: 60, hint: 'web-development', help: c == null ? 'Made from the name when left empty.' : null),
    TextSpec('description', 'Description', initial: c?.description, lines: 2, maxLength: 300),
    TextSpec('icon', 'Icon', initial: c?.icon, maxLength: 40, hint: 'code', help: 'A Material icon name, e.g. code, calculate, brush.'),
    TextSpec('color', 'Colour', initial: c?.color, maxLength: 7, hint: '#F7A21B'),
    IntSpec('sortOrder', 'Order', initial: c?.sortOrder, min: 0, max: 10000, help: 'Lower numbers come first.'),
    SwitchSpec('active', 'Shown to students', initial: c?.active ?? true),
  ];

  Future<void> _save(BuildContext context, WidgetRef ref, [Category? c]) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: c == null ? 'New category' : 'Edit ${c.name}',
      fields: _fields(c),
      onSubmit: (v) => c == null ? api.post('/admin/catalog/categories', body: v) : api.patch('/admin/catalog/categories/${c.id}', body: v),
    );
    if (values != null) {
      ref.invalidate(categoriesProvider);
      if (context.mounted) showInfo(context, 'Saved.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(categoriesProvider);
    return _TabFrame(
      intro: 'The honeycomb on the home screen.',
      action: FilledButton.icon(onPressed: () => _save(context, ref), icon: const Icon(Icons.add), label: const Text('New category')),
      child: AsyncView(
        value: list,
        onRetry: () => ref.invalidate(categoriesProvider),
        data: (items) => HiveTable<Category>(
          columns: const [
            TableCol('Category', flex: 3),
            TableCol('Web name', flex: 2),
            TableCol('Sessions', flex: 1, numeric: true),
            TableCol('Featured', flex: 1, numeric: true),
            TableCol('Order', flex: 1, numeric: true),
            TableCol('Shown', flex: 1),
          ],
          rows: items,
          onTap: (c) => _save(context, ref, c),
          empty: const EmptyState(icon: Icons.hexagon_outlined, title: 'No categories yet'),
          cells: (c) => [
            Row(
              children: [
                Container(width: 14, height: 14, decoration: BoxDecoration(color: _hex(c.color) ?? HiveColors.honey, borderRadius: BorderRadius.circular(4))),
                const SizedBox(width: 10),
                Expanded(child: TwoLine(c.name, c.description)),
              ],
            ),
            Text(c.slug, overflow: TextOverflow.ellipsis),
            Text('${c.sessionCount}'),
            Text('${c.featuredCount}'),
            Text('${c.sortOrder}'),
            StatusChip(c.active ? 'Shown' : 'Hidden', tone: c.active ? Tone.good : Tone.neutral),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Featured tutors

class _FeaturedTab extends ConsumerWidget {
  const _FeaturedTab();

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final List<Category> categories;
    try {
      categories = [for (final c in (await ref.read(apiProvider).get('/admin/catalog/categories')).objs('categories')) Category.fromJson(c)];
    } catch (e) {
      if (context.mounted) showProblem(context, e);
      return;
    }
    if (!context.mounted) return;
    if (categories.isEmpty) {
      showInfo(context, 'Add a category first.');
      return;
    }
    final tutor = await showDialog<AdminUser>(context: context, builder: (_) => const _TutorPicker());
    if (tutor == null || !context.mounted) return;
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: 'Feature ${tutor.fullName}',
      fields: [
        ChoiceSpec<String>('categoryId', 'In category', options: [for (final c in categories) (c.id, c.name)], initial: categories.first.id),
        const IntSpec('sortOrder', 'Order', min: 0, max: 10000, help: 'Lower numbers come first.'),
        const TextSpec('startsAt', 'From (optional)', hint: 'YYYY-MM-DD'),
        const TextSpec('endsAt', 'Until (optional)', hint: 'YYYY-MM-DD'),
      ],
      submit: 'Feature',
      onSubmit: (v) => api.post('/admin/catalog/featured', body: {
        ...v,
        'tutorId': tutor.id,
        'startsAt': ?_manilaDay(v['startsAt']),
        'endsAt': ?_manilaDay(v['endsAt']),
      }),
    );
    if (values != null) {
      ref.invalidate(featuredProvider);
      ref.invalidate(categoriesProvider);
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, FeaturedPick f) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: '${f.tutor?.fullName ?? 'Tutor'} in ${f.categoryName}',
      fields: [
        IntSpec('sortOrder', 'Order', initial: f.sortOrder, min: 0, max: 10000),
        SwitchSpec('active', 'Featured', initial: f.active),
        TextSpec('startsAt', 'From (optional)', initial: _ymd(f.startsAt), hint: 'YYYY-MM-DD', nullIfEmpty: true),
        TextSpec('endsAt', 'Until (optional)', initial: _ymd(f.endsAt), hint: 'YYYY-MM-DD', nullIfEmpty: true),
      ],
      onSubmit: (v) => api.patch('/admin/catalog/featured/${f.id}', body: {...v, 'startsAt': _manilaDay(v['startsAt']), 'endsAt': _manilaDay(v['endsAt'])}),
    );
    if (values != null) ref.invalidate(featuredProvider);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, FeaturedPick f) async {
    final ok = await confirm(context, title: 'Stop featuring ${f.tutor?.fullName ?? 'this tutor'}?', body: 'They stay a tutor; they just leave the ${f.categoryName} featured row.', action: 'Remove', danger: true);
    if (!ok || !context.mounted) return;
    if (await runAction(context, () => ref.read(apiProvider).delete('/admin/catalog/featured/${f.id}'), done: 'Removed.')) {
      ref.invalidate(featuredProvider);
      ref.invalidate(categoriesProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(featuredProvider);
    return _TabFrame(
      intro: 'Tutors shown first in each category.',
      action: FilledButton.icon(onPressed: () => _add(context, ref), icon: const Icon(Icons.add), label: const Text('Feature a tutor')),
      child: AsyncView(
        value: list,
        onRetry: () => ref.invalidate(featuredProvider),
        data: (items) => HiveTable<FeaturedPick>(
          columns: const [
            TableCol('Tutor', flex: 3),
            TableCol('Category', flex: 2),
            TableCol('Dates', flex: 3),
            TableCol('Order', flex: 1, numeric: true),
            TableCol('Status', flex: 2),
            TableCol('', flex: 1),
          ],
          rows: items,
          onTap: (f) => _edit(context, ref, f),
          empty: const EmptyState(icon: Icons.star_outline, title: 'No featured tutors'),
          cells: (f) => [
            TwoLine(f.tutor?.fullName ?? 'Removed account', f.tutor == null ? null : '@${f.tutor!.username}'),
            Text(f.categoryName, overflow: TextOverflow.ellipsis),
            Text(f.startsAt == null && f.endsAt == null ? 'Always' : '${f.startsAt == null ? 'Now' : HiveFormat.date(f.startsAt)} – ${f.endsAt == null ? 'open' : HiveFormat.date(f.endsAt)}'),
            Text('${f.sortOrder}'),
            StatusChip(f.showing ? 'Showing' : (f.active ? 'Scheduled' : 'Off'), tone: f.showing ? Tone.good : Tone.neutral),
            IconButton(tooltip: 'Remove', onPressed: () => _remove(context, ref, f), icon: const Icon(Icons.delete_outline)),
          ],
        ),
      ),
    );
  }
}

class _TutorPicker extends ConsumerStatefulWidget {
  const _TutorPicker();

  @override
  ConsumerState<_TutorPicker> createState() => _TutorPickerState();
}

class _TutorPickerState extends ConsumerState<_TutorPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final tutors = ref.watch(usersProvider((q: _q, role: 'tutor', status: 'active', sort: 'name', page: 1)));
    return AlertDialog(
      title: const Text('Choose a tutor'),
      content: SizedBox(
        width: 440,
        height: 420,
        child: Column(
          children: [
            SearchBox(hint: 'Name or username', width: 440, onChanged: (q) => setState(() => _q = q)),
            const SizedBox(height: 8),
            Expanded(
              child: AsyncView(
                value: tutors,
                data: (page) => page.items.isEmpty
                    ? const EmptyState(icon: Icons.person_search, title: 'No tutors found')
                    : ListView(
                        children: [
                          for (final t in page.items)
                            ListTile(
                              leading: HexAvatar(initials: t.profile.initials, size: 36, borderColor: null),
                              title: Text(t.fullName),
                              subtitle: Text('@${t.username}${t.tutorRating == null ? '' : ' · ★ ${t.tutorRating!.toStringAsFixed(1)}'}'),
                              onTap: () => Navigator.pop(context, t),
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Shop items

class _ShopTab extends ConsumerWidget {
  const _ShopTab();

  List<FieldSpec> _fields(ShopItem? i) => [
    if (i == null) const ChoiceSpec<String>('kind', 'Kind', options: [('border', 'Avatar border'), ('badge', 'Badge'), ('voucher', 'Voucher')], initial: 'border'),
    TextSpec('name', 'Name', initial: i?.name, required: true, maxLength: 80),
    TextSpec('description', 'Description', initial: i?.description, lines: 2, maxLength: 300),
    IntSpec('pricePoints', 'Price in points', initial: i?.pricePoints, required: true, min: 0, max: 1000000),
    IntSpec('minLevel', 'From level', initial: i?.minLevel ?? 1, min: 1, max: 100),
    if (i == null || i.kind == 'voucher') ...[
      IntSpec('percentOff', 'Voucher: percent off', initial: i?.percentOff, min: 1, max: 100, help: 'Vouchers only. Give a percentage or Honey off, not both.'),
      IntSpec('honeyOff', 'Voucher: Honey off', initial: i?.honeyOff, min: 1, max: 100000),
      TextSpec('code', 'Voucher code (optional)', initial: i?.code, maxLength: 30),
    ],
    IntSpec('sortOrder', 'Order', initial: i?.sortOrder, min: 0, max: 10000),
    SwitchSpec('active', 'On sale', initial: i?.active ?? true),
  ];

  Map<String, Object?> _body(Map<String, Object?> v, ShopItem? i) {
    final kind = i?.kind ?? v['kind'];
    final voucher = {'percentOff': ?v['percentOff'], 'honeyOff': ?v['honeyOff'], 'code': ?v['code']};
    return {
      for (final e in v.entries)
        if (!const {'percentOff', 'honeyOff', 'code'}.contains(e.key)) e.key: e.value,
      if (kind == 'voucher') 'voucher': voucher,
    };
  }

  Future<void> _save(BuildContext context, WidgetRef ref, [ShopItem? i]) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: i == null ? 'New shop item' : 'Edit ${i.name}',
      fields: _fields(i),
      onSubmit: (v) => i == null ? api.post('/admin/catalog/shop-items', body: _body(v, null)) : api.patch('/admin/catalog/shop-items/${i.id}', body: _body(v, i)),
    );
    if (values != null) ref.invalidate(shopItemsProvider);
  }

  Future<void> _image(BuildContext context, WidgetRef ref, ShopItem i) async {
    final PickedFile? file;
    try {
      file = await ref.read(filesProvider).pick(extensions: const ['png', 'jpg', 'jpeg', 'webp'], dialogTitle: 'Choose the picture for ${i.name}');
    } catch (e) {
      if (context.mounted) showProblem(context, e);
      return;
    }
    if (file == null || !context.mounted) return;
    final ok = await runAction(context, () async {
      final json = await ref.read(apiProvider).upload('/admin/catalog/shop-items/${i.id}/image', fileField: 'image', fileBytes: file!.bytes, filename: file.name);
      final url = json.obj('item').optStr('imageUrl');
      if (i.imageUrl != null) AuthImage.evict(i.imageUrl!);
      if (url != null) AuthImage.evict(url);
    }, done: 'Picture updated.');
    if (ok) ref.invalidate(shopItemsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(shopItemsProvider);
    final api = ref.watch(apiProvider);
    return _TabFrame(
      intro: 'Borders, badges and vouchers students buy with points.',
      action: FilledButton.icon(onPressed: () => _save(context, ref), icon: const Icon(Icons.add), label: const Text('New item')),
      child: AsyncView(
        value: list,
        onRetry: () => ref.invalidate(shopItemsProvider),
        data: (items) => HiveTable<ShopItem>(
          columns: const [
            TableCol('Item', flex: 4),
            TableCol('Kind', flex: 2),
            TableCol('Price', flex: 1, numeric: true),
            TableCol('Level', flex: 1, numeric: true),
            TableCol('Sold', flex: 1, numeric: true),
            TableCol('On sale', flex: 2),
          ],
          rows: items,
          onTap: (i) => _save(context, ref, i),
          empty: const EmptyState(icon: Icons.storefront_outlined, title: 'The shop is empty'),
          cells: (i) => [
            Row(
              children: [
                Tooltip(
                  message: 'Change picture',
                  child: InkWell(
                    onTap: () => _image(context, ref, i),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: HiveColors.cloud, borderRadius: BorderRadius.circular(8)),
                      clipBehavior: Clip.antiAlias,
                      child: i.imageUrl == null
                          ? const Icon(Icons.add_photo_alternate_outlined, size: 20)
                          : AuthImage(api: api, url: i.imageUrl!, width: 40, height: 40, semanticLabel: i.name),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: TwoLine(i.name, i.kind == 'voucher' ? i.voucherTerms : i.description)),
              ],
            ),
            Text(switch (i.kind) {
              'border' => 'Avatar border',
              'badge' => 'Badge',
              'voucher' => 'Voucher',
              _ => i.kind,
            }),
            Text(HiveFormat.count(i.pricePoints)),
            Text('${i.minLevel}'),
            Text(HiveFormat.count(i.sold)),
            StatusChip(i.active ? 'On sale' : 'Hidden', tone: i.active ? Tone.good : Tone.neutral),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Missions

class _MissionsTab extends ConsumerWidget {
  const _MissionsTab();

  List<FieldSpec> _fields(Mission? m) => [
    if (m == null) ...[
      const TextSpec('key', 'Key', required: true, maxLength: 40, hint: 'weekly-review-3', help: 'A permanent name; can\'t change later.'),
      const ChoiceSpec<String>('period', 'Resets', options: [('daily', 'Every day'), ('weekly', 'Every week')], initial: 'daily'),
      ChoiceSpec<String>('event', 'Counts each time the student…', options: _missionEvents, initial: _missionEvents.first.$1),
    ],
    TextSpec('title', 'Title', initial: m?.title, required: true, maxLength: 80),
    IntSpec('target', 'Times needed', initial: m?.target ?? 1, required: true, min: 1, max: 1000),
    IntSpec('rewardPoints', 'Reward points', initial: m?.rewardPoints ?? 0, required: true, min: 0, max: 100000),
    IntSpec('rewardXp', 'Reward XP', initial: m?.rewardXp ?? 0, required: true, min: 0, max: 100000),
    ChoiceSpec<String>('audience', 'For', options: const [('all', 'Everyone'), ('tutor', 'Tutors only')], initial: m?.audience ?? 'all'),
    IntSpec('sortOrder', 'Order', initial: m?.sortOrder, min: 0, max: 10000),
    SwitchSpec('active', 'Active', initial: m?.active ?? true),
  ];

  Future<void> _save(BuildContext context, WidgetRef ref, [Mission? m]) async {
    final api = ref.read(apiProvider);
    final values = await showFormDialog(
      context,
      title: m == null ? 'New mission' : 'Edit ${m.title}',
      fields: _fields(m),
      onSubmit: (v) => m == null ? api.post('/admin/catalog/missions', body: v) : api.patch('/admin/catalog/missions/${m.id}', body: v),
    );
    if (values != null) ref.invalidate(missionsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(missionsProvider);
    final events = {for (final (k, v) in _missionEvents) k: v};
    return _TabFrame(
      intro: 'Daily and weekly goals that earn points and XP.',
      action: FilledButton.icon(onPressed: () => _save(context, ref), icon: const Icon(Icons.add), label: const Text('New mission')),
      child: AsyncView(
        value: list,
        onRetry: () => ref.invalidate(missionsProvider),
        data: (items) => HiveTable<Mission>(
          columns: const [
            TableCol('Mission', flex: 4),
            TableCol('Resets', flex: 1),
            TableCol('Goal', flex: 3),
            TableCol('Reward', flex: 2),
            TableCol('For', flex: 1),
            TableCol('Active', flex: 1),
          ],
          rows: items,
          onTap: (m) => _save(context, ref, m),
          empty: const EmptyState(icon: Icons.flag_outlined, title: 'No missions yet'),
          cells: (m) => [
            TwoLine(m.title, m.key),
            Text(m.period == 'weekly' ? 'Weekly' : 'Daily'),
            Text('${events[m.event] ?? m.event} × ${m.target}', overflow: TextOverflow.ellipsis),
            Text('${m.rewardPoints} pts · ${m.rewardXp} XP'),
            Text(m.audience == 'tutor' ? 'Tutors' : 'All'),
            StatusChip(m.active ? 'On' : 'Off', tone: m.active ? Tone.good : Tone.neutral),
          ],
        ),
      ),
    );
  }
}
