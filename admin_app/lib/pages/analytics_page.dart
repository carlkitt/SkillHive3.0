import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../data/admin_data.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'topups_page.dart' show DateRangeButton;

// Chart colours: the validated categorical slots 1 and 2 (blue, orange) on the white card,
// with hairline chrome. Text never wears a series colour; identity comes from the swatch.
const _series1 = Color(0xFF257DE0);
const _series2 = Color(0xFFF47230);
const _grid = Color(0xFFE7E7E7);
const _baseline = Color(0xFFC2C2C2);

enum _Preset { week, month, quarter, thisMonth, custom }

/// Trends for a date range: totals, daily charts (with a table view) and the top lists.
class AnalyticsPage extends ConsumerStatefulWidget {
  const AnalyticsPage({super.key});

  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  _Preset _preset = _Preset.month;
  late String _from;
  late String _to;
  bool _table = false;

  @override
  void initState() {
    super.initState();
    _apply(_Preset.month);
  }

  void _apply(_Preset p) {
    final now = HiveFormat.manila(DateTime.now());
    final today = DateTime(now.year, now.month, now.day);
    final from = switch (p) {
      _Preset.week => today.subtract(const Duration(days: 6)),
      _Preset.month => today.subtract(const Duration(days: 29)),
      _Preset.quarter => today.subtract(const Duration(days: 89)),
      _Preset.thisMonth => DateTime(today.year, today.month),
      _Preset.custom => today,
    };
    _preset = p;
    _from = DateRangeButton.ymd(from);
    _to = DateRangeButton.ymd(today);
  }

  @override
  Widget build(BuildContext context) {
    final query = (from: _from, to: _to);
    final data = ref.watch(analyticsProvider(query));
    return PageFrame(
      title: 'Analytics',
      subtitle: 'How SkillHive is doing over time.',
      scroll: true,
      actions: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, icon: Icon(Icons.show_chart), label: Text('Charts')),
            ButtonSegment(value: true, icon: Icon(Icons.table_rows_outlined), label: Text('Table')),
          ],
          selected: {_table},
          onSelectionChanged: (s) => setState(() => _table = s.first),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Filters: one row above everything they control.
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<_Preset>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Preset.week, label: Text('7 days')),
                  ButtonSegment(value: _Preset.month, label: Text('30 days')),
                  ButtonSegment(value: _Preset.quarter, label: Text('90 days')),
                  ButtonSegment(value: _Preset.thisMonth, label: Text('This month')),
                ],
                emptySelectionAllowed: true,
                selected: {if (_preset != _Preset.custom) _preset},
                onSelectionChanged: (s) {
                  if (s.isNotEmpty) setState(() => _apply(s.first));
                },
              ),
              DateRangeButton(
                from: _from,
                to: _to,
                allowClear: false,
                onChanged: (f, t) => setState(() {
                  if (f == null || t == null) return;
                  _preset = _Preset.custom;
                  _from = f;
                  _to = t;
                }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AsyncView(
            value: data,
            onRetry: () => ref.invalidate(analyticsProvider(query)),
            data: (a) => _AnalyticsBody(a, table: _table),
          ),
        ],
      ),
    );
  }
}

class _AnalyticsBody extends StatelessWidget {
  const _AnalyticsBody(this.a, {required this.table});

  final Analytics a;
  final bool table;

