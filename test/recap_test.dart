import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/db.dart';
import 'package:timburr/data/recap.dart';
import 'package:timburr/data/stats.dart';

var _n = 0;

CardioData run(DateTime at, double? km, {String? route, String type = 'run'}) => CardioData(
    id: 'r${_n++}', createdAt: at, updatedAt: at, dirty: 0, editedFields: const [], type: type, startedAt: at, distanceKm: km, durationSec: 1800, route: route);

Workout gym(DateTime at) => Workout(id: 'w${_n++}', createdAt: at, updatedAt: at, dirty: 0, startedAt: at, finishedAt: at.add(const Duration(hours: 1)));

/// One done set of [kg] x 1 per workout, so its e1RM is its weight.
LoggedSet lift(Workout w, String exercise, double kg, {int reps = 1}) => (
      workout: w,
      exerciseId: exercise,
      set: WorkoutSet(
          isDrop: false, id: 's${_n++}', createdAt: w.startedAt, updatedAt: w.startedAt, dirty: 0, workoutExerciseId: 'we', setNumber: 1, weightKg: kg, reps: reps, done: true),
    );

YearRecap? recap({List<CardioData> runs = const [], List<LoggedSet> rows = const [], List<Workout>? workouts, int year = 2026, DateTime? now}) => yearRecap(year,
    workouts: workouts ?? {for (final r in rows) r.workout}.toList(), rows: rows, cardio: runs, loadType: (_) => 'weighted', now: now ?? DateTime(2026, 12, 26));

void main() {
  test('Home shows this year in December, last year in January, nothing otherwise', () {
    expect(recapYear(DateTime(2026, 11, 30, 23, 59)), null);
    expect(recapYear(DateTime(2026, 12, 1)), 2026);
    expect(recapYear(DateTime(2027, 1, 31, 23, 59)), 2026);
    expect(recapYear(DateTime(2027, 2, 1)), null);
  });

  test('nothing logged in the year is no recap', () {
    expect(recap(), null);
    expect(recap(runs: [run(DateTime(2025, 5, 1), 5)]), null);
  });

  test('Runs: only this year counts, last year is kept apart, 31 December is still in', () {
    final r = recap(runs: [
      run(DateTime(2025, 12, 31, 23, 50), 4),
      run(DateTime(2026, 1, 1, 0, 5), 5, route: '32,34;32.1,34.1'),
      run(DateTime(2026, 12, 31, 23, 50), 6),
      run(DateTime(2026, 6, 1, 12), 50, type: 'walk'),
      run(DateTime(2027, 1, 1), 7),
    ])!;
    expect((r.runs.km, r.runs.count), (11.0, 2));
    expect((r.lastYear.km, r.lastYear.count), (4.0, 1));
    expect(r.routes, [
      [(32.0, 34.0), (32.1, 34.1)]
    ]);
    expect(r.activeDays, 2);
  });

  test('longest Run, and whether any earlier year matched it', () {
    final runs = [run(DateTime(2026, 2, 1), 7.5), run(DateTime(2026, 3, 1), 5), run(DateTime(2026, 4, 1), null)];
    expect((recap(runs: runs)!.longest!.distanceKm, recap(runs: runs)!.longestEver), (7.5, true));
    expect(recap(runs: [...runs, run(DateTime(2024, 1, 1), 10)])!.longestEver, false);
    expect(recap(runs: [...runs, run(DateTime(2027, 1, 1), 10)])!.longestEver, true);
    expect(recap(runs: [run(DateTime(2026, 4, 1), null)])!.longest, null);
  });

  test('quietest month: full months only, from the first Run on', () {
    final old = run(DateTime(2025, 3, 1), 3);
    final runs = [old, for (var m = 1; m <= 11; m++) run(DateTime(2026, m, 5), m == 8 ? 2 : 10)];
    expect(recap(runs: runs)!.quietest, (month: 8, km: 2.0)); // December, still running, has 0 km
    expect(recap(runs: runs, now: DateTime(2027, 1, 5))!.quietest, (month: 12, km: 0.0));
    expect(recap(runs: [run(DateTime(2026, 9, 5), 10), run(DateTime(2026, 11, 5), 4)])!.quietest, (month: 10, km: 0.0)); // not the months before September
    expect(recap(runs: [run(DateTime(2026, 12, 5), 10)])!.quietest, null);
  });

  test('runner type follows the usual start hour', () {
    List<CardioData> at(List<int> hours) => [for (final (i, h) in hours.indexed) run(DateTime(2026, 5, i + 1, h), 5)];
    expect(recap(runs: at([18, 19, 0, 7]))!.runner, RunnerType.night);
    expect(recap(runs: at([4, 9, 10]))!.runner, RunnerType.earlyBird);
    expect(recap(runs: at([10, 17, 18]))!.runner, RunnerType.daylight);
    expect(recap(runs: at([18, 18, 7]))!.runHours[18], 2);
    expect(recap(rows: [lift(gym(DateTime(2026, 5, 1)), 'a', 50)])!.runner, null);
  });

  test("a year's first session is a PR when it beats an earlier year, not a fresh baseline", () {
    final r = recap(rows: [lift(gym(DateTime(2025, 5, 1)), 'squat', 100), lift(gym(DateTime(2026, 1, 5)), 'squat', 110), lift(gym(DateTime(2026, 2, 5)), 'squat', 105)])!;
    expect(r.prs, 1);
    expect(r.biggestGain, (exerciseId: 'squat', from: 100.0, to: 110.0));
    expect(r.biggestGain!.percent, 10);
  });

  test('biggest gain is relative, from the first session when the exercise is new; later years stay out', () {
    final r = recap(rows: [
      lift(gym(DateTime(2026, 5, 1)), 'squat', 100),
      lift(gym(DateTime(2026, 5, 1)), 'curl', 10),
      lift(gym(DateTime(2026, 6, 1)), 'squat', 120),
      lift(gym(DateTime(2026, 6, 1)), 'curl', 15),
      lift(gym(DateTime(2027, 6, 1)), 'squat', 300),
    ])!;
    expect(r.prs, 2);
    expect(r.biggestGain, (exerciseId: 'curl', from: 10.0, to: 15.0));
    expect(recap(rows: [lift(gym(DateTime(2026, 5, 1)), 'squat', 100)])!.biggestGain, null);
  });

  test('volume of the year, and since when the gym log runs', () {
    final a = lift(gym(DateTime(2026, 10, 5)), 'squat', 100, reps: 10), b = lift(gym(DateTime(2027, 1, 5)), 'squat', 100, reps: 10);
    expect((recap(rows: [a, b])!.volume, recap(rows: [a, b])!.workouts), (1000.0, 1));
    expect(recap(rows: [a, b])!.gymSince, DateTime(2026, 10, 5));
    expect(recap(rows: [a, b], year: 2027)!.gymSince, null);
    expect(recap(rows: [lift(gym(DateTime(2026, 1, 20)), 'squat', 100)])!.gymSince, null);
  });

  test('load stages by yearly volume', () {
    expect([for (final kg in [0.0, 99999.0, 100000.0, 999999.0, 1000000.0]) LoadStage.of(kg)], [LoadStage.log, LoadStage.log, LoadStage.beam, LoadStage.beam, LoadStage.pillars]);
    expect((LoadStage.beam.next, LoadStage.pillars.next), (LoadStage.pillars, null));
  });
}
