import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skillhive_core/skillhive_core.dart';

/// The frame of every admin page: title, optional subtitle and actions, then the content.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.title, this.subtitle, this.actions = const [], required this.child, this.scroll = false});

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;

  /// Wrap the content in a scroll view (pages without their own list).
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: text.headlineMedium)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    );
    final body = Padding(padding: const EdgeInsets.fromLTRB(28, 0, 28, 24), child: child);
    if (scroll) {
      return ListView(padding: EdgeInsets.zero, children: [header, body]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, Expanded(child: body)]);
  }
}

/// Loading, error (with Try again) and data states of a provider.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.data, this.onRetry});

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    // Keep showing the last data while a refresh is loading.
    if (value.hasValue && !(value.hasError && !value.isLoading)) return data(value.requireValue);
    if (value.hasError) return ErrorPanel(error: value.error!, onRetry: onRetry);
    return const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
  }
}

/// What an admin is told. Anything that isn't the server's own sentence stays in the debug log:
/// a raw network error names the host it tried, and the server's address is never shown.
String messageOf(Object error) {
  if (error is ApiException) return error.displayMessage;
  debugPrint('Unexpected error: $error');
  return 'Something went wrong. Try again.';
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, size: 40, color: scheme.error),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Text(messageOf(error), textAlign: TextAlign.center),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body});

  final IconData icon;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title, style: text.titleMedium, textAlign: TextAlign.center),
            if (body != null) ...[
              const SizedBox(height: 4),
              Text(body!, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Table

class TableCol {
  const TableCol(this.label, {this.flex = 2, this.numeric = false});

  final String label;
  final int flex;

  /// Right-aligned (amounts).
  final bool numeric;
}

/// A simple data table: a header row and tappable rows with flexible columns.
class HiveTable<T> extends StatelessWidget {
  const HiveTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.cells,
    this.onTap,
    this.isSelected,
    this.leading,
    this.empty,
    this.footer,
  });

  final List<TableCol> columns;
  final List<T> rows;
  final List<Widget> Function(T row) cells;
  final void Function(T row)? onTap;
  final bool Function(T row)? isSelected;

  /// An extra first cell per row (a checkbox), with its header.
  final ({Widget header, Widget Function(T row) cell})? leading;
  final Widget? empty;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget cell(Widget child, TableCol col) => Expanded(
      flex: col.flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(alignment: col.numeric ? Alignment.centerRight : Alignment.centerLeft, child: child),
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: scheme.surfaceContainer,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                if (leading != null) SizedBox(width: 40, child: leading!.header),
                for (final col in columns)
                  cell(Text(col.label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)), col),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? (empty ?? const EmptyState(icon: Icons.inbox_outlined, title: 'Nothing here'))
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      final values = cells(row);
                      final selected = isSelected?.call(row) ?? false;
                      return Material(
                        color: selected ? scheme.primaryContainer : Colors.transparent,
                        child: InkWell(
                          onTap: onTap == null ? null : () => onTap!(row),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 52),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  if (leading != null) SizedBox(width: 40, child: leading!.cell(row)),
                                  for (var c = 0; c < columns.length; c++) cell(c < values.length ? values[c] : const SizedBox(), columns[c]),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

/// "Page 2 · ‹ ›" under a list.
class Pager extends StatelessWidget {
  const Pager({super.key, required this.page, required this.hasMore, required this.onPage, this.total});

  final int page;
  final bool hasMore;
  final int? total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outline))),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          if (total != null) Text('${HiveFormat.count(total!)} in all', style: text.bodySmall),
          const Spacer(),
          Text('Page $page', style: text.bodySmall),
          IconButton(
            tooltip: 'Previous page',
            onPressed: page > 1 ? () => onPage(page - 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(tooltip: 'Next page', onPressed: hasMore ? () => onPage(page + 1) : null, icon: const Icon(Icons.chevron_right)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Small pieces

enum Tone { neutral, good, warn, bad, info, honey }

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = Tone.neutral, this.icon});

  final String label;
  final Tone tone;
  final IconData? icon;

  static (Color bg, Color fg) colors(Tone tone, ColorScheme scheme) => switch (tone) {
    Tone.good => (HiveColors.leaf.withValues(alpha: 0.14), const Color(0xFF1D6B42)),
    Tone.warn => (HiveColors.pollen.withValues(alpha: 0.5), HiveColors.propolis),
    Tone.bad => (HiveColors.ember.withValues(alpha: 0.12), const Color(0xFFB4232A)),
    Tone.info => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    Tone.honey => (scheme.primaryContainer, scheme.onPrimaryContainer),
    Tone.neutral => (scheme.surfaceContainer, scheme.onSurfaceVariant),
  };

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = colors(tone, Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(label, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg)),
          ),
        ],
      ),
    );
  }
}

