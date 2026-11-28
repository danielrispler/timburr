import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/grade_adjusted.dart';
import 'package:timburr/data/intervals.dart';
import 'package:timburr/data/run_analysis.dart';
import 'package:timburr/data/pace_zones.dart';
import 'package:timburr/data/run_summary.dart';
import 'package:timburr/data/track.dart';

/// A track with a point every second from 0 to [end], running at [mps] meters per second.
Track steady(int end, {double mps = 3}) => Track(time: [for (var t = 0; t <= end; t++) t], distance: [for (var t = 0; t <= end; t++) t * mps]);

IntervalPlan plan(List<PlanItem> items) => IntervalPlan(name: 'Test', items: items);

const warmup = PlanStep('w', StepKind.warmup, null);

PlanStep rep(StepTarget t) => PlanStep('r', StepKind.rep, t);

PlanStep recovery(StepTarget t) => PlanStep('c', StepKind.recovery, t);

/// Daniel's 27 Nov Interval run as recorded, its positions moved so the real route is not in the repo.
Track nov27() {
  final j = (jsonDecode(File('test/fixtures/nov27_interval_run.json').readAsStringSync()) as Map).cast<String, Object?>();
  List<double?> d(String k) => [for (final v in j[k] as List) (v as num?)?.toDouble()];
  List<int?> i(String k) => [for (final v in j[k] as List) (v as num?)?.round()];
  return Track(time: i('t'), distance: d('d'), lat: d('lat'), lon: d('lon'), altitude: d('alt'), hr: i('hr'), steps: [for (final s in j['iv'] as List) StepMark.fromJson(s as List)]);
}

/// (kind, start, end, sec, meters) of each Step, to compare with literals.
List<(StepKind, int, int, int, double)> rows(List<StepMark> steps) => [for (final s in steps) (s.kind, s.startSec, s.endSec, s.sec, s.meters)];