  @override
  Widget build(BuildContext context) {
    final t = a.totals;
    final days = [for (final d in a.daily) d.date];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TileGrid(
          minWidth: 200,
          children: [
            StatTile(label: 'New students', value: HiveFormat.count(t.integer('newUsers')), icon: Icons.person_add_alt),
            StatTile(label: 'Bookings', value: HiveFormat.count(t.integer('bookings')), caption: HiveFormat.honey(t.integer('bookingHoney')), icon: Icons.event_available_outlined),
            StatTile(label: 'Classes finished', value: HiveFormat.count(t.integer('completedSessions')), icon: Icons.task_alt),
            StatTile(label: 'Tutor earnings', value: HiveFormat.honey(t.integer('tutorEarnings')), icon: Icons.school_outlined),
            StatTile(
              label: 'Top-ups',
              value: HiveFormat.pesos(t.number('topupPesos')),
              caption: '${HiveFormat.count(t.integer('topups'))} paid · ${HiveFormat.honey(t.integer('honeyIssued'))}',
              icon: Icons.add_card_outlined,
            ),
            StatTile(
              label: 'Cash-outs paid',
              value: HiveFormat.pesos(t.number('cashoutPesos')),
              caption: '${HiveFormat.count(t.integer('cashoutsPaid'))} payouts',
              icon: Icons.payments_outlined,
            ),
            StatTile(label: 'Voucher Honey', value: HiveFormat.honey(t.integer('voucherHoney')), caption: 'Paid by SkillHive', icon: Icons.local_offer_outlined),
          ],
        ),
        const SizedBox(height: 16),
        if (table)
          _DailyTable(a.daily)
        else ...[
          _ChartCard(
            title: 'Money in and out',
            subtitle: 'Pesos per day',
            legend: [
              (_series1, 'Top-ups', HiveFormat.pesos(t.number('topupPesos'))),
              (_series2, 'Cash-outs paid', HiveFormat.pesos(t.number('cashoutPesos'))),
            ],
            chart: _DailyLines(
              days: days,
              pesos: true,
              series: [
                ('Top-ups', _series1, [for (final d in a.daily) d.topupPesos]),
                ('Cash-outs paid', _series2, [for (final d in a.daily) d.cashoutPesos]),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              final classes = _ChartCard(
                title: 'Bookings and finished classes',
                subtitle: 'Per day',
                legend: [
                  (_series1, 'Bookings', HiveFormat.count(t.integer('bookings'))),
                  (_series2, 'Classes finished', HiveFormat.count(t.integer('completedSessions'))),
                ],
                chart: _DailyLines(
                  days: days,
                  series: [
                    ('Bookings', _series1, [for (final d in a.daily) d.bookings.toDouble()]),
                    ('Classes finished', _series2, [for (final d in a.daily) d.completedSessions.toDouble()]),
                  ],
                ),
              );
              final signups = _ChartCard(
                title: 'New students',
                subtitle: 'Accounts created per day',
                chart: _DailyBars(days: days, label: 'new students', values: [for (final d in a.daily) d.newUsers.toDouble()]),
              );
              if (box.maxWidth < 900) return Column(children: [classes, const SizedBox(height: 16), signups]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: classes), const SizedBox(width: 16), Expanded(child: signups)],
              );
            },
          ),
        ],
        const SizedBox(height: 16),
        TileGrid(
          minWidth: 320,
          children: [
            _TopList(
              title: 'Top tutors',
              empty: 'No classes finished in this period.',
              rows: [
                for (final r in a.topTutors)
                  (r.str('fullName'), '${r.integer('sessions')} classes · ${r.integer('learners')} learners', HiveFormat.honey(r.integer('honeyEarned'))),
              ],
            ),
            _TopList(
              title: 'Top categories',
              empty: 'No bookings in this period.',
              rows: [for (final r in a.topCategories) (r.str('name'), HiveFormat.honey(r.integer('honey')), '${r.integer('bookings')} bookings')],
            ),
            _TopList(
              title: 'Most booked sessions',
              empty: 'No bookings in this period.',
              rows: [for (final r in a.topSessions) (r.str('title'), null, '${r.integer('bookings')} bookings')],
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Chart pieces

String _shortDay(String ymd) {
  final d = DateTime.tryParse(ymd);
  return d == null ? ymd : DateFormat('MMM d').format(d);
}

/// A clean step for about [ticks] gridlines up to [max] (1, 2 or 5 times a power of ten).
double _niceStep(double max, {int ticks = 4, bool whole = true}) {
  if (max <= 0) return 1;
  final raw = max / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final norm = raw / mag;
  final step = (norm <= 1 ? 1 : norm <= 2 ? 2 : norm <= 5 ? 5 : 10) * mag;
  return whole ? math.max(1, step.roundToDouble()) : step;
}

String _tick(double v, {bool pesos = false}) {
  final prefix = pesos ? '₱' : '';
  if (v >= 10000) {
    final k = v / 1000;
    return '$prefix${k == k.roundToDouble() ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}K';
  }
  return '$prefix${NumberFormat('#,##0').format(v)}';
}

/// Every k-th day on the bottom axis, so about seven labels show.
int _labelEvery(int days) => math.max(1, (days / 7).ceil());

FlTitlesData _titles(BuildContext context, {required List<String> days, required double step, bool pesos = false}) {
  final style = Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]);
  final every = _labelEvery(days.length);
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: pesos ? 60 : 40,
        interval: step,
        getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text(_tick(v, pesos: pesos), style: style)),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (v, meta) {
          final i = v.round();
          if (v != i || i < 0 || i >= days.length || i % every != 0) return const SizedBox.shrink();
          return SideTitleWidget(meta: meta, child: Text(_shortDay(days[i]), style: style));
        },
      ),
    ),
  );
}

