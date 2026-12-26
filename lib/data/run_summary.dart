/// The Run page's interval summary, built from what a Run stores: its track, its Steps as run and its copy of the Interval plan. Pure code.
library;

import 'dart:math';

import 'cardio.dart' show formatPace;
import 'grade_adjusted.dart';
import 'hr_zones.dart';
import 'intervals.dart';
import 'pace_zones.dart';
import 'run_analysis.dart';
import 'track.dart';

/// The plan's Steps after its warm-up, in running order: all of them when it does not start with one.
List<PlannedStep> _afterWarmup(IntervalPlan plan) {
  final steps = plan.steps;
  return steps.isNotEmpty && steps.first.kind == StepKind.warmup ? steps.sublist(1) : steps;
}

/// Whether Apply plan can lay [plan] over a track: every Step after the warm-up needs a length, except a cool-down at the end, which runs to the end.
bool canApplyPlan(IntervalPlan plan) {
  final rest = _afterWarmup(plan);
  return [for (final (k, s) in rest.indexed) s.target != null || (k == rest.length - 1 && s.kind == StepKind.cooldown)].every((ok) => ok);
}

/// Whether a Run with [track] offers Apply plan: it needs time and distance, and Steps that are not a guided run's (at most one, as a plain Run or a
/// free Interval run where Next was never pressed has). [applied]: a plan was applied to it before, so its Steps may be replaced again.
bool canApplyPlanTo(Track track, {bool applied = false}) =>
    timedIndices(withGpsDistance(track)).length >= 2 && (applied || (track.steps?.length ?? 0) <= 1);

/// A gap between two points longer than this, with no running across it, is a pause: a recording keeps no points while paused.
const pauseGapSec = 10;

/// [track]'s Steps as run, had Daniel run [plan] from its start with the warm-up ending [warmupEndSec] seconds in (Apply plan).
/// The plan's first Step is the warm-up, from the start to [warmupEndSec]. Each later Step lasts its time on the moving clock or its distance on
/// the track's distance, as a guided recording marks them. The Step running when the track ends is kept short and the rest are dropped.
List<StepMark> applyPlan(Track track, IntervalPlan plan, int warmupEndSec) {
  if (!canApplyPlan(plan)) throw ArgumentError.value(plan.name, 'plan', 'has an open Step after the first');
  final t = withGpsDistance(track);
  final idx = timedIndices(t);
  if (idx.length < 2) return const [];
  final time = t.time!, dist = t.distance!;
  final end = time[idx.last]!.toDouble();
  double distAt(double sec) => distAtSec(t, idx, sec);

  // Daniel's pauses: a recording keeps no points while paused and adds no distance over one.
  final pauses = <(double, double)>[];
  for (var k = 1; k < idx.length; k++) {
    final a = time[idx[k - 1]]!, b = time[idx[k]]!;
    if (b - a > pauseGapSec && dist[idx[k]]! - dist[idx[k - 1]]! < autoPauseSpeed * (b - a)) pauses.add((a.toDouble(), b.toDouble()));
  }
  double pausedIn(double from, double to) => pauses.fold(0.0, (n, p) => n + max(0.0, min(to, p.$2) - max(from, p.$1)));

  /// When [seconds] of moving clock have passed since [from].
  double after(double from, int seconds) {
    var at = from, left = seconds.toDouble();
    for (final (a, b) in pauses) {
      if (b <= at) continue;
      if (a >= at + left) break;
      left -= max(0.0, a - at);
      at = b;
    }
    return at + left;
  }

  final out = <StepMark>[];
  void add(StepKind kind, double from, double to) => out.add(StepMark(
      kind, from.round(), to.round(), (to - from - pausedIn(from, to)).round(), double.parse((distAt(to) - distAt(from)).toStringAsFixed(1))));

  /// When a Step starting at [from] has covered [meters], or [end].
  double reached(double from, int meters) {
    final goal = distAt(from) + meters;
    for (var k = 1; k < idx.length; k++) {
      final i = idx[k], p = idx[k - 1];
      if (time[i]! <= from || dist[i]! < goal) continue;
      final a = time[p]! < from ? from : time[p]!.toDouble(), da = distAt(a);
      return dist[i]! <= da ? time[i]!.toDouble() : a + (time[i]! - a) * (goal - da) / (dist[i]! - da);
    }
    return end;
  }

  var at = min(warmupEndSec.toDouble(), end);
  add(StepKind.warmup, 0, at);
  final rest = _afterWarmup(plan);
  for (final (k, s) in rest.indexed) {
    if (at >= end) break;
    final target = s.target;
    final to = k == rest.length - 1 && s.kind == StepKind.cooldown // the plan's own cool-down carries on until Finish
        ? end
        : target!.isTime ? after(at, target.seconds!) : reached(at, target.meters!);
    add(s.kind, at, to < end ? to : end);
    at = to;
  }
  if (at < end) add(StepKind.cooldown, at, end); // after the plan, as a free run's recorder does
  return out;
}

