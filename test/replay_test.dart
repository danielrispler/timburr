import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/replay.dart';
import 'package:timburr/data/track.dart';

const mPerDegLat = 111194.93; // haversineM's earth radius
const lat0 = 32.8, lon0 = 35.0;

/// One point per second at 3 m/s heading north from (lat0, lon0), [n] points, climbing 1 m every 10 s.
Track north(int n) => Track(
      time: [for (var i = 0; i < n; i++) i],
      distance: [for (var i = 0; i < n; i++) i * 3.0],
      lat: [for (var i = 0; i < n; i++) lat0 + i * 3 / mPerDegLat],
      lon: [for (var i = 0; i < n; i++) lon0],
      altitude: [for (var i = 0; i < n; i++) 100 + i / 10],
    );

/// [t] with the points from [from] to [to] seconds left out, as when the GPS signal drops.
Track without(Track t, int from, int to) {
  bool keep(int i) => t.time![i]! <= from || t.time![i]! >= to;
  List<T> f<T>(List<T> c) => [for (var i = 0; i < c.length; i++) if (keep(i)) c[i]];
  return Track(time: f(t.time!), distance: f(t.distance!), lat: f(t.lat!), lon: f(t.lon!), altitude: f(t.altitude!));
}

/// 60 s north at 3 m/s, a stop of [stop] seconds there (points every second, or none with [gap]), then 60 s more north.
Track withPause(int stop, {bool gap = false}) {
  final n = north(121);
  int at(int s) => s <= 60 ? s : s < 60 + stop ? 60 : s - stop; // which point of [n] the runner is at, s seconds in
  final secs = [for (var s = 0; s <= 120 + stop; s++) if (!gap || s <= 60 || s >= 60 + stop) s];
  return Track(time: secs, distance: [for (final s in secs) n.distance![at(s)]], lat: [for (final s in secs) n.lat![at(s)]], lon: [for (final _ in secs) lon0],
      altitude: [for (final s in secs) n.altitude![at(s)]]);
}

/// 400 m north, then a sharp right turn and 400 m east, one point per second at 3 m/s.
Track rightTurn() {
  final mPerDegLon = mPerDegLat * cos(lat0 * pi / 180);
  const n = 134; // 133 s each way: 399 m
  return Track(
    time: [for (var i = 0; i < 2 * n - 1; i++) i],
    distance: [for (var i = 0; i < 2 * n - 1; i++) i * 3.0],
    lat: [for (var i = 0; i < 2 * n - 1; i++) lat0 + min(i, n - 1) * 3 / mPerDegLat],
    lon: [for (var i = 0; i < 2 * n - 1; i++) lon0 + max(0, i - (n - 1)) * 3 / mPerDegLon],
  );
}

