import 'dart:isolate';

import 'package:drift/drift.dart';

import 'best_efforts.dart';
import 'cardio.dart';
import 'db.dart';
import 'hr_zones.dart';
import 'interval_store.dart' show planOf;
import 'load.dart';
import 'pace_zones.dart';
import 'run_summary.dart';
import 'settings.dart';
import 'track.dart';

/// `yyyy-MM-ddTHH:mm` in local time, the import format's date shape.
String localMinute(DateTime d) => d.toLocal().toIso8601String().substring(0, 16);

/// [runs] as the `cardio` entries of the import format (docs/import-format.md), each with the [_analysis] of its track.
Future<List<Map<String, Object?>>> runEntries(AppDb db, List<CardioData> runs) async {
  final settings = await SettingsStore(db).watch().first;
  final efforts = await db.watchBestEfforts().first;
  final points = {
    for (final t in await (db.select(db.cardioTracks)..where((t) => t.deletedAt.isNull() & t.cardioId.isIn([for (final c in runs) c.id]))).get()) t.cardioId: t.points,
  };
  return _build([for (final c in runs) (c, points[c.id], paceZonesAt(efforts, c.startedAt))], effectiveMaxHr(settings?.maxHr, settings?.birthYear, DateTime.now()));
}

/// Off the UI thread: every track is unpacked and analysed, which takes a while over all Runs. Top level, so the closure holds only what it can send.
Future<List<Map<String, Object?>>> _build(List<(CardioData, String?, PaceZones?)> runs, int maxHr) => Isolate.run(() => [
      for (final (c, points, zones) in runs)
        {
          'type': c.type,
          'date': localMinute(c.startedAt),
          'title': ?c.title,
          'distanceKm': ?c.distanceKm,
          'durationSec': c.durationSec,
          'elapsedSec': ?c.elapsedSec,
          'avgHr': ?c.avgHr,
          'maxHr': ?c.maxHr,
          'avgCadence': ?_round(c.avgCadence),
          'elevationGainM': ?_round(c.elevationGainM),
          'calories': ?c.calories,
          'inclinePct': ?c.inclinePct,
          'rpe': ?c.rpe,
          'notes': ?c.notes,
          if (points != null) 'analysis': _analysis(c, Track.decode(points), maxHr, zones),
        },
    ]);

/// What the Run page works out from [t], without its positions: an export never says where a Run was.
Map<String, Object?> _analysis(CardioData c, Track t, int maxHr, PaceZones? zones) {
  final plan = planOf(c), pace = paceSecPerKm(c.distanceKm, c.durationSec), load = runLoad(c, t, maxHr);
  final s = summarizeRun(t, maxHr: maxHr, plan: plan, paceZones: zones);
  final hrSec = zoneSeconds(t, maxHr);
  return {
    'paceSecPerKm': ?pace?.round(),
    'gradeAdjustedPaceSecPerKm': ?(pace == null ? null : s.gradeAdjustedPaceSecPerKm(pace)?.round()),
    'walkingSec': ?s.walkingSec,
    'descentM': ?s.elevation?.descent,
    'minElevationM': ?_round(s.elevation?.min),
    'maxElevationM': ?_round(s.elevation?.max),
    if (!load.estimated) 'relativeEffort': load.effort.round(),
    if (hrSec != null) 'hrZones': {'maxHr': maxHr, 'sec': [for (final v in hrSec) v.round()]},
    if (s.paceZoneSec case final sec?) 'paceZones': {'thresholdSecPerKm': zones!.thresholdSecPerKm.round(), 'sec': [for (final v in sec) v.round()]},
    if (s.splits.isNotEmpty)
      'splits': [
        for (final k in s.splits)
          {'km': k.index, 'distanceKm': _km(k.distanceM), 'durationSec': k.seconds.round(), 'paceSecPerKm': k.paceSecPerKm.round(), 'avgHr': ?k.avgHr, 'elevationM': ?_round(k.elevationM)},
      ],
    'plan': ?plan?.name,
    'onTargetPct': ?s.onTargetPct,
    if (s.rows.isNotEmpty)
      'steps': [
        for (final r in s.rows)
          {
            'label': r.label,
            'kind': r.kind.name,
            'distanceKm': _km(r.meters),
            'durationSec': r.sec,
            'paceSecPerKm': ?r.paceSecPerKm?.round(),
            'targetPaceSecPerKm': ?r.targetPaceSecPerKm,
            'avgHr': ?r.avgHr,
          },
      ],
    if (s.laps.isNotEmpty)
      'laps': [
        for (final l in s.laps) {'lap': l.index, 'distanceKm': ?(l.distanceM == null ? null : _km(l.distanceM!)), 'durationSec': l.durationSec, 'paceSecPerKm': ?l.paceSecPerKm?.round()},
      ],
  };
}

double? _round(double? v) => v == null ? null : roundTo(v, 1);
double _km(double meters) => roundTo(meters / 1000, 3);
