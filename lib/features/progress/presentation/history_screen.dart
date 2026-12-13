import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/data/activity_library.dart';
import '../../../analytics/domain/periods.dart';
import '../../../analytics/domain/ride_facts.dart';
import '../../../core/database/app_database.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../../core/units/units.dart';
import '../../data/presentation/data_screen.dart';
import '../../settings/application/settings_providers.dart';
import 'progress_widgets.dart';

class HistoryQueryNotifier extends Notifier<HistoryQuery> {
  @override
  HistoryQuery build() => const HistoryQuery();

  void set(HistoryQuery q) => state = q;
}

final historyQueryProvider =
    NotifierProvider<HistoryQueryNotifier, HistoryQuery>(
      HistoryQueryNotifier.new,
    );

enum _View { list, calendar }

/// Every finished activity: searchable list grouped by month, or a calendar.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  var _view = _View.list;
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(historyQueryProvider).text);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(finishedActivitiesProvider);
    final query = ref.watch(historyQueryProvider);
    final fmt = ref.watch(unitFormatterProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final gutter = wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Activities'),
        actions: [
          IconButton(
            tooltip: 'Import a GPX ride',
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: () => runGpxImport(context, ref),
          ),
          IconButton(
            tooltip: _view == _View.list ? 'Calendar view' : 'List view',
            icon: Icon(
              _view == _View.list
                  ? Icons.calendar_month_outlined
                  : Icons.view_list_outlined,
            ),
            onPressed: () => setState(
              () => _view = _view == _View.list ? _View.calendar : _View.list,
            ),
          ),
          if (_view == _View.list)
            PopupMenuButton<HistorySort>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort),
              initialValue: query.sort,
              onSelected: (s) => ref
                  .read(historyQueryProvider.notifier)
                  .set(query.copyWith(sort: s)),
              itemBuilder: (context) => [
                for (final s in HistorySort.values)
                  CheckedPopupMenuItem(
                    value: s,
                    checked: s == query.sort,
                    child: Text(s.label),
                  ),
              ],
            ),
          IconButton(
            tooltip: query.hasFilters
                ? 'Filters (${query.filterCount} active)'
                : 'Filters',
            icon: Badge(
              isLabelVisible: query.hasFilters,
              label: Text('${query.filterCount}'),
              backgroundColor: GotiColors.accent,
              textColor: GotiColors.onAccent,
              child: const Icon(Icons.tune),
            ),
            onPressed: all.value == null
                ? null
                : () => _openFilters(context, all.value!, fmt),
          ),
        ],
      ),
      body: switch (all) {
        AsyncData(value: final list) when list.isEmpty => const Padding(
          padding: EdgeInsets.all(GotiSpace.lg),
          child: EmptyState(
            icon: Icons.directions_bike,
            title: 'No activities yet',
            message:
                'Rides you record or import appear here, with search, filters '
                'and a calendar.',
          ),
        ),
        AsyncData(value: final list) => ReadableWidth(
          maxWidth: 820,
          child: _view == _View.list
              ? _ListView(
                  all: list,
                  query: query,
                  fmt: fmt,
                  gutter: gutter,
                  search: _search,
                )
              : _CalendarView(all: query.apply(list), fmt: fmt, gutter: gutter),
        ),
        AsyncError() => const Center(
          child: Text(
            "Activities couldn't be loaded.",
            style: GotiText.bodySecondary,
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Future<void> _openFilters(
    BuildContext context,
    List<LocalActivity> all,
    UnitFormatter fmt,
  ) async {
    final result = await showModalBottomSheet<HistoryQuery>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: GotiColors.bgRaised,
      builder: (context) => _FilterSheet(
        initial: ref.read(historyQueryProvider),
        types: ActivityLibrary.typesIn(all),
        fmt: fmt,
      ),
    );
    if (result != null) ref.read(historyQueryProvider.notifier).set(result);
  }
}

class _ListView extends ConsumerWidget {
  const _ListView({
    required this.all,
    required this.query,
    required this.fmt,
    required this.gutter,
    required this.search,
  });

  final List<LocalActivity> all;
  final HistoryQuery query;
  final UnitFormatter fmt;
  final double gutter;
  final TextEditingController search;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = query.apply(all);
    final byMonth =
        query.sort == HistorySort.newest || query.sort == HistorySort.oldest;
    final items = <Widget>[];
    if (byMonth) {
      DateTime? month;
      for (final a in shown) {
        final m = startOfMonth(a.startTime);
        if (m != month) {
          month = m;
          final inMonth = shown.where((x) => startOfMonth(x.startTime) == m);
          final totals = Totals.of(inMonth.map(factsOf));
          items.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(
                0,
                GotiSpace.lg,
                0,
                GotiSpace.sm,
              ),
              child: SectionHeader(
                DateFormat.yMMMM().format(m),
                trailing: Text(
                  '${totals.rides} · ${fmt.distance(totals.distanceM)}',
                  style: GotiText.label.copyWith(fontFeatures: tabularFigures),
                ),
              ),
            ),
          );
        }
        items.add(ActivityRow(activity: a, fmt: fmt));
      }
    } else {
      items.add(const SizedBox(height: GotiSpace.md));
      items.addAll(shown.map((a) => ActivityRow(activity: a, fmt: fmt)));
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, GotiSpace.sm, gutter, GotiSpace.xxl),
      children: [
        TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search titles and notes',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      search.clear();
                      ref
                          .read(historyQueryProvider.notifier)
                          .set(query.copyWith(text: ''));
                    },
                  ),
          ),
          onChanged: (v) => ref
              .read(historyQueryProvider.notifier)
              .set(ref.read(historyQueryProvider).copyWith(text: v)),
        ),
        if (query.hasFilters || query.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: GotiSpace.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${shown.length} of ${all.length} activities',
                    style: GotiText.label,
                  ),
                ),
                if (query.hasFilters)
                  TextButton(
                    onPressed: () => ref
                        .read(historyQueryProvider.notifier)
                        .set(query.clearFilters()),
                    child: const Text('Clear filters'),
                  ),
              ],
            ),
          ),
        if (shown.isEmpty)
          const EmptyState(
            icon: Icons.search_off,
            title: 'Nothing matches',
            message: 'Try a different search or clear the filters.',
          )
        else
          for (final w in items)
            Padding(
              padding: const EdgeInsets.only(bottom: GotiSpace.sm),
              child: w,
            ),
      ],
    );
  }
}