/// The totals of one Step kind on a Run: how many Steps, their time and distance, their average pace (all the time over all the distance of the
/// Steps that have distance) and average HR (every reading inside them), and the fastest of them by pace.
class KindTotals {
  const KindTotals(this.kind, {required this.count, required this.sec, required this.meters, this.avgPaceSecPerKm, this.avgHr, this.fastest, this.fastestNumber});

  final StepKind kind;
  final int count, sec;
  final double meters;

  /// Null when none of the Steps has distance.
  final double? avgPaceSecPerKm;

  /// Null when none of the Steps has an HR reading.
  final int? avgHr;

  /// The fastest Step with distance, and its number among the Steps of its kind from 1 ("Rep 3"); null when none has distance.
  final StepMark? fastest;
  final int? fastestNumber;
}

/// A Step is on target when its pace, in whole seconds as shown, is within this many seconds per km of its Target pace, either way.
const onTargetToleranceSecPerKm = 5;

/// How a Step's pace compared with its Target pace.
enum TargetFit { onTarget, tooFast, tooSlow }

/// One Step as the Steps table shows it: its label ("Rep 3"), its time, distance and pace, its average HR and that HR's zone, and its Target
/// pace with how far off it was.
class StepRow {
  const StepRow(this.step, {required this.label, this.avgHr, this.hrZone, this.targetPaceSecPerKm});

  final StepMark step;
  final String label;

  /// Null when no HR reading falls inside the Step.
  final int? avgHr;

  /// The HR zone, 1 to 5, of [avgHr] at the Max HR in force; null without [avgHr] or without a Max HR.
  final int? hrZone;

  /// The Target pace of the planned Step it ran, in seconds per km; null on a free run, or when that Step has none or the plan has no such Step.
  final int? targetPaceSecPerKm;

  /// The pace in whole seconds per km, as shown, minus [targetPaceSecPerKm]: positive is slower. Null without either.
  int? get paceDiffSecPerKm => switch ((paceSecPerKm, targetPaceSecPerKm)) { (final p?, final t?) => p.round() - t, _ => null };

  /// Null when [paceDiffSecPerKm] is: the Step is not judged.
  TargetFit? get fit => switch (paceDiffSecPerKm) {
        null => null,
        final d when d.abs() <= onTargetToleranceSecPerKm => TargetFit.onTarget,
        final d => d < 0 ? TargetFit.tooFast : TargetFit.tooSlow,
      };

  StepKind get kind => step.kind;
  int get sec => step.sec;
  double get meters => step.meters;
  double? get paceSecPerKm => step.paceSecPerKm;
}

/// Something with totals per Step kind, looked up by kind.
mixin HasKindTotals {
  List<KindTotals> get totals;

  KindTotals? totalsOf(StepKind kind) => totals.where((t) => t.kind == kind).firstOrNull;
}

/// One Round of a Repeat on a planned Interval run: its number in its Repeat from 1, the rows it spans ([first] to [last] in [RunSummary.rows])
/// and its own totals per Step kind.
class Round with HasKindTotals {
  const Round(this.number, {required this.first, required this.last, required this.totals});

