import 'dart:math';

import 'intervals.dart';
import 'track.dart';

/// One kilometer of a Run (the last may be shorter): how long it took, the average heart rate over it and its elevation change.
class KmSplit {
  KmSplit(this.index, this.distanceM, this.seconds, this.avgHr, {this.elevationM});
  final int index; // 1 for the first km
  final double distanceM;
  final double seconds;
  final int? avgHr;

  /// Smoothed altitude at the split's end minus at its start; null when the track has no altitude.
  final double? elevationM;

  double get paceSecPerKm => seconds / (distanceM / 1000);
}

/// A final stretch shorter than this is dropped instead of shown as a split (its pace would be noise).
const minLastSplitM = 100.0;

/// Indices of [t] that have both time and distance, with distances that never go backwards.
List<int> timedIndices(Track t) {
  final time = t.time, dist = t.distance;
  if (time == null || dist == null) return const [];
  final idx = <int>[];
  for (var i = 0; i < time.length && i < dist.length; i++) {
    if (time[i] == null || dist[i] == null) continue;
    if (idx.isNotEmpty && dist[i]! < dist[idx.last]!) continue; // a GPS jump backwards
    idx.add(i);
  }
  return idx;
}

/// Splits of [t] per km. Needs time and distance; no splits without them. Km marks are interpolated between the two points around them.
List<KmSplit> splitsPerKm(Track track) {
  final t = withGpsDistance(track);
  final idx = timedIndices(t);
  if (idx.length < 2) return const [];
  final time = t.time!, dist = t.distance!;
  final alt = altitudeProfile(t);
  double? elev(double from, double to) => alt == null ? null : alt.at(to) - alt.at(from);
  final splits = <KmSplit>[];
  var d0 = dist[idx.first]!, t0 = time[idx.first]!.toDouble(); // where the current split began
  var hrs = <int>[];
  void addHr(int i) {
    final v = t.hr != null && i < t.hr!.length ? t.hr![i] : null;
    if (v != null) hrs.add(v);
  }

  int? avg() => hrs.isEmpty ? null : (hrs.reduce((a, b) => a + b) / hrs.length).round();
  addHr(idx.first);
  for (var k = 1; k < idx.length; k++) {
    final i = idx[k], p = idx[k - 1];
    final di = dist[i]!, ti = time[i]!.toDouble(), dp = dist[p]!, tp = time[p]!.toDouble();
    while (di >= d0 + 1000 && di > dp) {
      final mark = d0 + 1000;
      final tm = tp + (ti - tp) * (mark - dp) / (di - dp);
      splits.add(KmSplit(splits.length + 1, 1000, tm - t0, avg(), elevationM: elev(d0, mark)));
      d0 = mark;
      t0 = tm;
      hrs = [];
    }
    addHr(i);
  }
  final last = idx.last;
  final rest = dist[last]! - d0;
  if (rest >= minLastSplitM && time[last]! > t0) splits.add(KmSplit(splits.length + 1, rest, time[last]! - t0, avg(), elevationM: elev(d0, dist[last]!)));
  return splits;
}

/// Altitudes averaged over [window] neighbours (gaps skipped), which takes the GPS and barometer jitter out before climbs are added up.
List<double> smoothAltitude(List<double?> altitude, {int window = 5}) {
  final a = [for (final v in altitude) ?v];
  return [
    for (var i = 0; i < a.length; i++)
      () {
        final lo = (i - window ~/ 2).clamp(0, a.length - 1), hi = (i + window ~/ 2).clamp(0, a.length - 1);
        return a.sublist(lo, hi + 1).reduce((x, y) => x + y) / (hi - lo + 1);
      }(),
  ];
}

/// The smoothed altitude along a track by distance ([chartSeries]' elevation), built by [altitudeProfile].
class AltitudeProfile {
  AltitudeProfile._(this._d, this._a);

  final List<double> _d, _a; // meters, ascending; smoothed altitude at each
  var _j = 0; // where the last lookup stopped: a sweep along the track carries on from there

  double get startM => _d.first;
  double get endM => _d.last;

  /// Whether the altitude ever changes: a file with altitude all zero (or all one value) has none worth reading a grade from.
  bool get varies => _a.any((v) => v != _a.first);

  /// The altitude [m] meters along, interpolated between the points around it; the first or last altitude outside them.
  double at(double m) {
    if (m <= _d.first) return _a.first;
    if (m >= _d.last) return _a.last;
    while (_j > 0 && _d[_j] > m) {
      _j--;
    }
    while (_d[_j + 1] < m) {
      _j++;
    }
    final span = _d[_j + 1] - _d[_j];
    return span <= 0 ? _a[_j + 1] : _a[_j] + (_a[_j + 1] - _a[_j]) * (m - _d[_j]) / span;
  }
}