void main() {
  test('Apply plan is offered on a track with time and distance and at most one Step, or again on one a plan was applied to', () {
    final p = plan([warmup, rep(const StepTarget.time(60))]);
    final plain = steady(100);
    final applied = Track(time: plain.time, distance: plain.distance, steps: applyPlan(plain, p, 10));
    expect(canApplyPlanTo(plain), isTrue);
    expect(canApplyPlanTo(nov27()), isTrue); // one Warm-up Step
    expect(canApplyPlanTo(applied), isFalse); // a guided run's Steps are not replaced
    expect(canApplyPlanTo(applied, applied: true), isTrue);
    expect(canApplyPlanTo(Track(time: [0, 60, 120])), isFalse); // no distance: a treadmill run
  });

  group('applyPlan', () {
    test('the warm-up runs to its end, then each time Step lasts its time', () {
      final p = plan([warmup, PlanRepeat('x', 2, [rep(const StepTarget.time(60)), recovery(const StepTarget.time(30))])]);
      expect(rows(applyPlan(steady(200), p, 20)), [
        (StepKind.warmup, 0, 20, 20, 60.0),
        (StepKind.rep, 20, 80, 60, 180.0),
        (StepKind.recovery, 80, 110, 30, 90.0),
        (StepKind.rep, 110, 170, 60, 180.0),
        (StepKind.recovery, 170, 200, 30, 90.0),
      ]);
    });

    test('a distance Step lasts its distance, its end found between two points', () {
      final p = plan([warmup, rep(const StepTarget.meters(400)), recovery(const StepTarget.time(60))]);
      expect(rows(applyPlan(steady(300, mps: 3), p, 10)), [
        (StepKind.warmup, 0, 10, 10, 30.0),
        (StepKind.rep, 10, 143, 133, 400.0), // 400 m at 3 m/s is 133.3 s
        (StepKind.recovery, 143, 203, 60, 180.0),
        (StepKind.cooldown, 203, 300, 97, 290.0),
      ]);
    });

    test('a pause (a gap in the points with no distance across it) is left off a time Step', () {
      // Points every second, but none from 30 to 50: Daniel paused there, and the distance did not move.
      final times = [for (var t = 0; t <= 200; t++) if (t <= 30 || t >= 50) t];
      final track = Track(time: times, distance: [for (final t in times) (t <= 30 ? t : t - 20) * 3.0]);
      final p = plan([warmup, rep(const StepTarget.time(60))]);
      expect(rows(applyPlan(track, p, 10)), [
        (StepKind.warmup, 0, 10, 10, 30.0),
        (StepKind.rep, 10, 90, 60, 180.0), // 20 s paused, so it ends 80 s on
        (StepKind.cooldown, 90, 200, 110, 330.0),
      ]);
    });

    test('a gap that covers distance (lost GPS) is not a pause', () {
      final times = [for (var t = 0; t <= 200; t++) if (t <= 30 || t >= 50) t];
      final track = Track(time: times, distance: [for (final t in times) t * 3.0]);
      final p = plan([warmup, rep(const StepTarget.time(60))]);
      expect(rows(applyPlan(track, p, 10)).take(2), [
        (StepKind.warmup, 0, 10, 10, 30.0),
        (StepKind.rep, 10, 70, 60, 180.0),
      ]);
    });

    test('a plan longer than the run stops at its end: the Step running then is kept short, the rest dropped', () {
      final p = plan([warmup, PlanRepeat('x', 5, [rep(const StepTarget.time(60)), recovery(const StepTarget.time(30))])]);
      expect(rows(applyPlan(steady(130), p, 10)), [
        (StepKind.warmup, 0, 10, 10, 30.0),
        (StepKind.rep, 10, 70, 60, 180.0),
        (StepKind.recovery, 70, 100, 30, 90.0),
        (StepKind.rep, 100, 130, 30, 90.0),
      ]);
    });

    test('a run longer than the plan ends in a cool-down', () {
      final p = plan([warmup, rep(const StepTarget.time(60))]);
      expect(rows(applyPlan(steady(100), p, 10)).last, (StepKind.cooldown, 70, 100, 30, 90.0));
    });

    test("the plan's own cool-down runs to the end, whatever its length", () {
      final p = plan([warmup, rep(const StepTarget.time(60)), const PlanStep('d', StepKind.cooldown, StepTarget.time(10))]);
      expect(rows(applyPlan(steady(100), p, 10)).skip(1), [
        (StepKind.rep, 10, 70, 60, 180.0),
        (StepKind.cooldown, 70, 100, 30, 90.0),
      ]);
    });

    test('a plan with an open Step after the first cannot be applied', () {
      final open = plan([warmup, rep(const StepTarget.time(60)), recovery(const StepTarget.time(30)).copy(target: () => null), rep(const StepTarget.time(60))]);
      expect(canApplyPlan(open), isFalse);
      expect(() => applyPlan(steady(300), open, 10), throwsArgumentError);
      expect(canApplyPlan(plan([warmup, rep(const StepTarget.time(60))])), isTrue);
      expect(canApplyPlan(plan([warmup, rep(const StepTarget.time(60)), const PlanStep('d', StepKind.cooldown, null)])), isTrue); // an open cool-down at the end just runs to the end
    });

    test('a plan that does not start with a warm-up gets one before its first Step', () {
      final p = plan([rep(const StepTarget.time(60))]);
      expect(rows(applyPlan(steady(100), p, 10)).take(2), [
        (StepKind.warmup, 0, 10, 10, 30.0),
        (StepKind.rep, 10, 70, 60, 180.0),
      ]);
    });

    test('re-applying ignores the Steps the track already has', () {
      final p = plan([warmup, rep(const StepTarget.time(60))]);
      final before = steady(100);
      final marked = Track(time: before.time, distance: before.distance, steps: applyPlan(before, plan([warmup, rep(const StepTarget.time(20))]), 30));
      expect(rows(applyPlan(marked, p, 10)), rows(applyPlan(before, p, 10)));
    });

    test('the 27 Nov run: with the 5-Round plan and a 6:10 warm-up end, the 2:00 reps start where the session had them', () {
      final track = nov27();
      expect(track.steps!.single.kind, StepKind.warmup); // as recorded: a free Interval run where Next was never pressed
      final p = plan([
        warmup,
        PlanRepeat('x', 5, [
          const PlanStep('a', StepKind.rep, StepTarget.time(120)),
          recovery(const StepTarget.time(60)),
          const PlanStep('b', StepKind.rep, StepTarget.time(30)),
          const PlanStep('d', StepKind.recovery, StepTarget.time(180)),
        ]),
      ]);
      final steps = applyPlan(track, p, 6 * 60 + 10);
      final reps = [for (final s in steps) if (s.kind == StepKind.rep) s];
      expect([for (final r in reps) if (r.sec == 120) clock(r.startSec)], ['6:10', '12:40', '19:10', '25:40', '32:10']);
      expect(reps, hasLength(10));
      expect(clock(reps.last.endSec), '35:40');
      expect(steps.last.endSec, 2156); // every second of the run is in a Step
      expect((steps.last.kind, steps.last.sec), (StepKind.recovery, 16)); // the 5th Round's 3:00 recovery, cut short by Finish at 35:56
      expect(steps.first.startSec, 0);
    });
  });

  group('summarizeRun', () {
    StepMark m(StepKind k, int start, int end, double meters) => StepMark(k, start, end, end - start, meters);

    test('totals each Step kind: count, time, distance, average pace and HR, in the order Reps, Recovery, Warm-up, Cool-down', () {
      final steps = [
        m(StepKind.warmup, 0, 600, 1500),
        m(StepKind.rep, 600, 700, 400), // 4:10 /km
        m(StepKind.recovery, 700, 760, 150),
        m(StepKind.rep, 760, 850, 400), // 3:45 /km, the fastest
        m(StepKind.recovery, 850, 910, 120),
        m(StepKind.cooldown, 910, 1210, 900),
      ];
      final track = Track(time: [0, 300, 650, 720, 800, 880, 1000], hr: [120, 130, 170, 140, 180, 150, 135], steps: steps);
      final t = summarizeRun(track).totals;
      expect([for (final k in t) k.kind], [StepKind.rep, StepKind.recovery, StepKind.warmup, StepKind.cooldown]);
      final reps = t.first;
      expect((reps.count, reps.sec, reps.meters, reps.avgHr), (2, 190, 800.0, 175));
      expect(reps.avgPaceSecPerKm, closeTo(237.5, 0.01)); // 190 s over 0.8 km
      expect((reps.fastest!.startSec, reps.fastestNumber), (760, 2));
      final rec = t[1];
      expect((rec.count, rec.sec, rec.meters, rec.avgHr), (2, 120, 270.0, 145));
      expect(rec.avgPaceSecPerKm, closeTo(120 / 0.27, 0.01));
      expect((t[2].avgHr, t[3].avgHr), (125, 135));
    });

    test('Steps without distance give no pace and no fastest, Steps without HR readings no HR, and the time still counts', () {
      final steps = [m(StepKind.rep, 0, 60, 0), m(StepKind.rep, 60, 120, 250), m(StepKind.recovery, 120, 180, 0)];
      final t = summarizeRun(Track(time: [0, 30, 90], hr: [150, null, null], steps: steps));
      final reps = t.totalsOf(StepKind.rep)!, rec = t.totalsOf(StepKind.recovery)!;
      expect((reps.count, reps.sec, reps.meters, reps.avgPaceSecPerKm, reps.avgHr), (2, 120, 250.0, 240.0, 150)); // only the rep with distance has a pace
      expect((reps.fastest!.startSec, reps.fastestNumber), (60, 2));
      expect((rec.sec, rec.avgPaceSecPerKm, rec.avgHr, rec.fastest, rec.fastestNumber), (60, null, null, null, null));
      expect(summarizeRun(Track(steps: steps)).totalsOf(StepKind.rep)!.avgHr, isNull); // no HR column at all
      expect(summarizeRun(Track(time: [0, 60])).totals, isEmpty); // a plain Run has no Steps
    });

    test('one row per Step in running order, with its label, average HR and the HR zone of that HR at the Max HR given', () {
      final steps = [m(StepKind.warmup, 0, 100, 250), m(StepKind.rep, 100, 200, 400), m(StepKind.recovery, 200, 260, 150), m(StepKind.rep, 260, 360, 420), m(StepKind.cooldown, 360, 400, 100)];
      // Max HR 200: zones are 100-119 Z1, 120-139 Z2, 140-159 Z3, 160-179 Z4, 180+ Z5.
      final track = Track(time: [0, 50, 120, 180, 230, 300, 340], hr: [110, 130, 178, 182, 139, 160, null], steps: steps);
      final r = summarizeRun(track, maxHr: 200).rows;
      expect([for (final s in r) (s.label, s.kind, s.sec, s.meters, s.avgHr, s.hrZone)], [
        ('Warm-up', StepKind.warmup, 100, 250.0, 120, 2),
        ('Rep 1', StepKind.rep, 100, 400.0, 180, 5),
        ('Recovery', StepKind.recovery, 60, 150.0, 139, 2),
        ('Rep 2', StepKind.rep, 100, 420.0, 160, 4), // the null reading is left out
        ('Cool-down', StepKind.cooldown, 40, 100.0, null, null), // no HR readings: no HR and no zone, not zone 1
      ]);
      expect(r[1].paceSecPerKm, 250); // 100 s over 0.4 km
      expect(summarizeRun(track).rows[1].hrZone, isNull); // no Max HR given: no zones
      expect(summarizeRun(Track(time: [0, 60])).rows, isEmpty);
    });

    group('Target pace', () {
      // 3 × (a 240 /km rep, a 400 /km recovery, a 200 /km rep, a recovery with no Target pace), after an open warm-up.
      final p = plan([
        warmup,
        PlanRepeat('x', 3, [
          const PlanStep('a', StepKind.rep, StepTarget.time(240), pace: 240),
          const PlanStep('c', StepKind.recovery, StepTarget.time(60), pace: 400),
          const PlanStep('b', StepKind.rep, StepTarget.time(30), pace: 200),
          const PlanStep('d', StepKind.recovery, StepTarget.time(60)),
        ]),
      ]);
      StepMark s(StepKind k, int sec, double meters) => StepMark(k, 0, sec, sec, meters);
      final steps = [
        s(StepKind.warmup, 600, 1500),
        s(StepKind.rep, 234, 1000), // 6 s/km fast
        s(StepKind.recovery, 420, 1000), // 20 slow
        s(StepKind.rep, 205, 1000), // 5 slow: the edge, on target
        s(StepKind.recovery, 60, 150),
        s(StepKind.rep, 1227, 5000), // 245.4 /km, shown as 4:05: on target
        s(StepKind.recovery, 400, 1000), // on its Target pace
        s(StepKind.rep, 411, 2000), // 205.5 /km, shown as 3:26: too slow
        s(StepKind.recovery, 60, 150),
        s(StepKind.rep, 240, 0), // no distance: no pace to judge
        s(StepKind.recovery, 385, 1000), // 15 fast
        s(StepKind.rep, 195, 1000), // 5 fast: the edge, on target
        s(StepKind.recovery, 60, 150),
        s(StepKind.rep, 200, 1000), // a 7th rep the plan does not have
        s(StepKind.cooldown, 300, 900),
      ];

      test("each Step gets its planned Step's Target pace, matched in order by kind, and how far off it was, judged at ±5 s/km", () {
        final r = summarizeRun(Track(steps: steps), plan: p).rows;
        expect([for (final x in r) (x.label, x.targetPaceSecPerKm, x.paceDiffSecPerKm, x.fit)], [
          ('Warm-up', null, null, null), // no Target pace: not judged
          ('Rep 1', 240, -6, TargetFit.tooFast),
          ('Recovery', 400, 20, TargetFit.tooSlow),
          ('Rep 2', 200, 5, TargetFit.onTarget),
          ('Recovery', null, null, null),
          ('Rep 3', 240, 5, TargetFit.onTarget),
          ('Recovery', 400, 0, TargetFit.onTarget),
          ('Rep 4', 200, 6, TargetFit.tooSlow),
          ('Recovery', null, null, null),
          ('Rep 5', 240, null, null), // a Target pace but no pace
          ('Recovery', 400, -15, TargetFit.tooFast),
          ('Rep 6', 200, -5, TargetFit.onTarget),
          ('Recovery', null, null, null),
          ('Rep 7', null, null, null), // after the plan
          ('Cool-down', null, null, null), // the plan has none
        ]);
      });

      test('on-target %: the share of reps with a Target pace and a pace that landed within it; recoveries do not count', () {
        expect(summarizeRun(Track(steps: steps), plan: p).onTargetPct, 60); // Reps 2, 3 and 6 of the 5 judged
        final noTargets = plan([PlanRepeat('x', 3, [rep(const StepTarget.time(240)), recovery(const StepTarget.time(60))])]);
        expect(summarizeRun(Track(steps: steps), plan: noTargets).onTargetPct, isNull); // nothing to judge
      });

      test('a free Interval run has no plan: no Target paces and no on-target %', () {
        final free = summarizeRun(Track(steps: steps));
        expect(free.rows.every((r) => r.targetPaceSecPerKm == null && r.paceDiffSecPerKm == null && r.fit == null), isTrue);
        expect(free.onTargetPct, isNull);
      });
    });

    test("rep spans: each rep's start and end on the track's distance axis in km, between points too; none without distance", () {
      final steps = [m(StepKind.warmup, 0, 50, 150), m(StepKind.rep, 50, 250, 900), m(StepKind.recovery, 250, 280, 90), m(StepKind.rep, 280, 300, 60)];
      final track = Track(time: [0, 100, 200, 300], distance: [0, 300, 900, 1200], steps: steps); // 3 m/s, then 6, then 3
      final spans = summarizeRun(track).repSpansKm;
      expect([for (final (a, b) in spans) ...[a, b]], pairwiseCompare([0.15, 1.05, 1.14, 1.2], (double x, double y) => (x - y).abs() < 1e-9, 'within 1e-9 of'));
      // 50 s in is 150 m and 250 s in 1050 m; the 2nd rep runs 280-300 s
      expect(summarizeRun(Track(time: [0, 100, 200, 300], steps: steps)).repSpansKm, isEmpty); // a treadmill run
      expect(summarizeRun(Track(time: [0, 100], distance: [0, 300])).repSpansKm, isEmpty); // no Steps
    });

    test('the 27 Nov run with the 5-Round plan applied: 10 rep spans, each as long as its rep', () {
      final p = plan([warmup, PlanRepeat('x', 5, [rep(const StepTarget.time(120)), recovery(const StepTarget.time(60)), rep(const StepTarget.time(30)), recovery(const StepTarget.time(180))])]);
      final run = nov27();
      final steps = applyPlan(run, p, 370);
      final spans = summarizeRun(Track(time: run.time, distance: run.distance, lat: run.lat, lon: run.lon, steps: steps)).repSpansKm;
      final reps = [for (final s in steps) if (s.kind == StepKind.rep) s];
      expect(spans.length, 10);
      for (final (i, r) in reps.indexed) {
        expect(spans[i].$2 - spans[i].$1, closeTo(r.meters / 1000, 0.001));
        if (i > 0) expect(spans[i].$1, greaterThan(spans[i - 1].$2)); // a recovery between every two reps
      }
    });

    test('bars: one per Step in running order, each starting where its Step starts and as long as it lasted, with its pace and kind', () {
      final steps = [m(StepKind.warmup, 0, 300, 900), m(StepKind.rep, 300, 420, 480), const StepMark(StepKind.recovery, 420, 520, 60, 150), m(StepKind.rep, 520, 580, 0)];
      final bars = summarizeRun(Track(time: [0, 350, 450], hr: [120, 170, 140], steps: steps)).bars;
      expect([for (final b in bars) (b.startSec, b.sec, b.paceSecPerKm?.round(), b.kind, b.label, b.avgHr)], [
        (0, 300, 333, StepKind.warmup, 'Warm-up', 120),
        (300, 120, 250, StepKind.rep, 'Rep 1', 170),
        (420, 100, 400, StepKind.recovery, 'Recovery', 140), // 40 s paused inside: the bar spans the clock, so the bars tile the run
        (520, 60, null, StepKind.rep, 'Rep 2', null), // no distance: no pace
      ]);
      expect(summarizeRun(Track(time: [0, 60])).bars, isEmpty); // a plain Run without Laps has no bars
    });

    test('bars of a Run with Laps: one per Lap, from the first point to each Lap mark and on to the end, with no kind', () {
      final track = Track(time: [10, 110, 210, 310], distance: [0, 300, 900, 1200], hr: [140, 150, 170, 160], laps: [110, 250]);
      final bars = summarizeRun(track).bars;
      expect([for (final b in bars) (b.startSec, b.sec, b.kind, b.label, b.avgHr)], [(10, 100, null, 'Lap 1', 140), (110, 140, null, 'Lap 2', 160), (250, 60, null, 'Lap 3', null)]);
      expect(bars[1].paceSecPerKm, closeTo(140 / 0.72, 0.01)); // 300 m to 1020 m
      final withSteps = Track(time: track.time, distance: track.distance, laps: track.laps, steps: [m(StepKind.rep, 10, 310, 1200)]);
      expect(summarizeRun(withSteps).bars.single.label, 'Rep 1'); // an Interval run's bars are its Steps
    });

    test("a bar's header: its label, pace and HR, leaving out what it has not", () {
      final bars = summarizeRun(Track(time: [0, 50, 150], hr: [172, 172, null], steps: [m(StepKind.rep, 0, 120, 434.8), m(StepKind.recovery, 120, 180, 0)])).bars;
      expect(bars[0].header, 'Rep 1 · 4:36 /km · 172 bpm');
      expect(bars[1].header, 'Recovery');
    });

    // Threshold 5:00 /km: Zone 1 from 6:27 /km, Zone 3 5:18-5:42, Zone 5 4:30-4:57, Zone 6 faster than 4:30.
    final zones = paceZonesAt([(cardioId: 'old', distanceM: 10000, seconds: 3000.0, startedAt: DateTime.utc(2026, 11, 1))], DateTime.utc(2026, 11, 27))!;

    test('with pace zones, each bar has the zone of its pace, and none without a pace or without zones', () {
      final steps = [m(StepKind.warmup, 0, 300, 900), m(StepKind.rep, 300, 420, 480), m(StepKind.recovery, 420, 520, 250), m(StepKind.rep, 520, 580, 0)];
      final track = Track(time: [0, 580], steps: steps);
      expect([for (final b in summarizeRun(track, paceZones: zones).bars) b.paceZone], [3, 6, 1, null]); // 5:33, 4:10, 6:40 /km, no distance
      expect([for (final b in summarizeRun(track).bars) b.paceZone], [null, null, null, null]);
      final laps = Track(time: [10, 110, 210, 310], distance: [0, 300, 900, 1200], laps: [110, 250]);
      expect([for (final b in summarizeRun(laps, paceZones: zones).bars) b.paceZone], [3, 6, 3]); // 5:33, 3:14, 5:33 /km
    });

    test("with pace zones, a bar's header adds its zone after its pace", () {
      final track = Track(time: [0, 50, 150], hr: [172, 172, null], steps: [m(StepKind.rep, 0, 120, 434.8), m(StepKind.recovery, 120, 180, 0)]);
      final bars = summarizeRun(track, paceZones: zones).bars;
      expect(bars[0].header, 'Rep 1 · 4:36 /km · Zone 5 · VO2 Max · 172 bpm');
      expect(bars[1].header, 'Recovery');
    });

    test('with pace zones, each km split has the zone of its pace; without, none', () {
      final s = summarizeRun(Track(time: [0, 333, 583], distance: [0, 1000, 2000]), paceZones: zones); // 5:33 then 4:10 /km
      expect([for (final k in s.splits) s.splitZone(k)], [3, 6]);
      final none = summarizeRun(Track(time: [0, 333, 583], distance: [0, 1000, 2000]));
      expect([for (final k in none.splits) none.splitZone(k)], [null, null]);
    });
  });

  group('Rounds', () {
    StepMark m(StepKind k, int start, int end, double meters) => StepMark(k, start, end, end - start, meters);
    const t60 = StepTarget.time(60), t100 = StepTarget.time(100);
    List<(int, int, int)> rounds(RunSummary s) => [for (final r in s.rounds) (r.number, r.first, r.last)];

    test("one Repeat: the Steps of each Round grouped as Round 1, 2…, each with its own totals; the warm-up and cool-down outside them", () {
      final p = plan([warmup, PlanRepeat('x', 2, [rep(t100), recovery(t60)]), const PlanStep('d', StepKind.cooldown, null)]);
      final steps = [
        m(StepKind.warmup, 0, 300, 800),
        m(StepKind.rep, 300, 400, 400), // 4:10 /km
        m(StepKind.recovery, 400, 460, 150),
        m(StepKind.rep, 460, 560, 380),
        m(StepKind.recovery, 560, 620, 140),
        m(StepKind.cooldown, 620, 900, 700),
      ];
      final track = Track(time: [0, 350, 430, 500, 600, 700], hr: [120, 170, 150, 176, 148, 130], steps: steps);
      final s = summarizeRun(track, plan: p);
      expect(rounds(s), [(1, 1, 2), (2, 3, 4)]); // rows 1-2 and 3-4; the warm-up (row 0) and cool-down (row 5) are in no Round
      final r2 = s.rounds[1];
      expect([for (final k in r2.totals) k.kind], [StepKind.rep, StepKind.recovery]);
      final reps = r2.totalsOf(StepKind.rep)!;
      expect((reps.count, reps.sec, reps.meters, reps.avgHr), (1, 100, 380.0, 176));
      expect(reps.avgPaceSecPerKm, closeTo(100 / 0.38, 0.01));
      expect((r2.sec, r2.meters), (160, 520.0)); // the whole Round
      expect(summarizeRun(track).rounds, isEmpty); // no plan given: flat
    });

    test('two Repeats with a Step between them: each Repeat numbers its own Rounds, and the Step between sits in none', () {
      final p = plan([
        PlanRepeat('a', 2, [rep(t100), recovery(t60)]),
        const PlanStep('j', StepKind.recovery, StepTarget.time(120)), // a longer recovery between the Repeats
        PlanRepeat('b', 2, [const PlanStep('s', StepKind.rep, StepTarget.time(30))]),
      ]);
      final steps = [
        m(StepKind.rep, 0, 100, 400), m(StepKind.recovery, 100, 160, 150), m(StepKind.rep, 160, 260, 400), m(StepKind.recovery, 260, 320, 150),
        m(StepKind.recovery, 320, 440, 300),
        m(StepKind.rep, 440, 470, 150), m(StepKind.rep, 470, 500, 150),
      ];
      final s = summarizeRun(Track(steps: steps), plan: p);
      expect(rounds(s), [(1, 0, 1), (2, 2, 3), (1, 5, 5), (2, 6, 6)]);
      expect([for (final r in s.rows) r.label], ['Rep 1', 'Recovery', 'Rep 2', 'Recovery', 'Recovery', 'Rep 3', 'Rep 4']); // rows stay in running order
    });

    test('a run that ended mid-Round shows that Round with only the Steps it ran', () {
      final p = plan([warmup, PlanRepeat('x', 3, [rep(t100), recovery(t60)])]);
      final steps = [m(StepKind.warmup, 0, 300, 800), m(StepKind.rep, 300, 400, 400), m(StepKind.recovery, 400, 460, 150), m(StepKind.rep, 460, 520, 250)];
      final s = summarizeRun(Track(steps: steps), plan: p);
      expect(rounds(s), [(1, 1, 2), (2, 3, 3)]); // Round 2 was cut short in its rep; Round 3 never ran
      expect(s.rounds[1].totals.map((t) => t.kind), [StepKind.rep]);
      expect(s.rows.length, 4); // every Step still shows
    });

    test('a Step the plan did not have is shown in no Round', () {
      final p = plan([warmup, PlanRepeat('x', 2, [rep(t100), recovery(t60)])]);
      final steps = [
        m(StepKind.warmup, 0, 300, 800),
        m(StepKind.rep, 300, 400, 400), m(StepKind.recovery, 400, 460, 150),
        m(StepKind.rep, 460, 560, 400), m(StepKind.recovery, 560, 620, 150),
        m(StepKind.cooldown, 620, 900, 700), // the plan has no cool-down: the recorder added one after it
      ];
      final s = summarizeRun(Track(steps: steps), plan: p);
      expect(rounds(s), [(1, 1, 2), (2, 3, 4)]);
      expect(s.rows.length, 6);
    });

    test('a free Interval run (no plan) is flat', () {
      final steps = [m(StepKind.warmup, 0, 300, 800), m(StepKind.rep, 300, 400, 400), m(StepKind.recovery, 400, 460, 150), m(StepKind.rep, 460, 560, 400)];
      final s = summarizeRun(Track(steps: steps));
      expect((s.rounds.length, s.rows.length), (0, 4));
    });

    test('the 27 Nov run with the 5-Round plan applied: Rounds 1 to 5 of 4 Steps after the warm-up', () {
      final p = plan([warmup, PlanRepeat('x', 5, [rep(const StepTarget.time(120)), recovery(t60), rep(const StepTarget.time(30)), recovery(const StepTarget.time(180))])]);
      final run = nov27();
      final steps = applyPlan(run, p, 370);
      final s = summarizeRun(Track(time: run.time, distance: run.distance, hr: run.hr, steps: steps), plan: p);
      expect(rounds(s), [(1, 1, 4), (2, 5, 8), (3, 9, 12), (4, 13, 16), (5, 17, 20)]);
      expect([for (final r in s.rounds) steps[r.first].startSec], [370, 760, 1150, 1540, 1930]); // 6:10, 12:40, 19:10, 25:40, 32:10
    });
  });

  group('splits and elevation', () {
    // A point every 10 s at 1 m/s for 2.5 km: altitude climbs 20 m over km 1, drops 10 m over km 2 and stays flat after.
    double altAt(double d) => d <= 1000 ? d / 50 : d <= 2000 ? 20 - (d - 1000) / 100 : 10;
    final hilly = Track(time: [for (var k = 0; k <= 250; k++) k * 10], distance: [for (var k = 0; k <= 250; k++) k * 10.0],
        altitude: [for (var k = 0; k <= 250; k++) altAt(k * 10.0)]);

    test('each km split has its elevation change, and the shorter last split keeps its own distance', () {
      final s = summarizeRun(hilly).splits;
      expect([for (final x in s) x.distanceM], [1000, 1000, 500]);
      expect(s[0].elevationM, closeTo(20, 0.5)); // smoothing rounds the top of the climb a little
      expect(s[1].elevationM, closeTo(-10, 0.5));
      expect(s[2].elevationM, closeTo(0, 0.5));
    });

    test('the run has its elevation gain, descent and min and max altitude', () {
      final e = summarizeRun(hilly).elevation!;
      expect(e.gain, closeTo(20, 0.5));
      expect(e.descent, closeTo(10, 0.5));
      expect(e.min, closeTo(0, 0.5));
      expect(e.max, closeTo(20, 0.5));
    });

    test('a run without altitude has no elevation and no elevation per split', () {
      final s = summarizeRun(Track(time: hilly.time, distance: hilly.distance));
      expect(s.elevation, isNull);
      expect([for (final x in s.splits) x.elevationM], [null, null, null]);
      expect(summarizeRun(Track(time: hilly.time, distance: hilly.distance, altitude: [for (final _ in hilly.time!) null])).elevation, isNull);
    });

    test('each split has a pace bar, longest for the fastest km, the shorter last split by its own pace', () {
      // km 1 at 5:00 /km, km 2 at 4:00 /km, then 500 m at 5:00 /km.
      final t = Track(time: [0, 300, 540, 690], distance: [0, 1000, 2000, 2500]);
      final s = summarizeRun(t);
      expect([for (final x in s.splits) s.splitBar(x)], [closeTo(0.8, 1e-9), 1.0, closeTo(0.8, 1e-9)]);
    });
  });

  group('grade-adjusted pace', () {
    // 1000 s at 3 m/s on a steady [grade] (rise over run).
    Track hill(double grade) {
      final t = steady(1000);
      return Track(time: t.time, distance: t.distance, altitude: [for (final d in t.distance!) 20 + d! * grade]);
    }

    test('a track whose altitude never changes (all zero, as some files write it) has none, as without altitude: it would only copy the pace', () {
      final zero = Track(time: steady(1000).time, distance: steady(1000).distance, altitude: [for (final _ in steady(1000).time!) 0]);
      for (final t in [zero, hill(0)]) {
        final s = summarizeRun(t);
        expect(s.gradeAdjustedPaceSecPerKm(300), isNull);
        expect(s.gapSeries, isEmpty);
      }
    });

    test('uphill it is faster than the pace and downhill slower, by Minetti\'s energy cost of the grade', () {
      // Minetti et al. 2002: 3.6 J/kg/m on the flat, 5.968 at +10%, 2.152 at -10%; 5:00 /km is worth 300 * 3.6 / cost.
      expect(summarizeRun(hill(0.1)).gradeAdjustedPaceSecPerKm(300), closeTo(181.0, 0.5));
      expect(summarizeRun(hill(-0.1)).gradeAdjustedPaceSecPerKm(300), closeTo(501.9, 0.5));
    });

    test('a track without altitude has none', () {
      expect(summarizeRun(steady(1000)).gradeAdjustedPaceSecPerKm(300), isNull);
      expect(gradeAdjustedPaceSeries(steady(1000)), isEmpty);
    });

    test('the pace chart series follows the pace on the flat and is faster where the track climbs', () {
      // Flat for 1500 m, then 10% up.
      final t = steady(1000);
      final climb = Track(time: t.time, distance: t.distance, altitude: [for (final d in t.distance!) d! <= 1500 ? 20 : 20 + (d - 1500) * 0.1]);
      final gap = gradeAdjustedPaceSeries(climb), pace = chartSeries(climb, RunMetric.pace);
      expect([for (final p in gap) p.$1], [for (final p in pace) p.$1]);
      final (flatKm, flatGap) = gap.firstWhere((p) => p.$1 >= 1.0);
      expect(flatGap, closeTo(333.3, 0.5), reason: 'at $flatKm km');
      expect(gap.firstWhere((p) => p.$1 >= 2.8).$2, closeTo(333.3 * 3.6 / 5.968, 0.5)); // the 100 m before it all at +10%
    });

    test('on the 27 Nov run, which starts and ends at about the same height, it is within 5 s/km of the pace', () {
      // Garmin showed 6:19 against a 6:22 pace for the same session on a partner's watch.
      final gap = summarizeRun(nov27()).gradeAdjustedPaceSecPerKm(377)!;
      expect(gap, closeTo(377, 5));
    });
  });

  group('time in pace zone', () {
    // Threshold 5:00 /km: Zone 1 from 6:27 /km, Zone 3 from 5:18 to 5:42, Zone 6 faster than 4:30.
    final zones = paceZonesAt([(cardioId: 'old', distanceM: 10000, seconds: 3000.0, startedAt: DateTime.utc(2026, 11, 1))], DateTime.utc(2026, 11, 27))!;

    test('each second running counts in the zone of its pace; a stop counts in none', () {
      // 600 s at 3 m/s (5:33 /km), 60 s stopped, 300 s at 4 m/s (4:10 /km), 300 s at 2 m/s (8:20 /km).
      final time = <int>[], dist = <double>[];
      var d = 0.0;
      for (var t = 0; t <= 1260; t++) {
        if (t > 0) d += t <= 600 ? 3 : t <= 660 ? 0 : t <= 960 ? 4 : 2;
        time.add(t);
        dist.add(d);
      }
      final s = summarizeRun(Track(time: time, distance: dist), paceZones: zones);
      expect(s.paceZones, same(zones));
      final secs = s.paceZoneSec!;
      expect(secs.length, 6);
      expect(secs[0], closeTo(300, 10));
      expect(secs[2], closeTo(600, 10));
      expect(secs[5], closeTo(300, 10));
      expect(secs[1] + secs[3] + secs[4], lessThan(20)); // only the seconds around a change of pace
      expect(secs.reduce((a, b) => a + b), closeTo(1200, 2));
    });

    test('the zones add up to Moving time: a slow moment too short to be a stop counts, as it does in Moving time', () {
      // 60 s at 3 m/s, 3 s at 0.2 m/s (under the 5 s auto-pause rule), 60 s at 3 m/s, 20 s standing (a stop), 60 s at 3 m/s.
      final d = <double>[0];
      for (final v in [for (var k = 0; k < 60; k++) 3.0, 0.2, 0.2, 0.2, for (var k = 0; k < 60; k++) 3.0, for (var k = 0; k < 20; k++) 0.0, for (var k = 0; k < 60; k++) 3.0]) {
        d.add(d.last + v);
      }
      final t = Track(time: [for (var k = 0; k < d.length; k++) k], distance: d);
      expect(autoPauseMovingSec(t), 183);
      expect(summarizeRun(t, paceZones: zones).paceZoneSec!.reduce((a, b) => a + b), 183);
    });

    test('no zones, or no distance to pace by, and there is no time in zone', () {
      expect(summarizeRun(steady(600)).paceZoneSec, isNull);
      expect(summarizeRun(steady(600)).paceZones, isNull);
      expect(summarizeRun(Track(time: [0, 60, 120]), paceZones: zones).paceZoneSec, isNull);
    });
  });

  group('Walking time', () {
    /// A point every second, moving at each of [mps] meters per second for one second.
    Track moving(List<double> mps) {
      final d = <double>[0];
      for (final v in mps) {
        d.add(d.last + v);
      }
      return Track(time: [for (var t = 0; t < d.length; t++) t], distance: d);
    }

    List<double> secs(int n, double mps) => [for (var k = 0; k < n; k++) mps];

    test('time moving slower than the walking speed counts; running does not', () {
      // 60 s running at 3 m/s (10.8 km/h), 40 s walking at 1.4 m/s (5 km/h), 30 s running.
      expect(summarizeRun(moving([...secs(60, 3), ...secs(40, 1.4), ...secs(30, 3)])).walkingSec, 40);
    });

    test('a stop that auto-pause removes from Moving time is not walking', () {
      // 30 s walking, standing still 20 s at a crossing, 30 s walking, then running.
      expect(summarizeRun(moving([...secs(30, 1.4), ...secs(20, 0), ...secs(30, 1.4), ...secs(60, 3)])).walkingSec, 60);
    });

    test('a slow moment too short to be a stop is walking', () {
      // 3 s standing is under the 5 s auto-pause rule, so it stays in Moving time, and it is slower than walking speed.
      expect(summarizeRun(moving([...secs(30, 3), ...secs(3, 0), ...secs(30, 3)])).walkingSec, 3);
    });

    test('a run without time and distance has no Walking time', () {
      expect(summarizeRun(Track(time: [0, 10, 20])).walkingSec, isNull);
    });

    test("Daniel's 27 Nov run", () {
      expect(summarizeRun(nov27()).walkingSec, 546);
    });
  });
}