  final int number, first, last;

  /// One entry per Step kind the Round ran, in the order of [RunSummary.totals].
  @override
  final List<KindTotals> totals;

  /// The time and distance of all the Round's Steps.
  int get sec => totals.fold(0, (n, t) => n + t.sec);
  double get meters => totals.fold(0.0, (n, t) => n + t.meters);
}

/// One bar of the Steps chart: a Step (or a Lap of a Run with Laps) as wide as it lasted and as tall as its pace.
class StepBar {
  const StepBar({required this.startSec, required this.sec, required this.label, this.kind, this.paceSecPerKm, this.avgHr, this.paceZone});

  /// Where it starts and how long it lasted on the run's clock (pauses included, so the bars tile the run), in seconds.
  final int startSec, sec;

  /// "Rep 3", "Recovery", "Lap 2".
  final String label;

  /// Null for a Lap.
  final StepKind? kind;

  /// Null without distance: drawn as a low bar.
  final double? paceSecPerKm;
  final int? avgHr;

  /// The pace zone, 1 to 6, of [paceSecPerKm] in the zones in force at the Run's start; null without a pace or without pace zones.
  final int? paceZone;

  /// "Rep 3 · 4:36 /km · Zone 4 · Threshold · 172 bpm", leaving out the pace, zone or HR it has not.
  String get header => [
        label,
        if (paceSecPerKm != null) '${formatPace(paceSecPerKm!)} /km',
        if (paceZone != null) paceZoneLabel(paceZone!),
        if (avgHr != null) '$avgHr bpm',
      ].join(' · ');
}

/// What the Run page shows of a Run's track, built by [summarizeRun]: the page renders it and computes nothing itself.
class RunSummary with HasKindTotals {
  const RunSummary({required this.totals, required this.rows, required this.repSpansKm, required this.rounds, required this.splits, this.elevation, required this.laps, required this.bars, this.onTargetPct, this.walkingSec, this.gradeCostRatio, required this.series, required this.gapSeries, this.paceZones, this.paceZoneSec});

  /// The Steps chart: one bar per row, or per Lap on a Run with Laps and no Steps; empty with neither. On an Interval run, bar i is row i.
  final List<StepBar> bars;

  /// One entry per Step kind the Run has, in the order Reps, Recovery, Warm-up, Cool-down; empty without Steps.
  @override
  final List<KindTotals> totals;

  /// One row per Step, in running order; empty without Steps.
  final List<StepRow> rows;

  /// Km splits with their elevation change; the last may be shorter. Empty without time and distance.
  final List<KmSplit> splits;

  /// Gain, descent and min/max altitude; null when the track has no altitude.
  final Elevation? elevation;

  /// Whether the splits have an elevation column: not without altitude.
  bool get splitElevation => splits.any((s) => s.elevationM != null);

  /// The Run's Laps ([lapsOf]); empty without Lap marks.
  final List<Lap> laps;

  /// The length of [split]'s pace bar, 0 to 1: its speed as a share of the fastest split's, so longer is faster.
  double splitBar(KmSplit split) => splits.map((s) => s.paceSecPerKm).reduce(min) / split.paceSecPerKm;

  /// The pace zone, 1 to 6, of [split]'s pace; null without [paceZones].
  int? splitZone(KmSplit split) => paceZoneOf(paceZones, split.paceSecPerKm);

  /// Where each rep starts and ends on the Run page chart's distance axis, in km, in running order: the pace chart shades them. Empty without
  /// reps or without time and distance on the track.
  final List<(double, double)> repSpansKm;

  /// The Rounds of the plan's Repeats, in running order, each over consecutive [rows]; rows in none are Steps outside a Repeat or Steps the plan
  /// did not have. Empty without a plan (a free Interval run is shown flat).
  final List<Round> rounds;

  /// The pace zones in force when the Run started; null when there was no 10 km prediction then.
  final PaceZones? paceZones;

  /// Seconds in each pace zone, Zone 1 first ([paceZoneSeconds]); null without [paceZones] or without time and distance.
  final List<double>? paceZoneSec;