FlGridData _gridData(double step) => FlGridData(
  drawVerticalLine: false,
  horizontalInterval: step,
  getDrawingHorizontalLine: (_) => const FlLine(color: _grid, strokeWidth: 1),
);

final _border = FlBorderData(show: true, border: const Border(bottom: BorderSide(color: _baseline)));

const _tipText = TextStyle(color: HiveColors.white, fontSize: 12, fontWeight: FontWeight.w600, height: 1.4);

/// Lines per day for measures in the same unit (one axis), with a crosshair tooltip.
class _DailyLines extends StatelessWidget {
  const _DailyLines({required this.days, required this.series, this.pesos = false});

  final List<String> days;
  final List<(String, Color, List<double>)> series;
  final bool pesos;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface;
    final top = series.expand((s) => s.$3).fold<double>(0, math.max);
    final step = _niceStep(top, whole: !pesos || top >= 4);
    final maxY = math.max(step, (top / step).ceil() * step);
    String value(double v) => pesos ? HiveFormat.pesos(v) : HiveFormat.count(v.round());

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: math.max(1, days.length - 1).toDouble(),
        minY: 0,
        maxY: maxY,
        gridData: _gridData(step),
        borderData: _border,
        titlesData: _titles(context, days: days, step: step, pesos: pesos),
        lineTouchData: LineTouchData(
          getTouchedSpotIndicator: (bar, indexes) => [
            for (final _ in indexes)
              TouchedSpotIndicatorData(
                const FlLine(color: _baseline, strokeWidth: 1),
                FlDotData(getDotPainter: (spot, _, bar, _) => FlDotCirclePainter(radius: 4, color: bar.color ?? _series1, strokeWidth: 2, strokeColor: surface)),
              ),
          ],
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => HiveColors.propolis,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            maxContentWidth: 220,
            tooltipBorderRadius: BorderRadius.circular(8),
            getTooltipItems: (spots) {
              final sorted = [...spots]..sort((a, b) => a.barIndex.compareTo(b.barIndex));
              final order = {for (var i = 0; i < sorted.length; i++) sorted[i]: i};
              return [
                for (final s in spots)
                  LineTooltipItem(
                    '${order[s] == 0 ? '${HiveFormat.calendarDay(days[s.spotIndex])}\n' : ''}${series[s.barIndex].$1}: ${value(s.y)}',
                    _tipText,
                    textAlign: TextAlign.left,
                  ),
              ];
            },
          ),
        ),
        lineBarsData: [
          for (final (_, color, values) in series)
            LineChartBarData(
              spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i])],
              color: color,
              barWidth: 2,
              isStrokeCapRound: true,
              isStrokeJoinRound: true,
              // A single day has no line to draw: show the point.
              dotData: FlDotData(
                show: values.length == 1,
                getDotPainter: (_, _, bar, _) => FlDotCirclePainter(radius: 4, color: color, strokeWidth: 2, strokeColor: surface),
              ),
            ),
        ],
      ),
    );
  }
}