/// [t]'s [AltitudeProfile]; null when it has no altitude with distance.
AltitudeProfile? altitudeProfile(Track t) {
  final pts = chartSeries(t, RunMetric.elevation, maxPoints: 1 << 30); // (km, smoothed altitude)
  return pts.isEmpty ? null : AltitudeProfile._([for (final p in pts) p.$1 * 1000], [for (final p in pts) p.$2]);
}

/// The terrain of a Run over its smoothed altitude: total climb and drop in meters (0.1 m precision), and the lowest and highest altitude.
class Elevation {
  const Elevation({required this.gain, required this.descent, required this.min, required this.max});
  final double gain, descent, min, max;
}

/// The [Elevation] of [t]; null with fewer than two altitudes.
Elevation? elevationOf(Track t) {
  final alt = t.altitude;
  if (alt == null) return null;
  final s = smoothAltitude(alt);
  if (s.length < 2) return null;
  var gain = 0.0, descent = 0.0;
  for (var i = 1; i < s.length; i++) {
    if (s[i] > s[i - 1]) gain += s[i] - s[i - 1];
    if (s[i] < s[i - 1]) descent += s[i - 1] - s[i];
  }
  double r(double v) => double.parse(v.toStringAsFixed(1));
  return Elevation(gain: r(gain), descent: r(descent), min: s.reduce(min), max: s.reduce(max));
}

/// Total climb in meters over the smoothed altitude, 0.1 m precision; null without altitude.
double? elevationGain(Track t) => elevationOf(t)?.gain;

/// Below this speed, for [autoPauseSec] or longer, the runner counts as stopped.
const autoPauseSpeed = 0.5; // m/s
const autoPauseSec = 5;

/// One stretch between two timed points of a track: when it starts and how many seconds it lasts, its speed in m/s, and whether it is part of a
/// stop. Stopped: part of a stretch slower than [autoPauseSpeed] that lasted [autoPauseSec] or more, the auto-pause rule.
typedef Stretch = ({int startSec, int sec, double speed, bool stopped});

/// Each [Stretch] of [track], in order: the one pass Moving time, Walking time and time in pace zone are all judged by. Null when the track has
/// no time and distance to judge by.
List<Stretch>? stretchesOf(Track track) {
  final t = withGpsDistance(track);
  final idx = timedIndices(t);
  if (idx.length < 2) return null;
  final time = t.time!, dist = t.distance!;
  final out = <Stretch>[];
  var slowFrom = 0, slow = 0;
  void endSlow() {
    if (slow >= autoPauseSec) {
      for (var k = slowFrom; k < out.length; k++) {
        out[k] = (startSec: out[k].startSec, sec: out[k].sec, speed: out[k].speed, stopped: true);
      }
    }
    slow = 0;
  }
  for (var k = 1; k < idx.length; k++) {
    final a = time[idx[k - 1]]!, dt = time[idx[k]]! - a;
    if (dt <= 0) continue;
    final speed = (dist[idx[k]]! - dist[idx[k - 1]]!) / dt;
    if (speed < autoPauseSpeed) {
      if (slow == 0) slowFrom = out.length;
      slow += dt;
    } else {
      endSlow();
    }
    out.add((startSec: a, sec: dt, speed: speed, stopped: false));
  }
  endSlow();
  return out;
}

/// Moving time in seconds: the track's duration minus every stretch slower than [autoPauseSpeed] that lasted [autoPauseSec] or more.
/// Null when the track has no time and distance to judge by.
int? autoPauseMovingSec(Track track) => stretchesOf(track)?.fold<int>(0, (n, s) => n + (s.stopped ? 0 : s.sec));

/// Below this speed a Run counts as walking: about 7 km/h, a GPS approximation (Garmin tells walking by its accelerometer).
const walkingSpeed = 7 / 3.6; // m/s

/// Walking time in seconds: Moving time spent slower than [walkingSpeed], each stretch between two points judged by its own speed. Stops the
/// auto-pause rule removes from Moving time are not walking. Null when the track has no time and distance to judge by.
int? walkingSec(Track track) => stretchesOf(track)?.fold<int>(0, (n, s) => n + (!s.stopped && s.speed < walkingSpeed ? s.sec : 0));

enum RunMetric { pace, hr, elevation }