  /// The share of the reps that were judged against a Target pace (see [StepRow.fit]) that were on target, in whole percent; null when none was.
  final int? onTargetPct;

  /// Moving time slower than walking speed, stops left out ([walkingSec] in run_analysis.dart); null without time and distance.
  final int? walkingSec;

  /// The energy cost of the Run's grades over the cost of the same distance on the flat ([flatEquivalent]): above 1 for a Run that climbs more
  /// than it drops. Null without altitude, or with an altitude that never changes.
  final double? gradeCostRatio;

  /// The grade-adjusted pace of a Run whose pace is [paceSecPerKm]: the pace on the flat for the same effort. Null when [gradeCostRatio] is.
  double? gradeAdjustedPaceSecPerKm(double paceSecPerKm) => gradeCostRatio == null ? null : paceSecPerKm / gradeCostRatio!;

  /// The Run page chart's (km, value) points of each metric ([chartSeries]); a metric with fewer than two has no chart.
  final Map<RunMetric, List<(double, double)>> series;

  /// The pace chart's grade-adjusted pace line ([gradeAdjustedPaceSeries]); empty when [gradeCostRatio] is null.
  final List<(double, double)> gapSeries;
}

/// The order the totals are shown in: the hard part first.
const _totalsOrder = [StepKind.rep, StepKind.recovery, StepKind.warmup, StepKind.cooldown];

/// The totals of the [kind] Steps among [steps], with HR from [track] when given; null when there is none of them.
KindTotals? kindTotals(List<StepMark> steps, StepKind kind, {Track? track}) {
  final of = [for (final s in steps) if (s.kind == kind) s];
  if (of.isEmpty) return null;
  var paceSec = 0;
  var paceM = 0.0;
  StepMark? fastest;
  int? fastestNumber;
  for (final (i, s) in of.indexed) {
    final pace = s.paceSecPerKm;
    if (pace == null) continue;
    paceSec += s.sec;
    paceM += s.meters;
    if (fastest == null || pace < fastest.paceSecPerKm!) (fastest, fastestNumber) = (s, i + 1);
  }
  return KindTotals(kind,
      count: of.length,
      sec: of.fold(0, (n, s) => n + s.sec),
      meters: of.fold(0.0, (n, s) => n + s.meters),
      avgPaceSecPerKm: paceM > 0 ? paceSec / (paceM / 1000) : null,
      avgHr: track == null ? null : stepsAvgHr(track, of),
      fastest: fastest,
      fastestNumber: fastestNumber);
}

/// The totals of each Step kind among [steps], in [_totalsOrder], with HR from [track].
List<KindTotals> _totals(List<StepMark> steps, Track track) => [for (final k in _totalsOrder) ?kindTotals(steps, k, track: track)];

/// Each of [steps]' labels as the Steps table shows them: reps numbered in running order ("Rep 3"), the others by kind ("Recovery").
List<String> stepLabels(List<StepMark> steps) {
  var rep = 0;
  return [for (final s in steps) stepLabel(s.kind, rep: s.kind == StepKind.rep ? ++rep : null)];
}