class _CalendarView extends ConsumerStatefulWidget {
  const _CalendarView({
    required this.all,
    required this.fmt,
    required this.gutter,
  });

  final List<LocalActivity> all;
  final UnitFormatter fmt;
  final double gutter;

  @override
  ConsumerState<_CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<_CalendarView> {
  late DateTime _month;
  DateTime? _selected;

  @override
  void initState() {
    super.initState();
    _month = startOfMonth(ref.read(clockProvider)());
  }

  @override
  Widget build(BuildContext context) {
    final next = nextBucket(_month, BucketSize.month);
    final inMonth = widget.all
        .where((a) => DateRange(_month, next).contains(a.startTime))
        .toList();
    final byDay = <DateTime, List<LocalActivity>>{};
    for (final a in inMonth) {
      (byDay[startOfDay(a.startTime)] ??= []).add(a);
    }
    final maxDay = byDay.values.fold<double>(
      0,
      (m, l) => l.fold<double>(0, (s, a) => s + a.distanceM) > m
          ? l.fold<double>(0, (s, a) => s + a.distanceM)
          : m,
    );
    final totals = Totals.of(inMonth.map(factsOf));
    final firstCell = startOfWeek(_month);
    final cells = <DateTime>[];
    for (
      var d = firstCell;
      d.isBefore(next);
      d = nextBucket(d, BucketSize.day)
    ) {
      cells.add(d);
    }
    while (cells.length % 7 != 0) {
      cells.add(nextBucket(cells.last, BucketSize.day));
    }
    final today = startOfDay(ref.watch(clockProvider)());
    final selectedRides = _selected == null ? null : byDay[_selected!] ?? [];
    final weekdays = [
      for (var i = 0; i < 7; i++)
        DateFormat.E().format(DateTime(2024, 1, 1 + i)), // Jan 1 2024 = Mon
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(
        widget.gutter,
        GotiSpace.sm,
        widget.gutter,
        GotiSpace.xxl,
      ),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() {
                _month = DateTime(_month.year, _month.month - 1);
                _selected = null;
              }),
            ),
            Expanded(
              child: Text(
                DateFormat.yMMMM().format(_month),
                style: GotiText.title,
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(() {
                _month = next;
                _selected = null;
              }),
            ),
          ],
        ),
        Text(
          '${totals.rides} ${totals.rides == 1 ? 'activity' : 'activities'} · '
          '${widget.fmt.distance(totals.distanceM)} · '
          '${UnitFormatter.compactDuration(totals.movingTime)}',
          style: GotiText.label.copyWith(fontFeatures: tabularFigures),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: GotiSpace.lg),
        Row(
          children: [
            for (final w in weekdays)
              Expanded(
                child: Text(
                  w,
                  style: GotiText.label.copyWith(fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
        const SizedBox(height: GotiSpace.sm),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final d in cells)
              _DayCell(
                day: d,
                inMonth: d.month == _month.month,
                isToday: d == today,
                selected: d == _selected,
                rides: byDay[d] ?? const [],
                maxDistance: maxDay,
                onTap: () =>
                    setState(() => _selected = d == _selected ? null : d),
              ),
          ],
        ),
        if (selectedRides != null) ...[
          const SizedBox(height: GotiSpace.lg),
          SectionHeader(DateFormat.MMMMEEEEd().format(_selected!)),
          const SizedBox(height: GotiSpace.sm),
          if (selectedRides.isEmpty)
            const Text(
              'No activities on this day.',
              style: GotiText.bodySecondary,
            )
          else
            for (final a in selectedRides)
              Padding(
                padding: const EdgeInsets.only(bottom: GotiSpace.sm),
                child: ActivityRow(activity: a, fmt: widget.fmt),
              ),
        ],
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.selected,
    required this.rides,
    required this.maxDistance,
    required this.onTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final bool selected;
  final List<LocalActivity> rides;
  final double maxDistance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final distance = rides.fold<double>(0, (s, a) => s + a.distanceM);
    // Dot area grows with the day's distance: 8–26 px.
    final dot = rides.isEmpty || maxDistance <= 0
        ? 0.0
        : 8 + 18 * (distance / maxDistance);
    final label = DateFormat.MMMMd().format(day);
    return Semantics(
      button: true,
      selected: selected,
      label: rides.isEmpty
          ? label
          : '$label, ${rides.length} ${rides.length == 1 ? 'activity' : 'activities'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(GotiRadius.sm),
        onTap: inMonth ? onTap : null,
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(GotiRadius.sm),
            color: selected ? GotiColors.card : null,
            border: isToday ? Border.all(color: GotiColors.accent) : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (dot > 0 && inMonth)
                Container(
                  width: dot,
                  height: dot,
                  decoration: const BoxDecoration(
                    color: GotiColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                '${day.day}',
                style: GotiText.label.copyWith(
                  color: !inMonth
                      ? GotiColors.divider
                      : (dot > 14
                            ? GotiColors.onAccent
                            : GotiColors.textPrimary),
                  fontWeight: rides.isEmpty ? FontWeight.w400 : FontWeight.w700,
                  fontFeatures: tabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.initial,
    required this.types,
    required this.fmt,
  });

  final HistoryQuery initial;
  final List<String> types;
  final UnitFormatter fmt;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Set<String> _types = {...widget.initial.types};
  late DateTime? _from = widget.initial.from;
  late DateTime? _to = widget.initial.to;
  late final _min = TextEditingController(
    text: _fmtDist(widget.initial.minDistanceM),
  );
  late final _max = TextEditingController(
    text: _fmtDist(widget.initial.maxDistanceM),
  );
  String? _error;

  String _fmtDist(double? m) {
    if (m == null) return '';
    final v = widget.fmt.distanceToUser(m);
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  double? _parse(String s) {
    final t = s.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    return v == null || v < 0 ? double.nan : widget.fmt.distanceFromUser(v);
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _from != null && _to != null
          ? DateTimeRange(start: _from!, end: _to!)
          : null,
    );
    if (range != null) {
      setState(() {
        _from = range.start;
        _to = range.end;
      });
    }
  }

  void _apply() {
    final min = _parse(_min.text);
    final max = _parse(_max.text);
    if ((min?.isNaN ?? false) || (max?.isNaN ?? false)) {
      setState(() => _error = 'Enter distances as positive numbers.');
      return;
    }
    if (min != null && max != null && min > max) {
      setState(() => _error = 'The minimum is larger than the maximum.');
      return;
    }
    Navigator.of(context).pop(
      widget.initial.copyWith(
        types: _types,
        from: () => _from,
        to: () => _to,
        minDistanceM: () => min,
        maxDistanceM: () => max,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.fmt.unit.distanceLabel;
    final dates = _from == null
        ? 'Any date'
        : '${DateFormat.yMMMd().format(_from!)} – ${DateFormat.yMMMd().format(_to!)}';
    return Padding(
      padding: EdgeInsets.fromLTRB(
        GotiSpace.xl,
        0,
        GotiSpace.xl,
        GotiSpace.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Filters', style: GotiText.title),
            if (widget.types.length > 1) ...[
              const SizedBox(height: GotiSpace.lg),
              const SectionHeader('Type'),
              const SizedBox(height: GotiSpace.sm),
              Wrap(
                spacing: GotiSpace.sm,
                children: [
                  for (final t in widget.types)
                    FilterChip(
                      label: Text(activityTypeLabel(t)),
                      selected: _types.contains(t),
                      onSelected: (on) =>
                          setState(() => on ? _types.add(t) : _types.remove(t)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: GotiSpace.lg),
            const SectionHeader('Dates'),
            const SizedBox(height: GotiSpace.sm),
            Row(
              children: [
                Expanded(child: Text(dates, style: GotiText.body)),
                if (_from != null)
                  IconButton(
                    tooltip: 'Any date',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _from = _to = null),
                  ),
                TextButton(onPressed: _pickDates, child: const Text('Choose')),
              ],
            ),
            const SizedBox(height: GotiSpace.lg),
            SectionHeader('Distance ($unit)'),
            const SizedBox(height: GotiSpace.sm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _min,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: const InputDecoration(labelText: 'At least'),
                  ),
                ),
                const SizedBox(width: GotiSpace.md),
                Expanded(
                  child: TextField(
                    controller: _max,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: const InputDecoration(labelText: 'At most'),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: GotiSpace.sm),
              Text(
                _error!,
                style: GotiText.label.copyWith(color: GotiColors.danger),
              ),
            ],
            const SizedBox(height: GotiSpace.xl),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: 'Clear all',
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(widget.initial.clearFilters()),
                  ),
                ),
                const SizedBox(width: GotiSpace.md),
                Expanded(
                  child: PrimaryButton(
                    label: 'Show results',
                    onPressed: _apply,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
