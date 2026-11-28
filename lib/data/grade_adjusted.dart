/// Grade-adjusted pace: the pace a Run would have had on the flat for the same effort, from the grade of its smoothed altitude. Pure code.
library;

import 'run_analysis.dart';
import 'track.dart';

/// The energy cost of running at [grade] (rise over run, -0.45 to 0.45; steeper is taken as the nearest end), in J per kg per meter:
/// Minetti AE, Moia C, Roi GS, Susta D, Ferretti G. "Energy cost of walking and running at extreme uphill and downhill slopes."
/// J Appl Physiol 93(3):1039-1046, 2002, the fit for running: Cr = 155.4i⁵ - 30.4i⁴ - 43.3i³ + 46.3i² + 19.5i + 3.6.
double minettiCost(double grade) {
  final i = grade.clamp(-0.45, 0.45);
  return ((((155.4 * i - 30.4) * i - 43.3) * i + 46.3) * i + 19.5) * i + 3.6;
}

/// The grade at a point is the climb of the smoothed altitude over this many meters around it: the altitude moves by a meter or two from point to
/// point, which over a few meters would read as a cliff.
const gradeWindowM = 50.0;

/// The distance grid the grade is read on, in meters.
const _stepM = 10.0;

/// The flat-equivalent distance along a track: [at] gives, for a distance in meters, the meters of flat running it is worth from the start
/// (each meter weighted by the energy cost of its grade over the flat cost). Built by [flatEquivalent].
class FlatEquivalent {
  FlatEquivalent._(this._cum, this.lengthM);

  final List<double> _cum; // flat-equivalent meters at every _stepM
  final double lengthM;

  double at(double m) {
    final x = (m / _stepM).clamp(0.0, _cum.length - 1.0);
    final k = x.floor();
    return k + 1 >= _cum.length ? _cum.last : _cum[k] + (_cum[k + 1] - _cum[k]) * (x - k);
  }

  /// What one meter between [from] and [to] is worth on the flat: above 1 uphill, below 1 downhill.
  double ratio(double from, double to) => to <= from ? 1 : (at(to) - at(from)) / (to - from);
}

/// [track]'s [FlatEquivalent] over its smoothed altitude; null when it has fewer than two altitudes with distance.
FlatEquivalent? flatEquivalent(Track track) {
  final pts = chartSeries(track, RunMetric.elevation, maxPoints: 1 << 30); // (km, smoothed altitude), by distance
  if (pts.length < 2) return null;
  final d = [for (final p in pts) p.$1 * 1000], a = [for (final p in pts) p.$2];
  final start = d.first, end = d.last;
  if (end <= start) return null;
  var j = 0;
  double altAt(double m) {
    // m only grows within one sweep, so the search carries on from where it stopped.
    if (m <= d[0]) return a[0];
    if (m >= d.last) return a.last;
    while (j > 0 && d[j] > m) {
      j--;
    }
    while (d[j + 1] < m) {
      j++;
    }
    final span = d[j + 1] - d[j];
    return span <= 0 ? a[j + 1] : a[j] + (a[j + 1] - a[j]) * (m - d[j]) / span;
  }

  final n = (end / _stepM).ceil();
  final alt = [for (var k = 0; k <= n; k++) altAt(k * _stepM)];
  double grade(double m) {
    final lo = (m - gradeWindowM / 2).clamp(start, end), hi = (m + gradeWindowM / 2).clamp(start, end);
    if (hi <= lo) return 0;
    double altOn(double x) {
      final g = x / _stepM, k = g.floor().clamp(0, n);
      return k >= n ? alt[n] : alt[k] + (alt[k + 1] - alt[k]) * (g - k);
    }

    return (altOn(hi) - altOn(lo)) / (hi - lo);
  }

  final flat = minettiCost(0);
  final cum = [0.0];
  for (var k = 1; k <= n; k++) {
    cum.add(cum.last + _stepM * minettiCost(grade((k - 0.5) * _stepM)) / flat);
  }
  return FlatEquivalent._(cum, end);
}

/// (km, sec/km) points of [track]'s grade-adjusted pace for the pace chart: each point of [chartSeries]' pace (over the last 100 m) times what the
/// flat is worth over those 100 m. Empty without altitude.
List<(double, double)> gradeAdjustedPaceSeries(Track track) {
  final eq = flatEquivalent(track);
  if (eq == null) return const [];
  return [
    for (final (km, pace) in chartSeries(track, RunMetric.pace)) (km, pace / eq.ratio(km * 1000 - 100, km * 1000)),
  ];
}