/// The roster match score (≥ 85 is strong: it needs a student-ID match).
class ScoreChip extends StatelessWidget {
  const ScoreChip(this.score, {super.key});

  final int score;

  @override
  Widget build(BuildContext context) {
    final tone = score >= 85 ? Tone.good : (score >= 50 ? Tone.warn : Tone.bad);
    return Semantics(label: 'Roster match $score of 100', child: StatusChip('$score', tone: tone));
  }
}

/// A big number with a label; tappable when it leads somewhere.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.icon, this.caption, this.tone = Tone.neutral, this.onTap});

  final String label;
  final String value;
  final IconData? icon;
  final String? caption;
  final Tone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (bg, fg) = StatusChip.colors(tone, theme.colorScheme);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: fg, size: 20),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Text(value, style: theme.textTheme.headlineSmall),
                    if (caption != null) Text(caption!, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (onTap != null) Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// A list with the selected row's details beside it.
class SplitView extends StatelessWidget {
  const SplitView({super.key, required this.list, this.detail, this.detailWidth = 420});

  final Widget list;
  final Widget? detail;
  final double detailWidth;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        if (detail != null) ...[const SizedBox(width: 16), SizedBox(width: detailWidth, child: detail)],
      ],
    );
  }
}

/// The details of one row: a title with a close button, a scrolling body and actions at the bottom.
class DetailPanel extends StatelessWidget {
  const DetailPanel({super.key, required this.title, required this.onClose, required this.children, this.actions = const [], this.subtitle});

  final String title;
  final String? subtitle;
  final VoidCallback onClose;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(header: true, child: Text(title, style: text.titleMedium)),
                      if (subtitle != null) Text(subtitle!, style: text.bodySmall),
                    ],
                  ),
                ),
                IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 16), children: children),
          ),
          if (actions.isNotEmpty) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions),
            ),
          ],
        ],
      ),
    );
  }
}

/// A small heading inside a detail panel.
class PanelHeading extends StatelessWidget {
  const PanelHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Semantics(
        header: true,
        child: Text(label.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 0.8, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

/// Tiles in as many equal columns as fit (at least [minWidth] each).
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minWidth = 220, this.spacing = 16});

  final List<Widget> children;
  final double minWidth;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = ((box.maxWidth + spacing) / (minWidth + spacing)).floor().clamp(1, children.isEmpty ? 1 : children.length);
        final width = (box.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [for (final c in children) SizedBox(width: width, child: c)],
        );
      },
    );
  }
}

/// A card with a title row.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.child, this.trailing, this.padding = const EdgeInsets.all(16)});

  final String title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)), ?trailing]),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Name over a smaller line (username, student ID...).
class TwoLine extends StatelessWidget {
  const TwoLine(this.title, this.subtitle, {super.key});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, overflow: TextOverflow.ellipsis, style: text.bodySmall),
      ],
    );
  }
}

/// A label and value pair in detail panels.
class Fact extends StatelessWidget {
  const Fact(this.label, this.value, {super.key});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 140, child: Text(label, style: text.bodySmall)),
          Expanded(child: SelectableText(value == null || value!.isEmpty ? '—' : value!, style: text.bodyMedium)),
        ],
      ),
    );
  }
}

/// A search box that reports after typing pauses.
class SearchBox extends StatefulWidget {
  const SearchBox({super.key, required this.onChanged, this.hint = 'Search', this.width = 280});

  final ValueChanged<String> onChanged;
  final String hint;
  final double width;

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      child: TextField(
        decoration: InputDecoration(hintText: widget.hint, prefixIcon: const Icon(Icons.search), isDense: true),
        onChanged: (v) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 350), () => widget.onChanged(v.trim()));
        },
      ),
    );
  }
}

/// A compact dropdown for filter bars.
class FilterDropdown<T> extends StatelessWidget {
  const FilterDropdown({super.key, required this.label, required this.value, required this.options, required this.onChanged});

  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isDense: true,
        // The chosen option shortens with "…" rather than overflowing the 200 px.
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [for (final (v, l) in options) DropdownMenuItem(value: v, child: Text(l, overflow: TextOverflow.ellipsis))],
        onChanged: (v) {
          if (v != null || null is T) onChanged(v as T);
        },
      ),
    );
  }
}

/// The red count on the sidebar.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, this.label});

  final int count;
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Semantics(
      label: label ?? '$count waiting',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 22),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: HiveColors.ember, borderRadius: BorderRadius.circular(999)),
        child: Text(
          count > 99 ? '99+' : '$count',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: HiveColors.white, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}