/// The Run page summary of a Run with [track] (its points and its Steps as run). [maxHr]: the Max HR in force, for each Step's HR zone.
/// [plan]: the Run's copy of its Interval plan, for each Step's Target pace and the Rounds; null for a free run. [paceZones]: the pace zones in
/// force at the Run's start ([paceZonesAt]), for the time in each zone and the zone of each bar and split.
RunSummary summarizeRun(Track track, {int? maxHr, IntervalPlan? plan, PaceZones? paceZones}) {
  final steps = track.steps ?? const <StepMark>[];
  final planned = plan?.steps ?? const <PlannedStep>[];
  final match = matchToPlan(planned, steps);
  final labels = stepLabels(steps);
  final rows = [
    for (final (i, s) in steps.indexed)
      if (stepAvgHr(track, s) case final hr)
        StepRow(s,
            label: labels[i],
            avgHr: hr,
            hrZone: hr == null || maxHr == null ? null : zoneOf(hr, maxHr),
            targetPaceSecPerKm: match[i] == null ? null : planned[match[i]!].step.pace),
  ];
  final judged = [for (final r in rows) if (r.kind == StepKind.rep && r.fit != null) r.fit];
  final laps = lapsOf(track);
  return RunSummary(
      totals: _totals(steps, track),
      rows: rows,
      repSpansKm: _repSpansKm(track, steps),
      rounds: plan == null ? const [] : _rounds(track, steps, plan, match),
      splits: splitsPerKm(track),
      elevation: elevationOf(track),
      laps: laps,
      bars: rows.isEmpty ? _lapBars(track, laps, paceZones) : [
        for (final r in rows)
          StepBar(startSec: r.step.startSec, sec: r.step.endSec - r.step.startSec, label: r.label, kind: r.kind, paceSecPerKm: r.paceSecPerKm, avgHr: r.avgHr,
              paceZone: paceZoneOf(paceZones, r.paceSecPerKm)),
      ],
      paceZones: paceZones,
      paceZoneSec: paceZones == null ? null : paceZoneSeconds(track, paceZones),
      onTargetPct: judged.isEmpty ? null : (100 * judged.where((f) => f == TargetFit.onTarget).length / judged.length).round(),
      walkingSec: walkingSec(track),
      gradeCostRatio: switch (flatEquivalent(track)) { final eq? => eq.ratio(0, eq.lengthM), null => null },
      series: {for (final m in RunMetric.values) m: chartSeries(track, m)},
      gapSeries: gradeAdjustedPaceSeries(track));
}

/// [steps] grouped into the Rounds of [plan]'s Repeats: each Step matched to the plan as Last time matches them ([match], from [matchToPlan]),
/// and each run of consecutive Steps from the same Round of the same Repeat made one [Round].
List<Round> _rounds(Track track, List<StepMark> steps, IntervalPlan plan, List<int?> match) {
  // The (Repeat, Round) of each of plan.steps, in the order IntervalPlan.steps writes them out; null outside a Repeat.
  final roundOf = <(int, int)?>[];
  for (final (r, item) in plan.items.indexed) {
    switch (item) {
      case PlanStep():
        roundOf.add(null);
      case PlanRepeat():
        for (var n = 1; n <= item.times; n++) {
          for (final _ in item.steps) {
            roundOf.add((r, n));
          }
        }
    }
  }
  final keys = [for (final j in match) j == null ? null : roundOf[j]];
  final out = <Round>[];
  for (var i = 0; i < steps.length;) {
    final key = keys[i];
    var last = i;
    while (key != null && last + 1 < steps.length && keys[last + 1] == key) {
      last++;
    }
    if (key != null) out.add(Round(key.$2, first: i, last: last, totals: _totals(steps.sublist(i, last + 1), track)));
    i = last + 1;
  }
  return out;
}

/// The Steps chart of a Run with [laps]: one bar per Lap, in [zones] when given.
List<StepBar> _lapBars(Track track, List<Lap> laps, PaceZones? zones) => [
      for (final l in laps)
        StepBar(
            startSec: l.startSec,
            sec: l.durationSec,
            label: 'Lap ${l.index}',
            paceSecPerKm: l.paceSecPerKm,
            paceZone: paceZoneOf(zones, l.paceSecPerKm),
            avgHr: stepAvgHr(track, StepMark(StepKind.rep, l.startSec, l.startSec + l.durationSec, l.durationSec, l.distanceM ?? 0))),
    ];

/// [steps]' reps as (start, end) km on [track]'s distance, the axis [chartSeries] draws on.
List<(double, double)> _repSpansKm(Track track, List<StepMark> steps) {
  final t = withGpsDistance(track);
  final idx = timedIndices(t);
  if (idx.length < 2) return const [];
  return [
    for (final s in steps)
      if (s.kind == StepKind.rep) (distAtSec(t, idx, s.startSec) / 1000, distAtSec(t, idx, s.endSec) / 1000),
  ];
}