/// (km, value) points for the Run page chart: pace as sec/km over the last 100 m (stops left out), heart rate, or smoothed altitude. At most [maxPoints].
List<(double, double)> chartSeries(Track track, RunMetric metric, {int maxPoints = 300}) {
  final t = withGpsDistance(track);
  final dist = t.distance;
  if (dist == null) return const [];
  final out = <(double, double)>[];
  switch (metric) {
    case RunMetric.pace:
      // Only points where the distance moved: files that update it every few seconds (some once a minute) would otherwise saw-tooth
      // between updates. A window spanning a real stop is slower than 20 min/km and left out below, so the line resumes 100 m after it.
      final time = t.time!;
      final idx = <int>[];
      for (final i in timedIndices(t)) {
        if (idx.isEmpty || dist[i]! > dist[idx.last]!) idx.add(i);
      }
      var j = 0;
      for (var k = 0; k < idx.length; k++) {
        while (j + 1 < k && dist[idx[k]]! - dist[idx[j + 1]]! >= 100) {
          j++;
        }
        final dd = dist[idx[k]]! - dist[idx[j]]!, dt = time[idx[k]]! - time[idx[j]]!;
        if (dd >= 100 && dt > 0 && dt / (dd / 1000) <= 1200) out.add((dist[idx[k]]! / 1000, dt / (dd / 1000))); // slower than 20 min/km is a stop, not a pace
      }
    case RunMetric.hr:
      final hr = t.hr;
      if (hr == null) return const [];
      for (var i = 0; i < hr.length && i < dist.length; i++) {
        if (hr[i] != null && dist[i] != null) out.add((dist[i]! / 1000, hr[i]!.toDouble()));
      }
    case RunMetric.elevation:
      final alt = t.altitude;
      if (alt == null) return const [];
      final idx = [for (var i = 0; i < alt.length && i < dist.length; i++) if (alt[i] != null && dist[i] != null) i];
      final s = smoothAltitude(alt);
      for (var k = 0; k < idx.length && k < s.length; k++) {
        out.add((dist[idx[k]]! / 1000, s[k]));
      }
  }
  if (out.length <= maxPoints) return out;
  final step = out.length / maxPoints;
  return [for (var k = 0; k < maxPoints; k++) out[(k * step).floor()]];
}

/// "Morning run", "Lunch run", "Afternoon run", "Evening run" or "Night run" by the hour of [start] (local time):
/// 5-10 Morning, 11-13 Lunch, 14-17 Afternoon, 18-21 Evening, 22-4 Night. An Interval run says "interval run".
String runTitle(DateTime start, {bool interval = false}) {
  final h = start.hour;
  final part = h >= 5 && h < 11 ? 'Morning' : h >= 11 && h < 14 ? 'Lunch' : h >= 14 && h < 18 ? 'Afternoon' : h >= 18 && h < 22 ? 'Evening' : 'Night';
  return '$part ${interval ? 'interval run' : 'run'}';
}

/// One lap of a Run: the stretch between two Lap presses (the first starts at the start, the last runs to the end of the track).
class Lap {
  Lap(this.index, this.durationSec, this.distanceM, {required this.startSec});
  final int index; // 1 for the first
  final int startSec, durationSec; // startSec: seconds from the start, as the track counts them
  final double? distanceM; // null when the track has no distance

  double? get paceSecPerKm => distanceM == null || distanceM! < 10 ? null : durationSec / (distanceM! / 1000);
}

/// The laps of [track], empty when it has no Lap marks or no time and distance to measure them with.
List<Lap> lapsOf(Track track) {
  final marks = track.laps;
  if (marks == null || marks.isEmpty) return const [];
  if (track.distance == null) return _timeOnlyLaps(track, marks);
  final t = withGpsDistance(track);
  final idx = timedIndices(t);
  if (idx.length < 2) return const [];
  final time = t.time!;
  double distAt(num sec) => distAtSec(t, idx, sec);

  final bounds = [time[idx.first]!, ...marks, time[idx.last]!];
  return [
    for (var k = 0; k + 1 < bounds.length; k++)
      if (bounds[k + 1] > bounds[k]) Lap(k + 1, bounds[k + 1] - bounds[k], distAt(bounds[k + 1]) - distAt(bounds[k]), startSec: bounds[k]),
  ];
}

/// The distance in meters on [t] [sec] seconds in, interpolated between the two [idx] points (from [timedIndices]) around it; the first or last
/// point's distance outside them.
double distAtSec(Track t, List<int> idx, num sec) {
  final time = t.time!, dist = t.distance!;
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

/// Laps of a track that has times but no distance: their durations only.
List<Lap> _timeOnlyLaps(Track track, List<int> marks) {
  final time = track.time?.whereType<int>().toList() ?? const <int>[];
  if (time.length < 2) return const [];
  final bounds = [time.first, ...marks, time.last];
  return [
    for (var k = 0; k + 1 < bounds.length; k++)
      if (bounds[k + 1] > bounds[k]) Lap(k + 1, bounds[k + 1] - bounds[k], null, startSec: bounds[k]),
  ];
}

/// The average heart rate over an Interval run's step [s], from the track's readings inside it; null without readings.
int? stepAvgHr(Track t, StepMark s) => stepsAvgHr(t, [s]);

/// The average heart rate over [steps] together, from every reading of [t] inside one of them (from its start, before its end); null without
/// readings.
int? stepsAvgHr(Track t, List<StepMark> steps) {
  final time = t.time, hr = t.hr;
  if (time == null || hr == null) return null;
  var sum = 0, n = 0;
  for (var i = 0; i < time.length && i < hr.length; i++) {
    final at = time[i], bpm = hr[i];
    if (at == null || bpm == null || !steps.any((s) => at >= s.startSec && at < s.endSec)) continue;
    sum += bpm;
    n++;
  }
  return n == 0 ? null : (sum / n).round();
}
