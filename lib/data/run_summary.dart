/// The Run page's interval summary, built from what a Run stores: its track, its Steps as run and its copy of the Interval plan. Pure code.
library;

import 'dart:math';

import 'intervals.dart';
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
  double distAt(double sec) {
    if (sec <= time[idx.first]!) return dist[idx.first]!;
    for (var k = 1; k < idx.length; k++) {
      final i = idx[k], p = idx[k - 1];
      if (time[i]! >= sec) {
        final span = time[i]! - time[p]!;
        return span <= 0 ? dist[i]! : dist[p]! + (dist[i]! - dist[p]!) * (sec - time[p]!) / span;
      }
    }
    return dist[idx.last]!;
  }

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
