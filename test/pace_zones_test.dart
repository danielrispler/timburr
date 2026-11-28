import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/best_efforts.dart';
import 'package:timburr/data/pace_zones.dart';

void main() {
  final runAt = DateTime.utc(2026, 11, 27, 17);
  Effort eff(int d, double s, {required int daysBefore, String id = 'old'}) => (cardioId: id, distanceM: d, seconds: s, startedAt: runAt.subtract(Duration(days: daysBefore)));

  test('the zones of a Run come from the predicted 10 km pace of the Best efforts in the 90 days before it', () {
    final zones = paceZonesAt([
      eff(10000, 2400, daysBefore: 30), // 4:00 /km
      eff(10000, 2100, daysBefore: -5), // after the Run: not yet in force
      eff(10000, 2000, daysBefore: 100), // too old
      eff(10000, 2200, daysBefore: 0, id: 'this'), // the Run itself does not set its own zones
    ], runAt)!;
    expect(zones.thresholdSecPerKm, 240);
    expect(zones.prediction.fromDistanceM, 10000);
  });

  test('a 5 km effort sets the threshold through its Riegel 10 km prediction', () {
    // 20:00 for 5 km predicts 2501.9 s for 10 km
    expect(paceZonesAt([eff(5000, 1200, daysBefore: 10)], runAt)!.thresholdSecPerKm, closeTo(250.19, 0.05));
  });

  test('no 10 km prediction, no zones', () {
    expect(paceZonesAt(const [], runAt), isNull);
    expect(paceZonesAt([eff(1609, 420, daysBefore: 10)], runAt), isNull); // a mile predicts the 5 km only
  });

  test('six zones named like Strava\'s, by share of threshold pace', () {
    final z = paceZonesAt([eff(10000, 3000, daysBefore: 10)], runAt)!; // threshold 5:00 /km
    expect([for (var n = 1; n <= 6; n++) paceZoneLabel(n)],
        ['Zone 1 · Recovery', 'Zone 2 · Endurance', 'Zone 3 · Tempo', 'Zone 4 · Threshold', 'Zone 5 · VO2 Max', 'Zone 6 · Anaerobic']);
    // bounds at 5:00 /km: 6:27, 5:42, 5:18, 4:57, 4:30
    expect(z.zoneOf(600), 1);
    expect(z.zoneOf(387), 1);
    expect(z.zoneOf(386), 2);
    expect(z.zoneOf(342), 2);
    expect(z.zoneOf(330), 3);
    expect(z.zoneOf(300), 4);
    expect(z.zoneOf(297), 4);
    expect(z.zoneOf(280), 5);
    expect(z.zoneOf(270), 5);
    expect(z.zoneOf(269), 6);
    expect(z.ranges, [(387.0, null), (342.0, 387.0), (318.0, 342.0), (297.0, 318.0), (270.0, 297.0), (null, 270.0)]);
  });
}
