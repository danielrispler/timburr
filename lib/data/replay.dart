import 'dart:math';

import 'run_analysis.dart';
import 'track.dart';

/// Where the Replay is at one moment: the marker's position, the run's distance and time there, and how much of the route line is drawn.
class ReplayFrame {
  const ReplayFrame({required this.lat, required this.lon, required this.distanceM, required this.runSec, required this.lineProgress, required this.headingDeg, this.altitudeM, this.paceSecPerKm});
  final double lat, lon;
  final double distanceM; // along the Run, the distance column's axis
  final double runSec; // seconds from the Run's start
  final double lineProgress; // 0..1 of the route line's length, for its trim
  final double headingDeg; // the way the run goes here, clockwise from north (a Mapbox bearing), smoothed over [minHeadingWindowM] or [headingWindowShare] of the route each side
  final double? altitudeM; // smoothed, as the elevation chart draws it; null without altitude
  final double? paceSecPerKm; // over the last [replayPaceM]; null in the first [replayPaceM]
}

/// The live pace is measured over this many meters behind the marker on the Moving time clock (the pace chart also uses 100 m, on raw time).
const replayPaceM = 100.0;

/// The heading is the direction from this far behind the marker to this far ahead of it, so GPS jitter averages out and a sharp turn is
/// turned through over twice this distance: [minHeadingWindowM], or [headingWindowShare] of the route, whichever is longer. A share keeps
/// the turn about the same time on screen for any length of Run (at an even pace, 1/40 each side is 1.5 s of a 30 s replay). The camera
/// then eases toward this heading over time ([CameraFollower]).
const minHeadingWindowM = 150.0, headingWindowShare = 1 / 40;

/// The replay plays along the GPS positions averaged over this many seconds each side, so a GPS spike or a noisy standing start doesn't
/// jerk the marker and the camera: the replay plays about 1 s of a 1 s-per-point track in each frame, so raw noise shows frame to frame.
const replaySmoothSec = 2.0;

/// The Replay timeline of a Run: its positioned points with a clock to play them by. The clock is Moving time, so stops (and pauses,
/// where the track has no points) take no replay time, while a stretch where only the GPS dropped plays at the pace it was run.
class Replay {
  Replay._(this._clock, this._time, this._dist, this._lat, this._lon, this._line, this._alt);

  final List<double> _clock; // Moving time at each point
  final List<double> _time, _dist, _lat, _lon;
  final List<double> _line; // meters along the drawn route line at each point
  final AltitudeProfile? _alt;

  /// [track]'s replay; null with fewer than two points that have time, distance and a position.
  static Replay? of(Track track) {
    final t = withGpsDistance(track);
    final lat = t.lat, lon = t.lon;
    if (lat == null || lon == null) return null;
    final stopped = {for (final s in stretchesOf(t) ?? const <Stretch>[]) s.startSec: s.stopped};
    final clock = <double>[], time = <double>[], dist = <double>[], rawLat = <double>[], rawLon = <double>[];
    var moving = 0.0;
    int? prev;
    for (final i in timedIndices(t)) {
      final sec = t.time![i]!;
      if (prev != null && sec > prev && stopped[prev] == false) moving += sec - prev;
      prev = sec;
      if (i >= lat.length || i >= lon.length || lat[i] == null || lon[i] == null) continue;
      clock.add(moving);
      time.add(t.time![i]!.toDouble());
      dist.add(t.distance![i]!);
      rawLat.add(lat[i]!);
      rawLon.add(lon[i]!);
    }
    if (rawLat.length < 2) return null;
    final la = _smoothed(time, rawLat), lo = _smoothed(time, rawLon), line = <double>[0];
    for (var k = 1; k < la.length; k++) {
      line.add(line.last + haversineM(la[k - 1], lo[k - 1], la[k], lo[k]));
    }
    return Replay._(clock, time, dist, la, lo, line, altitudeProfile(t));
  }

