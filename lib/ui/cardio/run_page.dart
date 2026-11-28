import 'dart:async';
import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/best_efforts.dart' show Effort;
import '../../data/cardio.dart';
import '../../data/db.dart';
import '../../data/grade_adjusted.dart' show gradeAdjustedPaceSeries;
import '../../data/hr_zones.dart';
import '../../data/interval_store.dart' show offersApplyPlan, planOf;
import '../../data/load.dart';
import '../../data/pace_zones.dart';
import '../../data/run_analysis.dart';
import '../../data/run_summary.dart' show summarizeRun;
import '../../data/settings.dart';
import '../../data/track.dart';
import '../core/chart_axis.dart';
import '../core/theme.dart';
import '../running/apply_plan.dart';
import '../running/interval_plans.dart' show StepsSection;
import '../running/race_predictor.dart';
import '../running/shoes_screen.dart' show ShoePicker;
import 'activity_timer.dart';
import 'max_hr.dart';
import 'cardio_form.dart';
import 'pace_zones.dart';
import 'replay_screen.dart';
import 'run_efforts.dart';
import 'steps_chart.dart';

/// Opens the Run page for [id] on the nearest navigator, so a tab keeps its bottom bar and its own stack. The one way to open a Run: History and the Runs view both call it.
void openRun(BuildContext context, CardioStore store, String id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RunPage(store: store, id: id)));

/// One Run: map, numbers, km splits and a chart. Without a route the same page shows no map.
class RunPage extends StatelessWidget {
  const RunPage({super.key, required this.store, required this.id});

  final CardioStore store;
  final String id;

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this Run?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await store.delete(id); // the page closes itself when it sees the Run deleted
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: store.watch(id),
        builder: (context, snap) {
          final c = snap.data;
          if (c == null) return const Scaffold(body: SizedBox());
          if (c.deletedAt != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
            });
            return const Scaffold(body: SizedBox());
          }
          return Scaffold(
            appBar: AppBar(
              title: Text(c.title ?? runTitle(c.startedAt.toLocal(), interval: c.type == 'interval')),
              actions: [
                IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: 'Edit',
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardioForm(store: store, existing: c)))),
                IconButton(icon: const Icon(Icons.delete), tooltip: 'Delete', onPressed: () => _delete(context)),
              ],
            ),
            body: StreamBuilder(
              stream: store.watchTrack(id),
              builder: (context, ts) => _RunBody(c, ts.data, store, store.settings),
            ),
          );
        },
      );
}

class _RunBody extends StatefulWidget {
  const _RunBody(this.run, this.track, this.store, this.settings);

  final CardioData run;
  final Track? track;
  final CardioStore store;
  final SettingsStore settings;

  @override
  State<_RunBody> createState() => _RunBodyState();
}

class _RunBodyState extends State<_RunBody> {
  RunMetric _metric = RunMetric.pace;
  final _selected = ValueNotifier<int?>(null); // the Steps chart's tapped bar, highlighted in the Steps table or the Laps
  late final Stream<List<Effort>> _efforts = widget.store.watchBestEfforts(); // for the pace zones in force at the Run's start

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AppSetting?>(
        stream: widget.settings.watch(),
        builder: (context, s) => StreamBuilder<List<Effort>>(
          stream: _efforts,
          builder: (context, e) => _build(context, effectiveMaxHr(s.data?.maxHr, s.data?.birthYear, DateTime.now()), paceZonesAt(e.data ?? const [], widget.run.startedAt)),
        ),
      );

