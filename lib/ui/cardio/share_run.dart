import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../data/cardio.dart';
import '../../data/db.dart';
import '../../data/error_log.dart';
import '../../data/hr_zones.dart';
import '../../data/interval_store.dart' show planOf;
import '../../data/intervals.dart' show StepKind;
import '../../data/pace_zones.dart';
import '../../data/run_summary.dart';
import '../../data/track.dart';
import '../core/share_file.dart';
import '../core/theme.dart';
import '../running/interval_plans.dart' show showActions;
import 'activity_timer.dart' show activityLabel;
import 'max_hr.dart';
import 'pace_zones.dart' show paceZoneColors;
import 'replay_screen.dart';
import 'run_page.dart';

String _fileName(CardioData c, String ext) => 'timburr-run-${fileDay(c.startedAt.toLocal())}.$ext';

/// Runs [job], and says so when it fails.
Future<void> _try(BuildContext context, Future<void> Function() job) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await job();
  } catch (e, st) {
    reportError('share_run', e, st);
    messenger.showSnackBar(SnackBar(content: Text('Could not share: $e')));
  }
}

/// The Run page's Share: a picture or a JSON file, each through the share sheet, where WhatsApp and the person are picked.
void shareRun(BuildContext context, CardioStore store, CardioData c) => showActions(context, 'Share this Run', [
      (
        icon: Icons.image,
        label: 'Picture',
        danger: false,
        onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => ShareRunPage(store: store, run: c))),
      ),
      (
        icon: Icons.data_object,
        label: 'JSON file',
        danger: false,
        onTap: () => _try(context, () async => shareFile(_fileName(c, 'json'), utf8.encode(await store.exportJson(c.id)), 'application/json')),
      ),
    ]);

/// Shows the picture of [run] before it is shared, with a switch to leave the map out.
class ShareRunPage extends StatefulWidget {
  const ShareRunPage({super.key, required this.store, required this.run});

  final CardioStore store;
  final CardioData run;

  @override
  State<ShareRunPage> createState() => _ShareRunPageState();
}

class _ShareRunPageState extends State<ShareRunPage> {
  final _card = GlobalKey();
  bool _map = true, _busy = false;
  late final Future<(Track?, int, PaceZones?)> _data = _load();

  Future<(Track?, int, PaceZones?)> _load() async {
    final s = await widget.store.settings.watch().first;
    return (
      await widget.store.watchTrack(widget.run.id).first,
      effectiveMaxHr(s?.maxHr, s?.birthYear, DateTime.now()),
      paceZonesAt(await widget.store.watchBestEfforts().first, widget.run.startedAt),
    );
  }