  /// [v] at each of the times [t], averaged over the samples within [replaySmoothSec] each side; nearer an end the window shrinks to
  /// the time left, so the first and last positions stay where they were.
  static List<double> _smoothed(List<double> t, List<double> v) => [
        for (var i = 0; i < v.length; i++)
          () {
            final w = min(replaySmoothSec, min(t[i] - t.first, t.last - t[i]));
            var sum = v[i], n = 1;
            for (var j = i - 1; j >= 0 && t[i] - t[j] <= w; j--, n++) {
              sum += v[j];
            }
            for (var j = i + 1; j < v.length && t[j] - t[i] <= w; j++, n++) {
              sum += v[j];
            }
            return sum / n;
          }(),
      ];

  /// The frame [fraction] (0..1) of the way through the replay.
  ReplayFrame at(double fraction) {
    final c = _clock.first + fraction.clamp(0.0, 1.0) * (_clock.last - _clock.first);
    var k = 0;
    while (k < _clock.length - 2 && _clock[k + 1] < c) {
      k++;
    }
    final span = _clock[k + 1] - _clock[k];
    final u = span <= 0 ? 1.0 : ((c - _clock[k]) / span).clamp(0.0, 1.0);
    double lerp(List<double> v) => v[k] + (v[k + 1] - v[k]) * u;
    final d = lerp(_dist);
    final back = d - _dist.first < replayPaceM ? null : c - _clockAt(d - replayPaceM);
    final w = max(minHeadingWindowM, (_dist.last - _dist.first) * headingWindowShare);
    return ReplayFrame(lat: lerp(_lat), lon: lerp(_lon), distanceM: d, runSec: lerp(_time), lineProgress: _line.last <= 0 ? 1 : lerp(_line) / _line.last,
        headingDeg: bearingDeg(_positionAt(d - w), _positionAt(d + w)),
        altitudeM: _alt?.at(d), paceSecPerKm: back == null ? null : back / (replayPaceM / 1000));
  }

  /// The positions the replay plays along (smoothed over [replaySmoothSec]), (lat, lon) in order: the route line it trims.
  List<(double, double)> get route => [for (var k = 0; k < _lat.length; k++) (_lat[k], _lon[k])];

  /// The route's positions between each (start km, end km) span of [spansKm] (the axis [RunSummary.repSpansKm] is on), ends included.
  List<List<(double, double)>> paths(List<(double, double)> spansKm) => [
        for (final (a, b) in spansKm)
          [
            _positionAt(a * 1000),
            for (var k = 0; k < _dist.length; k++)
              if (_dist[k] > a * 1000 && _dist[k] < b * 1000) (_lat[k], _lon[k]),
            _positionAt(b * 1000),
          ],
      ];

  /// The position where the Run first reached [d] meters; the first or last position outside the track.
  (double, double) _positionAt(double d) {
    if (d <= _dist.first) return (_lat.first, _lon.first);
    if (d >= _dist.last) return (_lat.last, _lon.last);
    var k = 0;
    while (_dist[k + 1] < d) {
      k++;
    }
    final span = _dist[k + 1] - _dist[k], u = span <= 0 ? 1.0 : (d - _dist[k]) / span;
    return (_lat[k] + (_lat[k + 1] - _lat[k]) * u, _lon[k] + (_lon[k + 1] - _lon[k]) * u);
  }

  /// The replay clock where the Run first reached [d] meters.
  double _clockAt(double d) {
    var k = 0;
    while (k < _dist.length - 2 && _dist[k + 1] < d) {
      k++;
    }
    final span = _dist[k + 1] - _dist[k];
    return span <= 0 ? _clock[k + 1] : _clock[k] + (_clock[k + 1] - _clock[k]) * ((d - _dist[k]) / span).clamp(0.0, 1.0);
  }
}