  /// The page at [maxHr], the Max HR in force, and [paceZones], the pace zones in force at the Run's start.
  Widget _build(BuildContext context, int maxHr, PaceZones? paceZones) {
    final c = widget.run, t = widget.track;
    final loc = MaterialLocalizations.of(context);
    final pace = paceSecPerKm(c.distanceKm, c.durationSec);
    final summary = t == null ? null : summarizeRun(t, maxHr: maxHr, plan: planOf(c), paceZones: paceZones);
    final gap = pace == null ? null : summary?.gradeAdjustedPaceSecPerKm(pace);
    final splits = summary?.splits ?? const <KmSplit>[], elevation = summary?.elevation;
    String meters(double? m) => m == null ? '-' : '${m.round()} m';
    final laps = summary?.laps ?? const <Lap>[];
    final chart = summary == null || summary.bars.isEmpty ? null : StepsChart(summary.bars, selected: _selected);
    final metrics = [if (t != null) for (final m in RunMetric.values) if (chartSeries(t, m).length >= 2) m];
    final metric = metrics.contains(_metric) ? _metric : metrics.firstOrNull;
    final at = c.startedAt.toLocal();
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      if (t != null && _positions(t).length >= 2)
        Stack(children: [
          RunMap(_positions(t)),
          Positioned(
            top: 8,
            right: 8,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.threed_rotation),
              label: const Text('Replay'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReplayScreen(track: t, route: _positions(t)))),
            ),
          ),
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Text('${loc.formatMediumDate(at)}, ${TimeOfDay.fromDateTime(at).format(context)} · ${activityLabel(c.type)}',
            style: Theme.of(context).textTheme.bodyMedium),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          _Stat('Distance', c.distanceKm == null ? '-' : '${c.distanceKm!.toStringAsFixed(2)} km'),
          _Stat('Moving time', formatDuration(c.durationSec)),
          _Stat('Walking time', summary?.walkingSec == null ? '-' : formatDuration(summary!.walkingSec!)),
          _Stat('Elapsed time', c.elapsedSec == null ? '-' : formatDuration(c.elapsedSec!)),
          _Stat('Pace', pace == null ? '-' : '${formatPace(pace)} /km'),
          if (gap != null) _Stat('GAP', '${formatPace(gap)} /km'), // grade-adjusted pace; hidden without altitude
          _Stat('Avg HR', c.avgHr?.toString() ?? '-'),
          _Stat('Max HR', c.maxHr?.toString() ?? '-'),
          _Stat('Avg cadence', c.avgCadence == null ? '-' : '${c.avgCadence!.round()} spm'),
          if (runLoad(c, t, maxHr) case final load) _Stat('Relative Effort', load.estimated ? '-' : load.effort.round().toString()), // no HR, no score
          _Stat('Elevation gain', meters(c.elevationGainM)),
          _Stat('Descent', meters(elevation?.descent)),
          _Stat('Min elevation', meters(elevation?.min)),
          _Stat('Max elevation', meters(elevation?.max)),
        ]),
      ),
      if (c.notes?.isNotEmpty == true) Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: Text(c.notes!)),
      if (metric != null) ...[
        const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 0), child: Text('Over distance', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<RunMetric>(
            segments: [
              for (final m in RunMetric.values)
                ButtonSegment(value: m, label: Text(switch (m) { RunMetric.pace => 'Pace', RunMetric.hr => 'Heart rate', RunMetric.elevation => 'Elevation' }), enabled: metrics.contains(m)),
            ],
            selected: {metric},
            onSelectionChanged: (s) => setState(() => _metric = s.single),
          ),
        ),
        _MetricChart(chartSeries(t!, metric), metric,
            repSpansKm: metric == RunMetric.pace ? summary!.repSpansKm : const [], gap: metric == RunMetric.pace ? gradeAdjustedPaceSeries(t) : const []),
      ],
      ZoneBar(track: t, settings: widget.settings),
      if (summary != null && splits.isNotEmpty) PaceZoneBar(zones: summary.paceZones, seconds: summary.paceZoneSec),
      if (splits.isNotEmpty) TileGroup(title: 'Splits', children: [
        for (final s in splits)
          if (summary!.splitZone(s) case final zone)
            ListTile(
              dense: true,
              leading: SizedBox(width: 56, child: Text(s.distanceM < 1000 ? '${(s.distanceM / 1000).toStringAsFixed(2)} km' : 'km ${s.index}')),
              title: Row(children: [
                SizedBox(width: 76, child: Text('${formatPace(s.paceSecPerKm)} /km')),
                Expanded(child: _SplitBar(summary.splitBar(s), zone: zone)),
              ]),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (zone != null) SizedBox(key: const Key('split-zone'), width: 32, child: Text('Z$zone', textAlign: TextAlign.end)),
                if (summary.splitElevation) SizedBox(width: 56, child: Text(_signedMeters(s.elevationM), textAlign: TextAlign.end)),
                SizedBox(width: 64, child: Text(s.avgHr == null ? '' : '${s.avgHr} bpm', textAlign: TextAlign.end)),
              ]),
            ),
      ]),
      if (chart != null && summary!.rows.isNotEmpty) chart,
      if (t != null && c.type == 'interval') StepsSection(store: widget.store, run: c, summary: summary!, selected: _selected),
      if (t != null && offersApplyPlan(c, t))
        TileGroup(children: [
          ListTile(
            leading: const Icon(Icons.playlist_add_check),
            title: const Text('Apply plan'),
            subtitle: const Text('Mark the Steps of a saved Interval plan on this Run'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ApplyPlanPage(store: widget.store, runId: c.id, track: t))),
          ),
        ]),
      if (chart != null && summary!.rows.isEmpty) chart, // a Run with Laps: the bars are its Laps
      if (laps.isNotEmpty) ValueListenableBuilder(valueListenable: _selected, builder: (context, sel, _) => TileGroup(title: 'Laps', children: [
        for (final (i, l) in laps.indexed)
          ListTile(
            dense: true,
            selected: summary!.rows.isEmpty && i == sel,
            leading: SizedBox(width: 56, child: Text('Lap ${l.index}')),
            title: Text(l.distanceM == null ? formatDuration(l.durationSec) : '${formatDuration(l.durationSec)} · ${(l.distanceM! / 1000).toStringAsFixed(2)} km'),
            trailing: Text(l.paceSecPerKm == null ? '' : '${formatPace(l.paceSecPerKm!)} /km'),
          ),
      ])),
      ShoePicker(store: widget.store, run: c),
      RunBestEfforts(store: widget.store, runId: c.id),
      MatchedRouteTile(store: widget.store, runId: c.id),
    ]);
  }
}