/// One count per day as columns (≤ 24px, rounded at the top, square at the baseline).
class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.days, required this.values, required this.label});

  final List<String> days;
  final List<double> values;
  final String label;

  @override
  Widget build(BuildContext context) {
    final top = values.fold<double>(0, math.max);
    final step = _niceStep(top);
    final maxY = math.max(step, (top / step).ceil() * step);
    return LayoutBuilder(
      builder: (context, box) {
        final slot = (box.maxWidth - 40) / math.max(1, values.length);
        final width = math.min(24.0, math.max(2.0, slot - 2)); // leaves at least a 2px gap
        final radius = Radius.circular(math.min(4, width / 2));
        return BarChart(
          BarChartData(
            minY: 0,
            maxY: maxY,
            alignment: BarChartAlignment.spaceAround,
            gridData: _gridData(step),
            borderData: _border,
            titlesData: _titles(context, days: days, step: step),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => HiveColors.propolis,
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                tooltipBorderRadius: BorderRadius.circular(8),
                getTooltipItem: (group, _, rod, _) => BarTooltipItem('${HiveFormat.calendarDay(days[group.x])}\n${HiveFormat.count(rod.toY.round())} $label', _tipText),
              ),
            ),
            barGroups: [
              for (var i = 0; i < values.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [BarChartRodData(toY: values[i], color: _series1, width: width, borderRadius: BorderRadius.vertical(top: radius))],
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.subtitle, required this.chart, this.legend = const []});

  final String title;
  final String subtitle;
  final Widget chart;

  /// Swatch, name and the period's total; shown for two or more series.
  final List<(Color, String, String)> legend;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(title, style: text.titleMedium)),
            Text(subtitle, style: text.bodySmall?.copyWith(color: muted)),
            if (legend.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 20,
                runSpacing: 6,
                children: [
                  for (final (color, name, total) in legend)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 14, height: 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 6),
                        Text(name, style: text.labelMedium),
                        const SizedBox(width: 6),
                        Text(total, style: text.labelMedium?.copyWith(color: muted)),
                      ],
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(height: 240, child: chart),
          ],
        ),
      ),
    );
  }
}

/// The same daily numbers as the charts, readable without colour.
class _DailyTable extends StatelessWidget {
  const _DailyTable(this.daily);

  final List<DayPoint> daily;

  @override
  Widget build(BuildContext context) {
    final numeric = Theme.of(context).textTheme.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget n(String v) => Text(v, style: numeric);
    return SizedBox(
      height: 480,
      child: HiveTable<DayPoint>(
        columns: const [
          TableCol('Day', flex: 2),
          TableCol('New students', numeric: true),
          TableCol('Bookings', numeric: true),
          TableCol('Classes finished', numeric: true),
          TableCol('Top-ups', numeric: true),
          TableCol('Honey issued', numeric: true),
          TableCol('Cash-outs paid', numeric: true),
        ],
        rows: daily.reversed.toList(),
        cells: (d) => [
          Text(HiveFormat.calendarDay(d.date)),
          n(HiveFormat.count(d.newUsers)),
          n(HiveFormat.count(d.bookings)),
          n(HiveFormat.count(d.completedSessions)),
          n(HiveFormat.pesos(d.topupPesos)),
          n(HiveFormat.count(d.honeyIssued)),
          n(HiveFormat.pesos(d.cashoutPesos)),
        ],
      ),
    );
  }
}

class _TopList extends StatelessWidget {
  const _TopList({required this.title, required this.rows, required this.empty});

  final String title;
  final String empty;

  /// Name, a smaller line under it, and the figure on the right.
  final List<(String, String?, String)> rows;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SectionCard(
      title: title,
      child: rows.isEmpty
          ? Text(empty, style: text.bodySmall)
          : Column(
              children: [
                for (var i = 0; i < rows.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        SizedBox(width: 24, child: Text('${i + 1}', style: text.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
                        Expanded(child: TwoLine(rows[i].$1, rows[i].$2)),
                        Text(rows[i].$3, style: text.bodyMedium),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
