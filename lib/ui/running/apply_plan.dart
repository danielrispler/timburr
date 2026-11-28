import 'package:flutter/material.dart';

import '../../data/cardio.dart';
import '../../data/interval_store.dart';
import '../../data/intervals.dart';
import '../../data/run_summary.dart';
import '../../data/track.dart';
import '../core/theme.dart';
import 'interval_plans.dart' show ClockInputFormatter;

/// Apply plan: lays a saved Interval plan over Run [runId]'s [track] from where Daniel says the warm-up ended, shows the Steps it gives, and saves them.
class ApplyPlanPage extends StatefulWidget {
  const ApplyPlanPage({super.key, required this.store, required this.runId, required this.track});

  final CardioStore store;
  final String runId;
  final Track track;

  @override
  State<ApplyPlanPage> createState() => _ApplyPlanPageState();
}

class _ApplyPlanPageState extends State<ApplyPlanPage> {
  SavedPlan? _plan;
  // Applied before: start from the warm-up end used then.
  late final _warmupEnd = TextEditingController(text: switch (widget.track.steps) { [final w, _, ...] when w.kind == StepKind.warmup => clock(w.endSec), _ => '' });

  @override
  void dispose() {
    _warmupEnd.dispose();
    super.dispose();
  }

  int? get _warmupSec => switch (parseDuration(_warmupEnd.text)) { final s? when s > 0 => s, _ => null };

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).disabledColor;
    final plan = _plan, warmup = _warmupSec;
    final steps = plan == null || warmup == null ? const <StepMark>[] : applyPlan(widget.track, plan.plan, warmup);
    return Scaffold(
      appBar: AppBar(title: const Text('Apply plan'), actions: [
        TextButton(
          onPressed: steps.isEmpty
              ? null
              : () async {
                  await widget.store.intervals.applyPlanToRun(widget.runId, plan!, warmup!);
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('Save'),
        ),
      ]),
      body: StreamBuilder<List<SavedPlan>>(
        stream: widget.store.intervals.watchPlans(),
        builder: (context, snap) {
          final plans = [for (final p in snap.data ?? const <SavedPlan>[]) if (canApplyPlan(p.plan)) p];
          var rep = 0;
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 12, 20, 0), child: SectionTitle('Plan')),
            if (snap.hasData && plans.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text('No plan to apply. Save an Interval plan where every Step after the warm-up has a time or distance.'),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final p in plans) ChoiceChip(label: Text(p.plan.name), selected: _plan?.id == p.id, onSelected: (_) => setState(() => _plan = p)),
              ]),
            ),
            if (plan != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(plan.plan.describe())),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _warmupEnd,
                keyboardType: TextInputType.number,
                inputFormatters: const [ClockInputFormatter()],
                decoration: const InputDecoration(labelText: 'Warm-up ended at', hintText: 'm:ss', helperText: 'Time from the start of the Run'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (steps.isNotEmpty) TileGroup(title: 'Steps', children: [
              for (final s in steps)
                () {
                  if (s.kind == StepKind.rep) rep++;
                  final style = s.kind == StepKind.rep ? null : TextStyle(color: grey);
                  return ListTile(
                    dense: true,
                    leading: SizedBox(width: 80, child: Text(stepLabel(s.kind, rep: s.kind == StepKind.rep ? rep : null), style: style)),
                    title: Text('${(s.meters / 1000).toStringAsFixed(2)} km · ${formatDuration(s.sec)}${s.paceSecPerKm == null ? '' : ' · ${formatPace(s.paceSecPerKm!)} /km'}', style: style),
                    trailing: Text(clock(s.startSec), style: style),
                  );
                }(),
            ]),
          ]);
        },
      ),
    );
  }
}