/// The initial great-circle bearing from [a] to [b] (lat, lon), clockwise from north in [0, 360); 0 when they are the same place.
double bearingDeg((double, double) a, (double, double) b) {
  double rad(double d) => d * pi / 180;
  final dLon = rad(b.$2 - a.$2);
  final y = sin(dLon) * cos(rad(b.$1)), x = cos(rad(a.$1)) * sin(rad(b.$1)) - sin(rad(a.$1)) * cos(rad(b.$1)) * cos(dLon);
  return x == 0 && y == 0 ? 0 : (atan2(y, x) * 180 / pi + 360) % 360;
}

/// How long the whole Run takes to play at 1x, in seconds; 2x plays it in half.
const replayLengthSec = 30.0;

/// The replay fraction [sec] seconds after [fraction] at [speed]x: it stops at the end.
double advanceReplay(double fraction, double sec, {double speed = 1}) => min(1.0, fraction + sec * speed / replayLengthSec);

/// The point [meters] from [p] (lat, lon) along [bearing] degrees, on a sphere of [earthRadiusM].
(double, double) offsetBy((double, double) p, double bearing, double meters) {
  double rad(double d) => d * pi / 180;
  final lat1 = rad(p.$1), lon1 = rad(p.$2), b = rad(bearing), r = meters / earthRadiusM;
  final lat2 = asin(sin(lat1) * cos(r) + cos(lat1) * sin(r) * cos(b));
  final lon2 = lon1 + atan2(sin(b) * sin(r) * cos(lat1), cos(r) - sin(lat1) * sin(lat2));
  return (lat2 * 180 / pi, lon2 * 180 / pi);
}

/// The fly-in before the replay plays: the follow camera starts [flyInFromScale] times as far behind and as high above the start, and
/// comes down to its place over [flyInSec] seconds, easing in and out.
const flyInSec = 2.5, flyInFromScale = 8.0;

/// How many times its usual distance the follow camera is [sec] seconds into the fly-in: [flyInFromScale] at 0, 1 from [flyInSec] on.
/// Geometric, so the zoom feels even all the way down.
double flyInScale(double sec) {
  final u = (sec / flyInSec).clamp(0.0, 1.0), eased = u * u * (3 - 2 * u);
  return pow(flyInFromScale, 1 - eased).toDouble();
}

/// How fast the follow camera catches up with the heading and ground height it is given, in seconds of screen time: about how far it
/// lags behind them. Long enough that GPS wobble left in the heading is damped out, short enough that a turn is still followed.
const cameraSmoothSec = 1.2;

/// The follow camera's bearing and ground height, eased over screen time toward the targets it is stepped with, as a critically damped
/// spring: no overshoot, no snap, and the same path at any frame rate. The bearing turns the short way round (359 to 1 is 2 degrees).
class CameraFollower {
  CameraFollower({required double bearingDeg, required double groundM}) : _bearing = _Spring(bearingDeg), _ground = _Spring(groundM);

  final _Spring _bearing, _ground;

  /// Clockwise from north, in [0, 360).
  double get bearingDeg => _bearing.x % 360;
  double get groundM => _ground.x;

  /// Moves [dt] seconds of screen time toward [targetBearingDeg] and [targetGroundM].
  void step(double targetBearingDeg, double targetGroundM, double dt) {
    final b = _bearing.x % 360, turn = (targetBearingDeg - b + 540) % 360 - 180; // the shortest way, -180..180
    _bearing.x = b;
    _bearing.step(b + turn, dt);
    _ground.step(targetGroundM, dt);
  }
}

/// A critically damped spring at [x], stepped exactly for a target held over each step.
class _Spring {
  _Spring(this.x);

  double x, _v = 0;
  static const _omega = 2 / cameraSmoothSec;

  void step(double target, double dt) {
    final e = x - target, k = (_v + _omega * e) * dt, decay = exp(-_omega * dt);
    _v = (_v - _omega * k) * decay;
    x = target + (e + k) * decay;
  }
}
