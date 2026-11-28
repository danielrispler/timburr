import 'package:flutter/material.dart';

import '../../data/cardio.dart';
import '../../data/pace_zones.dart';
import '../core/theme.dart';

/// One colour per pace zone, Zone 1 (easiest) first: grey, blue, green, yellow, orange, red.
const paceZoneColors = [Color(0xFF90A4AE), Color(0xFF4FC3F7), Color(0xFF66BB6A), Color(0xFFFFD54F), Color(0xFFFFB74D), Color(0xFFE57373)];

/// Why there are no pace zones, [when] ("in the last 90 days"): the 10 km prediction they come from needs a Best effort between 2 km and 20 km,
/// which is a 5 km or 10 km one.
String noPaceZonesReason(String when) => 'They come from your predicted 10 km pace, which needs a 5 km or 10 km Best effort $when.';

/// "5:42-6:27 /km", "6:27 /km or slower", "faster than 4:30 /km".
String paceZoneRange((double?, double?) range) => switch (range) {
      (final fast?, null) => '${formatPace(fast)} /km or slower',
      (null, final slow?) => 'faster than ${formatPace(slow)} /km',
      (final fast, final slow) => '${formatPace(fast!)}-${formatPace(slow!)} /km',
    };

/// "Threshold 4:10 /km, from your 10 km prediction of 41:42".
String _threshold(PaceZones z) => 'Threshold ${formatPace(z.thresholdSecPerKm)} /km, from your 10 km prediction of ${formatDuration(z.prediction.seconds.round())}';

/// The Run page's time in each pace zone, as a bar with a percentage per zone; with no zones in force at the Run's start, the reason.
class PaceZoneBar extends StatelessWidget {
  const PaceZoneBar({super.key, required this.zones, required this.seconds});

  final PaceZones? zones;
  final List<double>? seconds;

  @override
  Widget build(BuildContext context) {
    final z = zones, total = seconds?.fold<double>(0, (a, b) => a + b) ?? 0;
    final text = Theme.of(context).textTheme;
    if (z != null && total <= 0) return const SizedBox();
    final pct = [for (final s in seconds ?? const <double>[]) total <= 0 ? 0 : (s / total * 100).round()];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Pace zones', style: text.titleMedium),
        const SizedBox(height: 8),
        if (z == null)
          Text('No pace zones for this Run. ${noPaceZonesReason('in the 90 days before it')}', style: text.bodySmall)
        else if (total > 0) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Row(children: [
              for (var k = 0; k < pct.length; k++)
                if (pct[k] > 0) Expanded(flex: pct[k], child: Container(height: 14, color: paceZoneColors[k])),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            for (var k = 0; k < pct.length; k++)
              Expanded(
                child: Column(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: paceZoneColors[k], shape: BoxShape.circle)),
                  Text('Z${k + 1}', style: text.bodySmall),
                  Text('${pct[k]}%', style: text.titleSmall),
                ]),
              ),
          ]),
          Text(_threshold(z), style: text.bodySmall),
        ],
      ]),
    );
  }
}

/// Progress's current pace zones, each with its pace range; with none in force, the reason.
class PaceZoneTable extends StatelessWidget {
  const PaceZoneTable(this.zones, {super.key});

  final PaceZones? zones;

  @override
  Widget build(BuildContext context) {
    final z = zones;
    if (z == null) return TileGroup(title: 'Pace zones', children: [ListTile(dense: true, subtitle: Text('No pace zones yet. ${noPaceZonesReason('in the last 90 days')}'))]);
    final ranges = z.ranges;
    return TileGroup(title: 'Pace zones', children: [
      for (var k = 0; k < ranges.length; k++)
        ListTile(
          dense: true,
          leading: Container(width: 12, height: 12, decoration: BoxDecoration(color: paceZoneColors[k], shape: BoxShape.circle)),
          title: Text(paceZoneLabel(k + 1)),
          trailing: Text(paceZoneRange(ranges[k])),
        ),
      ListTile(dense: true, subtitle: Text(_threshold(z))),
    ]);
  }
}