/// A split's elevation change as "+12 m", "-3 m" or "0 m"; empty without altitude.
String _signedMeters(double? m) => m == null ? '' : '${m.round() > 0 ? '+' : ''}${m.round()} m';

/// A split's pace bar: [share] of the row's width, longer is faster, in the colour of its pace [zone] when it has one.
class _SplitBar extends StatelessWidget {
  const _SplitBar(this.share, {this.zone});

  final double share;
  final int? zone;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: share.clamp(0.0, 1.0),
          child: Container(height: 8, decoration: BoxDecoration(color: zone == null ? Theme.of(context).colorScheme.primary : paceZoneColors[zone! - 1], borderRadius: BorderRadius.circular(4))),
        ),
      );
}

List<LatLng> _positions(Track t) {
  final lat = t.lat, lon = t.lon;
  if (lat == null || lon == null) return const [];
  return [for (var i = 0; i < lat.length && i < lon.length; i++) if (lat[i] != null && lon[i] != null) LatLng(lat[i]!, lon[i]!)];
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 112,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ]),
      );
}

/// The one OpenStreetMap tile layer every map uses.
/// OSM tile policy: identify the app. The generic name is deliberate; no personal details go in the user agent.
TileLayer osmTileLayer() => TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'timburr');

/// The OpenStreetMap credit that goes on every map, linking to the copyright page.
Widget osmAttribution() => SimpleAttributionWidget(
    source: const Text('OpenStreetMap') /* the widget adds "flutter_map | © " */,
    onTap: () => unawaited(launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'), mode: LaunchMode.externalApplication)));

/// OpenStreetMap tiles (cached on the phone by flutter_map) under the route, with the start and finish marked.
class RunMap extends StatelessWidget {
  const RunMap(this.points, {super.key});

  final List<LatLng> points;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    Widget pin(Color c, IconData icon) => Container(
          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          child: Icon(icon, color: Colors.white, size: 16),
        );
    return SizedBox(
      height: 280,
      child: FlutterMap(
        options: MapOptions(
          initialCameraFit: CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(40)),
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.doubleTapZoom),
        ),
        children: [
          osmTileLayer(),
          PolylineLayer(polylines: [Polyline(points: points, color: color, strokeWidth: 4, borderColor: Colors.black54, borderStrokeWidth: 1)]),
          MarkerLayer(markers: [
            Marker(point: points.first, width: 24, height: 24, child: pin(Colors.green, Icons.play_arrow)),
            Marker(point: points.last, width: 24, height: 24, child: pin(Colors.red, Icons.flag)),
          ]),
          osmAttribution(),
        ],
      ),
    );
  }
}

