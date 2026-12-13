import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/domain/goals.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../../core/units/units.dart';
import '../../auth/application/auth_providers.dart';
import '../../settings/application/settings_providers.dart';
import 'progress_widgets.dart';

/// "45.2 km", "3 rides", "620 m".
String goalAmount(GoalType type, double value, UnitFormatter fmt) =>
    switch (type) {
      GoalType.distance || GoalType.longestRide => '${fmt.distance(value)}',
      GoalType.elevation => '${fmt.elevation(value)}',
      GoalType.rideCount =>
        '${value.round()} ${value.round() == 1 ? 'ride' : 'rides'}',
    };

String goalTitle(Goal g) => switch ((g.period, g.type)) {
  (GoalPeriod.once, final t) => '${t.label} goal',
  (final p, GoalType.longestRide) => '${p.label} longest ride',
  (final p, final t) => '${p.label} ${t.label.toLowerCase()}',
};

String goalWindowText(GoalProgress p) {
  final last = DateTime(
    p.range.end.year,
    p.range.end.month,
    p.range.end.day - 1,
  );
  return switch (p.goal.period) {
    GoalPeriod.week => 'This week, ends ${DateFormat.MMMEd().format(last)}',
    GoalPeriod.month => DateFormat.yMMMM().format(p.range.start),
    GoalPeriod.year => DateFormat.y().format(p.range.start),
    GoalPeriod.once =>
      p.goal.endsOn == null
          ? 'Since ${DateFormat.yMMMd().format(p.range.start)}'
          : 'By ${DateFormat.yMMMd().format(last)}',
  };
}

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalsProvider);
    final rides = ref.watch(rideFactsProvider).value ?? const [];
    final now = ref.watch(clockProvider)();
    final fmt = ref.watch(unitFormatterProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final gutter = wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile;

    return Scaffold(
      appBar: AppBar(title: const Text('Goals')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showGoalEditor(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New goal'),
      ),
      body: switch (goals) {
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: EdgeInsets.all(gutter),
          child: const EmptyState(
            icon: Icons.flag_outlined,
            title: 'Set your first goal',
            message:
                'Weekly, monthly or yearly targets for distance, rides, '
                'climbing or your longest ride. Progress updates as you ride.',
          ),
        ),
        AsyncData(:final value) => ListView(
          padding: EdgeInsets.fromLTRB(gutter, GotiSpace.sm, gutter, 96),
          children: [
            ReadableWidth(
              maxWidth: 720,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final g in value.where((g) => !g.archived))
                    Padding(
                      padding: const EdgeInsets.only(bottom: GotiSpace.md),
                      child: _GoalCard(
                        progress: goalProgress(g, rides, now),
                        history: pastPeriods(g, rides, now, limit: 6),
                        fmt: fmt,
                      ),
                    ),
                  if (value.any((g) => g.archived)) ...[
                    const SizedBox(height: GotiSpace.lg),
                    const SectionHeader('Archived'),
                    const SizedBox(height: GotiSpace.sm),
                    for (final g in value.where((g) => g.archived))
                      Padding(
                        padding: const EdgeInsets.only(bottom: GotiSpace.md),
                        child: _GoalCard(
                          progress: goalProgress(g, rides, now),
                          history: const [],
                          fmt: fmt,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
        AsyncError() => const Center(
          child: Text(
            "Goals couldn't be loaded.",
            style: GotiText.bodySecondary,
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// Progress card used on this screen and on Home.
class GoalProgressCard extends StatelessWidget {
  const GoalProgressCard({
    required this.progress,
    required this.fmt,
    this.trailing,
    this.footer,
    super.key,
  });

  final GoalProgress progress;
  final UnitFormatter fmt;
  final Widget? trailing;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final g = p.goal;
    final status = p.met
        ? 'Done'
        : '${goalAmount(g.type, p.remaining, fmt)} to go';
    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(goalTitle(g), style: GotiText.title),
                    Text(goalWindowText(p), style: GotiText.label),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: GotiSpace.md),
          Semantics(
            label:
                '${goalAmount(g.type, p.value, fmt)} of '
                '${goalAmount(g.type, g.target, fmt)}, $status',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: goalAmount(g.type, p.value, fmt),
                              style: GotiText.metric,
                            ),
                            TextSpan(
                              text: ' / ${goalAmount(g.type, g.target, fmt)}',
                              style: GotiText.metricUnit,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Text(
                      status,
                      style: GotiText.label.copyWith(
                        color: p.met
                            ? GotiColors.success
                            : GotiColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: GotiSpace.sm),
                GoalBar(fraction: p.fraction),
              ],
            ),
          ),
          ?footer,
        ],
      ),
    );
  }
}

enum _GoalAction { edit, archive, unarchive, delete }

class _GoalCard extends ConsumerWidget {
  const _GoalCard({
    required this.progress,
    required this.history,
    required this.fmt,
  });

  final GoalProgress progress;
  final List<GoalProgress> history;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = progress.goal;
    final repo = ref.read(goalsRepositoryProvider);
    return GoalProgressCard(
      progress: progress,
      fmt: fmt,
      trailing: PopupMenuButton<_GoalAction>(
        tooltip: 'Goal options',
        onSelected: (a) async {
          switch (a) {
            case _GoalAction.edit:
              await showGoalEditor(context, ref, existing: g);
            case _GoalAction.archive:
              await repo.setArchived(g.id, archived: true);
            case _GoalAction.unarchive:
              await repo.setArchived(g.id, archived: false);
            case _GoalAction.delete:
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete this goal?'),
                  content: const Text(
                    'Your rides are not affected. This cannot be undone.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok ?? false) await repo.delete(g.id);
          }
        },
        itemBuilder: (context) => [
          if (!g.archived)
            const PopupMenuItem(
              value: _GoalAction.edit,
              child: Text('Edit target'),
            ),
          PopupMenuItem(
            value: g.archived ? _GoalAction.unarchive : _GoalAction.archive,
            child: Text(g.archived ? 'Restore' : 'Archive'),
          ),
          const PopupMenuItem(value: _GoalAction.delete, child: Text('Delete')),
        ],
      ),
      footer: history.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: GotiSpace.md),
              child: Row(
                children: [
                  Text('Earlier', style: GotiText.label.copyWith(fontSize: 12)),
                  const SizedBox(width: GotiSpace.sm),
                  // Oldest on the left.
                  for (final h in history.reversed)
                    Tooltip(
                      message:
                          '${DateFormat.MMMd().format(h.range.start)}: '
                          '${goalAmount(g.type, h.value, fmt)}'
                          '${h.met ? ' (met)' : ''}',
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Icon(
                          h.met ? Icons.check_circle : Icons.circle_outlined,
                          size: 16,
                          color: h.met
                              ? GotiColors.success
                              : GotiColors.divider,
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Create a goal, or edit the target (and end date) of [existing].
Future<void> showGoalEditor(
  BuildContext context,
  WidgetRef ref, {
  Goal? existing,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: GotiColors.bgRaised,
  builder: (context) => _GoalEditor(existing: existing),
);

class _GoalEditor extends ConsumerStatefulWidget {
  const _GoalEditor({this.existing});

  final Goal? existing;

  @override
  ConsumerState<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends ConsumerState<_GoalEditor> {
  late GoalType _type = widget.existing?.type ?? GoalType.distance;
  late GoalPeriod _period = widget.existing?.period ?? GoalPeriod.week;
  late DateTime? _endsOn = widget.existing?.endsOn;
  late final TextEditingController _target;
  String? _error;
  var _saving = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final fmt = ref.read(unitFormatterProvider);
    final g = widget.existing;
    String initial = '';
    if (g != null) {
      final v = switch (g.type) {
        GoalType.distance ||
        GoalType.longestRide => fmt.distanceToUser(g.target),
        GoalType.elevation => fmt.elevationToUser(g.target),
        GoalType.rideCount => g.target,
      };
      initial = v == v.roundToDouble()
          ? v.toStringAsFixed(0)
          : v.toStringAsFixed(1);
    }
    _target = TextEditingController(text: initial);
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  String _unit(UnitFormatter fmt) => switch (_type) {
    GoalType.distance || GoalType.longestRide => fmt.unit.distanceLabel,
    GoalType.elevation => fmt.elevationLabel,
    GoalType.rideCount => 'rides',
  };

  Future<void> _save() async {
    final fmt = ref.read(unitFormatterProvider);
    final raw = double.tryParse(_target.text.trim().replaceAll(',', '.'));
    if (raw == null || raw <= 0) {
      setState(() => _error = 'Enter a target greater than zero.');
      return;
    }
    if (_type == GoalType.rideCount && raw != raw.roundToDouble()) {
      setState(() => _error = 'Rides must be a whole number.');
      return;
    }
    if (_period == GoalPeriod.once && _endsOn == null) {
      setState(() => _error = 'Choose the date to reach this goal by.');
      return;
    }
    final target = switch (_type) {
      GoalType.distance || GoalType.longestRide => fmt.distanceFromUser(raw),
      GoalType.elevation => fmt.elevationFromUser(raw),
      GoalType.rideCount => raw,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(goalsRepositoryProvider);
    try {
      if (_editing) {
        await repo.updateTarget(widget.existing!.id, target, endsOn: _endsOn);
      } else {
        await repo.create(
          userId: ref.read(currentUserIdProvider),
          type: _type,
          period: _period,
          target: target,
          endsOn: _period == GoalPeriod.once ? _endsOn : null,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = "The goal couldn't be saved. Try again.";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = ref.watch(unitFormatterProvider);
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
            Text(_editing ? 'Edit goal' : 'New goal', style: GotiText.title),
            if (!_editing) ...[
              const SizedBox(height: GotiSpace.lg),
              const SectionHeader('What'),
              const SizedBox(height: GotiSpace.sm),
              Wrap(
                spacing: GotiSpace.sm,
                runSpacing: GotiSpace.sm,
                children: [
                  for (final t in GoalType.values)
                    ChoiceChip(
                      label: Text(t.label),
                      selected: t == _type,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                ],
              ),
              const SizedBox(height: GotiSpace.lg),
              const SectionHeader('When'),
              const SizedBox(height: GotiSpace.sm),
              Wrap(
                spacing: GotiSpace.sm,
                runSpacing: GotiSpace.sm,
                children: [
                  for (final p in GoalPeriod.values)
                    ChoiceChip(
                      label: Text(p.label),
                      selected: p == _period,
                      onSelected: (_) => setState(() => _period = p),
                    ),
                ],
              ),
            ],
            if (_period == GoalPeriod.once) ...[
              const SizedBox(height: GotiSpace.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _endsOn == null
                          ? 'No end date chosen'
                          : 'By ${DateFormat.yMMMd().format(_endsOn!)}',
                      style: GotiText.body,
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final now = DateTime.now();
                      final d = await showDatePicker(
                        context: context,
                        firstDate: DateTime(now.year, now.month, now.day),
                        lastDate: DateTime(now.year + 5, 12, 31),
                        initialDate:
                            _endsOn ??
                            DateTime(now.year, now.month + 1, now.day),
                      );
                      if (d != null) setState(() => _endsOn = d);
                    },
                    child: const Text('Choose date'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: GotiSpace.lg),
            TextField(
              controller: _target,
              autofocus: _editing,
              keyboardType: TextInputType.numberWithOptions(
                decimal: _type != GoalType.rideCount,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: 'Target',
                suffixText: _unit(fmt),
                errorText: _error,
              ),
              onSubmitted: (_) => _save(),
            ),
            if (!_editing && ref.watch(currentUserIdProvider) == null) ...[
              const SizedBox(height: GotiSpace.sm),
              const Text(
                'Saved on this device. Sign in to keep goals in your account.',
                style: GotiText.label,
              ),
            ],
            const SizedBox(height: GotiSpace.xl),
            PrimaryButton(
              label: _editing ? 'Save' : 'Create goal',
              loading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