  /// 1080 pixels wide, unless that makes a long Run's picture taller than a phone's GPU can draw.
  Future<void> _share() async {
    setState(() => _busy = true);
    await _try(context, () async {
      final card = _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await card.toImage(pixelRatio: min(1080 / card.size.width, 8000 / card.size.height));
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await shareFile(_fileName(widget.run, 'png'), png!.buffer.asUint8List(), 'image/png');
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _data,
        builder: (context, snap) => Scaffold(
          appBar: AppBar(title: const Text('Share picture')),
          bottomNavigationBar: BottomAction(children: [
            FilledButton.icon(icon: const Icon(Icons.share), label: const Text('Share'), onPressed: snap.hasData && !_busy ? _share : null),
          ]),
          body: switch (snap.data) {
            null => Center(child: snap.hasError ? Text('Could not read this Run: ${snap.error}') : const CircularProgressIndicator()),
            (final track, final maxHr, final zones) => SingleChildScrollView(
                child: Column(children: [
                  if (track != null && trackPositions(track).length >= 2)
                    SwitchListTile(
                      title: const Text('Show map'),
                      subtitle: const Text('It shows where you started and finished'),
                      value: _map,
                      onChanged: (v) => setState(() => _map = v),
                    ),
                  // Laid out at its own width whatever the phone's, then scaled to fit; the picture is taken before the scaling.
                  FittedBox(
                    fit: BoxFit.fitWidth,
                    child: RepaintBoundary(key: _card, child: RunShareCard(run: widget.run, track: track, maxHr: maxHr, paceZones: zones, map: _map)),
                  ),
                ]),
              ),
          },
        ),
      );
}

/// The picture: map, title, every number the Run has, zones, splits, Steps and Laps. No notes: they are Daniel's own. The lists run in two
/// columns, because WhatsApp shrinks a tall picture until its text can't be read.
class RunShareCard extends StatelessWidget {
  const RunShareCard({super.key, required this.run, required this.track, required this.maxHr, required this.paceZones, this.map = true});

  final CardioData run;
  final Track? track;
  final int maxHr;
  final PaceZones? paceZones;
  final bool map;

  static const _width = 480.0, _headline = ['Distance', 'Pace', 'Moving time'];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme, scheme = Theme.of(context).colorScheme;
    final t = track, plan = planOf(run), at = run.startedAt.toLocal();
    final summary = t == null ? null : summarizeRun(t, maxHr: maxHr, plan: plan, paceZones: paceZones);
    final stats = {for (final (label, value) in runStats(run, t, summary, maxHr)) if (value != '-') label: value};
    final positions = t == null || !map ? const [] : trackPositions(t);
    final hrPct = t == null ? null : zonePercents(zoneSeconds(t, maxHr)), pacePct = zonePercents(summary?.paceZoneSec);
    Widget stat(String label, double width, TextStyle? style) => SizedBox(
          width: width,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            Text(stats[label]!, style: style),
          ]),
        );
    return MediaQuery.withNoTextScaling(
      child: Container(
        width: _width,
        color: scheme.surface,
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (positions.length >= 2) IgnorePointer(child: RunMap(trackPositions(t!))), // a still picture: dragging scrolls the page
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titleOf(run), style: text.headlineSmall),
              Text(
                  '${MaterialLocalizations.of(context).formatMediumDate(at)}, ${TimeOfDay.fromDateTime(at).format(context)} · ${activityLabel(run.type)}${plan == null ? '' : ' · ${plan.name}'}',
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              Row(children: [for (final l in _headline) if (stats.containsKey(l)) stat(l, 146, text.headlineSmall?.copyWith(color: scheme.primary))]),
              const SizedBox(height: 12),
              Wrap(runSpacing: 8, children: [for (final l in stats.keys) if (!_headline.contains(l)) stat(l, 110, text.titleMedium)]),
            ]),
          ),
          if (hrPct != null || pacePct != null)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (hrPct != null) Expanded(child: ZonePercentBar(title: 'Heart rate zones', percents: hrPct, colors: zoneColors, note: 'of Max HR $maxHr bpm')),
              if (pacePct != null)
                Expanded(child: ZonePercentBar(title: 'Pace zones', percents: pacePct, colors: paceZoneColors, note: 'Threshold ${formatPace(paceZones!.thresholdSecPerKm)} /km')),
            ]),
          if (summary != null) ...[
            if (summary.splits.isNotEmpty)
              _Columns('Splits', 'min/km${summary.splitElevation ? ' · elevation' : ''}${summary.splits.any((s) => s.avgHr != null) ? ' · bpm' : ''}', [
                for (final s in summary.splits)
                  [
                    _Cell(s.distanceM < 1000 ? (s.distanceM / 1000).toStringAsFixed(2) : '${s.index}', 32),
                    _Cell(formatPace(s.paceSecPerKm), 44, bold: true),
                    Expanded(child: SplitBar(summary.splitBar(s), zone: summary.splitZone(s))),
                    if (summary.splitElevation) _Cell(signedMeters(s.elevationM), 44, end: true),
                    if (s.avgHr != null) _Cell('${s.avgHr}', 32, end: true),
                  ],
              ]),
            if (summary.rows.isNotEmpty)
              _Columns('Steps', 'time · distance · min/km', [
                for (final r in summary.rows)
                  [
                    _Cell(r.label, 66, bold: r.kind == StepKind.rep),
                    _Cell(formatDuration(r.sec), 44),
                    _Cell('${(r.meters / 1000).toStringAsFixed(2)} km', 56),
                    const Spacer(),
                    if (r.paceSecPerKm case final p?) _Cell(formatPace(p), 36, bold: r.kind == StepKind.rep, end: true),
                  ],
              ]),
            if (summary.laps.isNotEmpty)
              _Columns('Laps', 'time · distance · min/km', [
                for (final l in summary.laps)
                  [
                    _Cell('Lap ${l.index}', 56),
                    _Cell(formatDuration(l.durationSec), 56),
                    if (l.distanceM case final m?) _Cell('${(m / 1000).toStringAsFixed(2)} km', 56),
                    const Spacer(),
                    if (l.paceSecPerKm case final p?) _Cell(formatPace(p), 36, end: true),
                  ],
              ]),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text('Timburr', textAlign: TextAlign.end, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ]),
      ),
    );
  }
}

/// [rows] under [title] and what their columns hold ([units]), running down the first of two columns, then the second.
class _Columns extends StatelessWidget {
  const _Columns(this.title, this.units, this.rows);

  final String title, units;
  final List<List<Widget>> rows;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme, scheme = Theme.of(context).colorScheme;
    final half = (rows.length + 1) ~/ 2;
    Widget column(List<List<Widget>> part) => Expanded(child: Column(children: [for (final r in part) SizedBox(height: 22, child: Row(children: r))]));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(TextSpan(text: title, style: text.titleMedium, children: [TextSpan(text: '   $units', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant))])),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [column(rows.sublist(0, half)), const SizedBox(width: 24), column(rows.sublist(half))]),
      ]),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.value, this.width, {this.bold = false, this.end = false});

  final String value;
  final double width;
  final bool bold, end;

  @override
  Widget build(BuildContext context) => SizedBox(
      width: width,
      child: Text(value, maxLines: 1, softWrap: false, textAlign: end ? TextAlign.end : null, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w500 : null)));
}