/// Line over distance in km. Pace is drawn negated so faster is higher, and labelled back as m:ss. [repSpansKm] are shaded behind the line.
/// [gap]: the grade-adjusted pace, drawn as a second, thinner line on the pace chart, with a legend; empty without altitude.
class _MetricChart extends StatelessWidget {
  const _MetricChart(this.points, this.metric, {this.repSpansKm = const [], this.gap = const []});

  final List<(double, double)> points;
  final RunMetric metric;
  final List<(double, double)> repSpansKm;
  final List<(double, double)> gap;

  @override
  Widget build(BuildContext context) {
    final pace = metric == RunMetric.pace;
    String label(double y) => pace ? formatPace(-y) : y.round().toString();
    // A round km step giving at most about four labels, so they never run into each other.
    final kmStep = [0.5, 1.0, 2.0, 5.0, 10.0].firstWhere((s) => points.last.$1 / s <= 4, orElse: () => 20.0);
    final scheme = Theme.of(context).colorScheme;
    Widget key(Color c, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 16, height: 3, color: c),
          const SizedBox(width: 6),
          Text(text, style: Theme.of(context).textTheme.bodySmall),
        ]);
    final chart = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 24, 8),
      child: AspectRatio(
        aspectRatio: 1.5,
        child: LineChart(LineChartData(
          gridData: const FlGridData(drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          rangeAnnotations: RangeAnnotations(verticalRangeAnnotations: [
            // Kept inside the line's km range (the pace line starts 100 m in), so the shading never spills past the line's ends.
            for (final (a, b) in repSpansKm)
              if (min(b, points.last.$1) > max(a, points.first.$1))
                VerticalRangeAnnotation(x1: max(a, points.first.$1), x2: min(b, points.last.$1), color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15)),
          ]),
          lineTouchData: LineTouchData(touchTooltipData: LineTouchTooltipData(getTooltipItems: (spots) => [
                for (final s in spots) LineTooltipItem('${s.barIndex == 1 ? 'GAP ' : ''}${label(s.y)} at ${s.x.toStringAsFixed(2)} km', const TextStyle(color: Colors.white)),
              ])),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            bottomTitles: AxisTitles(sideTitles: axisTitles(reservedSize: 24, interval: kmStep, label: (x) => '${x.toStringAsFixed(x == x.roundToDouble() ? 0 : 1)} km')),
            leftTitles: AxisTitles(sideTitles: axisTitles(reservedSize: 44, label: label)),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final (x, y) in points) FlSpot(x, pace ? -y : y)],
              color: Theme.of(context).colorScheme.primary,
              barWidth: 2.5,
              dotData: const FlDotData(show: false),
              isCurved: false,
            ),
            if (gap.isNotEmpty)
              LineChartBarData(
                spots: [for (final (x, y) in gap) FlSpot(x, -y)],
                color: scheme.tertiary,
                barWidth: 1.5,
                dotData: const FlDotData(show: false),
                isCurved: false,
              ),
          ],
        )),
      ),
    );
    if (gap.isEmpty) return chart;
    return Column(children: [
      chart,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Wrap(spacing: 16, children: [key(scheme.primary, 'Pace'), key(scheme.tertiary, 'Grade-adjusted pace')]),
      ),
    ]);
  }
}
