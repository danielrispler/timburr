/// Pace zones, derived from the race predictions: nothing is set or stored. Pure code.
library;

import 'dart:math';

import 'best_efforts.dart';
import 'predictor.dart';
import 'run_analysis.dart';
import 'track.dart';

/// The pace zones' names, Zone 1 first, as Strava names its six.
const paceZoneNames = ['Recovery', 'Endurance', 'Tempo', 'Threshold', 'VO2 Max', 'Anaerobic'];

/// The fastest pace of Zones 1 to 5, as a percent of threshold pace (a bigger percent is slower): a pace at or slower than an entry is in that
/// zone or an earlier one, and a pace faster than the last is Zone 6. After Joe Friel's run
/// pace zones from threshold pace (his Zones 5a and 5b joined as VO2 Max, 5c as Anaerobic).
const paceZoneBandsPct = [129, 114, 106, 99, 90];

/// "Zone 3 · Tempo" for [zone] 1 to 6.
String paceZoneLabel(int zone) => 'Zone $zone · ${paceZoneNames[zone - 1]}';

/// The pace zones in force at a time: six bands around a threshold pace, the predicted 10 km pace.
class PaceZones {
  const PaceZones(this.from);

  /// The 10 km prediction they come from.
  final Prediction from;

  /// Seconds per km.
  double get thresholdSecPerKm => from.seconds / 10;

  /// The fastest pace of Zones 1 to 5, in seconds per km.
  List<double> get _bounds => [for (final p in paceZoneBandsPct) thresholdSecPerKm * p / 100];

  /// The zone, 1 to 6, of a pace in seconds per km. The colouring of splits and Steps chart bars uses it.
  int zoneOf(double paceSecPerKm) {
    final b = _bounds;
    for (var k = 0; k < b.length; k++) {
      if (paceSecPerKm >= b[k]) return k + 1;
    }
    return b.length + 1;
  }

  /// Each zone's (fastest, slowest) pace in seconds per km, Zone 1 first; Zone 1 has no slowest and Zone 6 no fastest.
  List<(double?, double?)> get ranges {
    final b = _bounds;
    return [for (var k = 0; k <= b.length; k++) (k < b.length ? b[k] : null, k > 0 ? b[k - 1] : null)];
  }
}

/// The pace zones in force at [at] (a Run's start, or now): from the 10 km prediction of the Best efforts of the [predictionWindowDays] days
/// before it, not counting a Run starting at [at] itself. Null without a 10 km prediction.
PaceZones? paceZonesAt(Iterable<Effort> efforts, DateTime at) {
  final ten = predictRaces(efforts, at.subtract(const Duration(milliseconds: 1))).where((p) => p.distanceM == 10000).firstOrNull;
  return ten == null ? null : PaceZones(ten);
}

/// The pace of a moment is the distance over this many seconds around it: one GPS second is too jumpy, a longer window blurs a 30 s rep.
const paceZoneWindowSec = 10;

/// Seconds in each of [zones]' six zones, Zone 1 first, over [track]'s moving time: each stretch between two points counts in the zone of the
/// pace over the [paceZoneWindowSec] seconds around it. A stretch slower than [autoPauseSpeed] is a stop and counts in none. Null without
/// time and distance.
List<double>? paceZoneSeconds(Track track, PaceZones zones) {
  final t = withGpsDistance(track);
  final idx = timedIndices(t);
  if (idx.length < 2) return null;
  final time = t.time!, dist = t.distance!;
  final start = time[idx.first]!, end = time[idx.last]!;
  final secs = List<double>.filled(paceZoneNames.length, 0);
  for (var k = 1; k < idx.length; k++) {
    final a = time[idx[k - 1]]!, b = time[idx[k]]!, dt = b - a;
    if (dt <= 0 || (dist[idx[k]]! - dist[idx[k - 1]]!) / dt < autoPauseSpeed) continue;
    final mid = (a + b) / 2;
    final from = max<num>(start, mid - paceZoneWindowSec / 2), to = min<num>(end, mid + paceZoneWindowSec / 2);
    final meters = distAtSec(t, idx, to) - distAtSec(t, idx, from);
    if (meters <= 0) continue;
    secs[zones.zoneOf((to - from) / (meters / 1000)) - 1] += dt;
  }
  return secs;
}
