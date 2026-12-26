import 'db.dart';
import 'records.dart';
import 'running.dart';
import 'stats.dart';

/// When most of the year's Runs start: before 10:00, before 18:00, or later (until 04:00).
enum RunnerType {
  earlyBird,
  daylight,
  night;

  static RunnerType at(int hour) => switch (hour) {
        >= 4 && < 10 => earlyBird,
        >= 10 && < 18 => daylight,
        _ => night,
      };
}

/// What the year's lifted volume earns: the log every year starts with, then heavier loads from [fromKg].
enum LoadStage {
  log(0),
  beam(100000),
  pillars(1000000);

  const LoadStage(this.fromKg);

  final double fromKg;

  static LoadStage of(double kg) => values.lastWhere((s) => kg >= s.fromKg);

  /// The stage after this one, or null at the last.
  LoadStage? get next => index + 1 < values.length ? values[index + 1] : null;
}

/// How far one exercise's main metric (see [setMetrics]) moved in the year.
typedef Gain = ({String exerciseId, double from, double to});

extension GainPercent on Gain {
  int get percent => ((to / from - 1) * 100).round();
}

/// Everything the Year recap tells about one calendar year.
typedef YearRecap = ({
  int year,
  RunTotals runs,
  RunTotals lastYear,

  /// The year's drawable routes as (lat, lon) points.
  List<List<(double, double)>> routes,
  CardioData? longest,

  /// No Run of any earlier year was as long as [longest].
  bool longestEver,

  /// The full month with the fewest km, when there were Runs before it. The month still running doesn't count.
  ({int month, double km})? quietest,

  /// Runs started per hour of the day, 24 entries.
  List<int> runHours,
  RunnerType? runner,
  int workouts,
  double volume,

  /// The first Workout ever, when it was in this year after January: gym numbers then cover part of the year.
  DateTime? gymSince,
  int prs,
  Gain? biggestGain,
  int activeDays,
  int bestStreak,
});

/// The year the recap on Home is about: this one in December, the last one in January, otherwise none.
int? recapYear(DateTime now) => switch (now.month) {
      12 => now.year,
      1 => now.year - 1,
      _ => null,
    };

/// The recap of [year] from the full history: PRs are judged against every earlier year. Null when nothing was logged in [year].
/// [workouts] are finished ones, [rows] their sets with the oldest workout first, [loadType] gives an exercise's load type.
YearRecap? yearRecap(
  int year, {
  required List<Workout> workouts,
  required List<LoggedSet> rows,
  required Iterable<CardioData> cardio,
  required String Function(String exerciseId) loadType,
  required DateTime now,
}) {
  bool inYear(DateTime d) => d.toLocal().year == year;
  final allRuns = runsOf(cardio), runs = [for (final r in allRuns) if (inYear(r.startedAt)) r];
  final gym = [for (final w in workouts) if (inYear(w.startedAt)) w];
  if (runs.isEmpty && gym.isEmpty) return null;

  CardioData? longest;
  for (final r in runs) {
    if ((r.distanceKm ?? 0) > (longest?.distanceKm ?? 0)) longest = r;
  }
  final hours = List.filled(24, 0);
  for (final r in runs) {
    hours[r.startedAt.toLocal().hour]++;
  }
  final types = {for (final t in RunnerType.values) t: 0};
  for (final (h, n) in hours.indexed) {
    types[RunnerType.at(h)] = types[RunnerType.at(h)]! + n;
  }
  final starts = [for (final w in workouts) w.startedAt.toLocal()]..sort();
  final sessions = sessionsByExercise(rows);
  final prs = [for (final p in prEvents(sessions, loadType)) if (inYear(p.workout.startedAt)) p];
  final days = [for (final r in runs) r.startedAt, for (final w in gym) w.startedAt];

  return (
    year: year,
    runs: totalsBetween(runs, DateTime(year), DateTime(year + 1)),
    lastYear: totalsBetween(allRuns, DateTime(year - 1), DateTime(year)),
    routes: heatmapRoutes(runs),
    longest: longest,
    longestEver: longest != null && !allRuns.any((r) => r.startedAt.toLocal().year < year && (r.distanceKm ?? 0) >= longest!.distanceKm!),
    quietest: _quietest(allRuns, year, now),
    runHours: hours,
    runner: runs.isEmpty ? null : types.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    workouts: gym.length,
    volume: sessionVolume([for (final r in rows) if (inYear(r.workout.startedAt)) r.set]),
    gymSince: starts.isNotEmpty && starts.first.year == year && starts.first.month > 1 ? starts.first : null,
    prs: prs.length,
    biggestGain: _biggestGain(sessions, loadType, {for (final p in prs) p.exerciseId}, year),
    activeDays: dayCounts(days).length,
    bestStreak: weekStreaks(days, now).longest,
  );
}

({int month, double km})? _quietest(List<CardioData> runs, int year, DateTime now) {
  if (runs.isEmpty) return null;
  final first = runs.map((r) => r.startedAt.toLocal()).reduce((a, b) => a.isBefore(b) ? a : b);
  ({int month, double km})? out;
  for (var m = 1; m <= 12; m++) {
    final from = DateTime(year, m), to = DateTime(year, m + 1);
    if (to.isAfter(now)) break;
    if (!first.isBefore(from)) continue; // Runs weren't logged from its start
    final km = totalsBetween(runs, from, to).km;
    if (out == null || km < out.km) out = (month: m, km: km);
  }
  return out;
}

/// The largest relative gain among the exercises [ids]: from the best before [year], or else the year's first session, to the year's best.
Gain? _biggestGain(Map<String, List<(Workout, List<WorkoutSet>)>> sessions, String Function(String) loadType, Set<String> ids, int year) {
  Gain? out;
  for (final id in ids) {
    double? before, first, best;
    for (final (w, sets) in sessions[id]!) {
      final v = bestMain(loadType(id), sets), y = w.startedAt.toLocal().year;
      if (v == null || y > year) continue;
      if (y < year) {
        if (before == null || v > before) before = v;
      } else {
        first ??= v;
        if (best == null || v > best) best = v;
      }
    }
    final from = before ?? first;
    if (from == null || best == null || from <= 0) continue;
    if (out == null || best / from > out.to / out.from) out = (exerciseId: id, from: from, to: best);
  }
  return out;
}