void main() {
  test('the replay starts at the first point and ends at the last', () {
    final r = Replay.of(north(101))!; // 300 m in 100 s
    final start = r.at(0), end = r.at(1);
    expect(start.lat, lat0);
    expect(start.lon, lon0);
    expect(start.distanceM, 0);
    expect(start.lineProgress, 0);
    expect(end.lat, closeTo(lat0 + 300 / mPerDegLat, 1e-9));
    expect(end.distanceM, 300);
    expect(end.lineProgress, closeTo(1, 1e-9));
    expect(end.runSec, 100);
  });

  test('between two GPS samples the marker and its numbers are interpolated; pace is over the last 100 m', () {
    final t = north(301); // 900 m in 300 s
    final sparse = Track(time: [for (var i = 0; i <= 300; i += 10) i], distance: [for (var i = 0; i <= 300; i += 10) i * 3.0],
        lat: [for (var i = 0; i <= 300; i += 10) t.lat![i]], lon: [for (var i = 0; i <= 300; i += 10) lon0], altitude: [for (var i = 0; i <= 300; i += 10) t.altitude![i]]);
    final f = Replay.of(sparse)!.at(155 / 300); // halfway between the samples at 150 s and 160 s
    expect(f.runSec, closeTo(155, 1e-9));
    expect(f.distanceM, closeTo(465, 1e-9));
    expect(f.lat, closeTo(lat0 + 465 / mPerDegLat, 1e-9));
    expect(f.lineProgress, closeTo(465 / 900, 1e-6));
    expect(f.altitudeM, closeTo(115.5, 1e-6));
    expect(f.paceSecPerKm, closeTo(1000 / 3, 1e-6)); // 3 m/s
    expect(Replay.of(sparse)!.at(0).paceSecPerKm, isNull); // no 100 m behind the start yet
  });

  test('a stop, or a pause with no points, takes no replay time: the marker carries on and the pace leaves it out', () {
    for (final gap in [false, true]) {
      final r = Replay.of(withPause(120, gap: gap))!; // 120 s moving, 120 s stopped at 180 m
      expect(r.at(0.5).distanceM, closeTo(180, 1e-9));
      final f = r.at(0.75);
      expect(f.runSec, closeTo(210, 1e-9));
      expect(f.distanceM, closeTo(270, 1e-9));
      expect(f.paceSecPerKm, closeTo(1000 / 3, 1e-6));
    }
  });

  test('where the GPS dropped while running, the marker moves straight across the gap at the pace run', () {
    final r = Replay.of(without(north(181), 60, 120))!;
    final f = r.at(0.5);
    expect(f.runSec, closeTo(90, 1e-9));
    expect(f.lat, closeTo(lat0 + 270 / mPerDegLat, 1e-9));
    expect(f.paceSecPerKm, closeTo(1000 / 3, 1e-6));
  });

  test('on a sharp turn the heading turns smoothly through it instead of snapping at the corner', () {
    final r = Replay.of(rightTurn())!; // corner at 399 m of 798 m
    ReplayFrame atM(double m) => r.at(m / 798);
    expect(atM(399 - 60).headingDeg, closeTo(0, 1e-6)); // still heading north
    expect(atM(399 + 60).headingDeg, closeTo(90, 0.1)); // heading east
    expect(atM(399).headingDeg, closeTo(45, 0.5));
    var last = atM(399 - 60).headingDeg;
    for (var m = 399 - 59.0; m <= 399 + 60; m++) {
      final h = atM(m).headingDeg;
      expect(h, greaterThanOrEqualTo(last - 1e-9));
      expect(h - last, lessThan(3)); // a few degrees per meter at most; a raw GPS heading jumps 90 at the corner
      last = h;
    }
  });

  test('the whole Run plays in 30 s at 1x and 15 s at 2x, and stops at its end', () {
    expect(advanceReplay(0, 15), 0.5);
    expect(advanceReplay(0, 30), 1);
    expect(advanceReplay(0, 7.5, speed: 2), 0.5);
    expect(advanceReplay(0, 15, speed: 2), 1);
    expect(advanceReplay(0.9, 15, speed: 2), 1);
    expect(advanceReplay(0.25, 3, speed: 2), 0.45); // carries on from a scrubbed or paused place
  });

  test('reps are marked along the route as the stretch of positions between their start and end', () {
    final r = Replay.of(north(101))!; // a point every 3 m
    final paths = r.paths([(0.0605, 0.1205), (0.2, 0.35)]); // the second rep ran past the track's end
    expect(paths, hasLength(2));
    final rep = paths.first;
    expect(rep.first.$1, closeTo(lat0 + 60.5 / mPerDegLat, 1e-9));
    expect(rep.last.$1, closeTo(lat0 + 120.5 / mPerDegLat, 1e-9));
    expect(rep, hasLength(22)); // its two ends and the 20 points between (63 m to 120 m)
    expect(paths.last.last.$1, closeTo(lat0 + 300 / mPerDegLat, 1e-9));
  });

  test('the camera point is found the given meters away along a bearing', () {
    final behind = offsetBy((lat0, lon0), 180, 300);
    expect(behind.$1, closeTo(lat0 - 300 / mPerDegLat, 1e-7));
    expect(behind.$2, closeTo(lon0, 1e-9));
    expect(haversineM(lat0, lon0, offsetBy((lat0, lon0), 45, 300).$1, offsetBy((lat0, lon0), 45, 300).$2), closeTo(300, 0.01));
  });

  test('a track with fewer than two positions has no replay', () {
    expect(Replay.of(north(1)), isNull);
    expect(Replay.of(Track(time: [0, 1], distance: [0, 3])), isNull);
  });
}
