import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/cardio.dart';
import 'package:timburr/data/catalog.dart';
import 'package:timburr/data/db.dart';
import 'package:timburr/data/importer.dart';
import 'package:timburr/data/intervals.dart';
import 'package:timburr/data/recording.dart';
import 'package:timburr/data/track.dart';

/// 2.1 km at 3 m/s with a route, 150 bpm and a steady climb.
Track _track({List<int>? laps, List<StepMark>? steps}) => Track(
      time: [for (var i = 0; i <= 700; i++) i],
      distance: [for (var i = 0; i <= 700; i++) i * 3.0],
      lat: [for (var i = 0; i <= 700; i++) 32.0 + i * 0.00003],
      lon: [for (var i = 0; i <= 700; i++) 34.8],
      hr: [for (var i = 0; i <= 700; i++) 150],
      altitude: [for (var i = 0; i <= 700; i++) 20 + i * 0.01],
      laps: laps,
      steps: steps,
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDb db;
  late CardioStore store;
  setUp(() => store = CardioStore(db = AppDb(NativeDatabase.memory())));
  tearDown(() => db.close());
  Importer importer(AppDb db) => Importer(db, Catalog(db, () async => '[]'));

  Future<String> add({Track? track, IntervalPlan? plan, DateTime? start}) async => (await store.ingest(Recording(
        source: 'recorded',
        type: plan == null ? 'run' : 'interval',
        start: start ?? DateTime(2026, 11, 10, 7),
        elapsedSec: 720,
        movingSec: 700,
        externalId: '${start ?? 'a'}',
        distanceKm: 2.1,
        avgHr: 150,
        maxHr: 171,
        avgCadence: 161.44,
        calories: 150,
        track: track,
        plan: plan,
      ))).id!;

  test('one Run exports as a valid import document with its numbers, splits, zones and laps, and no positions', () async {
    final id = await add(track: _track(laps: [300]));
    await store.edit(id, {'title': 'Easy one', 'rpe': 4});
    final json = await store.exportJson(id);
    expect(json, isNot(contains('34.8'))); // never where the Run was
    final doc = jsonDecode(json) as Map;
    expect(validateImport(doc), isEmpty);
    final c = (doc['cardio'] as List).single as Map;
    expect({...c}..remove('analysis'), {
      'type': 'run', 'date': '2026-11-10T07:00', 'title': 'Easy one', 'distanceKm': 2.1, 'durationSec': 700, 'elapsedSec': 720, //
      'avgHr': 150, 'maxHr': 171, 'avgCadence': 161.4, 'elevationGainM': 7.0, 'calories': 150, 'rpe': 4,
    });
    final a = c['analysis'] as Map;
    expect(a['paceSecPerKm'], 333);
    expect(a['splits'][0], {'km': 1, 'distanceKm': 1.0, 'durationSec': 333, 'paceSecPerKm': 333, 'avgHr': 150, 'elevationM': 3.3});
    expect(a['hrZones'], {'maxHr': 190, 'sec': [0, 0, 700, 0, 0]});
    expect(a['laps'], [
      {'lap': 1, 'distanceKm': 0.9, 'durationSec': 300, 'paceSecPerKm': 333},
      {'lap': 2, 'distanceKm': 1.2, 'durationSec': 400, 'paceSecPerKm': 333},
    ]);
    expect(a.containsKey('steps'), isFalse);
    expect(a.containsKey('paceZones'), isFalse); // no 10 km prediction before it
  });

  test('an Interval run exports its plan and Steps with their Target pace', () async {
    final plan = IntervalPlan(name: '2 x 600', items: [PlanRepeat('r', 2, [const PlanStep('a', StepKind.rep, StepTarget.meters(600), pace: 330), const PlanStep('b', StepKind.recovery, StepTarget.time(100))])]);
    StepMark m(StepKind k, int from, int to) => StepMark(k, from, to, to - from, (to - from) * 3.0);
    final id = await add(plan: plan, track: _track(steps: [m(StepKind.rep, 0, 200), m(StepKind.recovery, 200, 300), m(StepKind.rep, 300, 500), m(StepKind.recovery, 500, 700)]));
    final a = jsonDecode(await store.exportJson(id))['cardio'][0]['analysis'];
    expect(a['plan'], '2 x 600');
    expect(a['onTargetPct'], 100);
    expect(a['steps'][0], {'label': 'Rep 1', 'kind': 'rep', 'distanceKm': 0.6, 'durationSec': 200, 'paceSecPerKm': 333, 'targetPaceSecPerKm': 330, 'avgHr': 150});
    expect([for (final s in a['steps']) s['label']], ['Rep 1', 'Recovery', 'Rep 2', 'Recovery']);
  });

  test('the Settings export has the same entry per Run, and importing it keeps every number but the analysis', () async {
    final id = await add(track: _track());
    await add(start: DateTime(2026, 11, 12, 7)); // no track: no analysis
    final doc = jsonDecode(await importer(db).export()) as Map;
    expect(doc['cardio'][0], jsonDecode(await store.exportJson(id))['cardio'][0]);
    expect([for (final c in doc['cardio']) c.containsKey('analysis')], [true, false]);

    final fresh = AppDb(NativeDatabase.memory());
    addTearDown(fresh.close);
    await importer(fresh).save(doc);
    final again = jsonDecode(await importer(fresh).export()) as Map;
    (doc['cardio'][0] as Map).remove('analysis');
    expect(again, doc);
  });

  test('a wrong optional number is named by path', () {
    final errors = validateImport({
      'version': 1,
      'cardio': [
        {'type': 'run', 'date': '2026-11-10T07:00', 'distanceKm': 2, 'durationSec': 700, 'title': 5, 'elapsedSec': 0, 'maxHr': 0, 'avgCadence': 10000, 'elevationGainM': -1, 'calories': 1.5},
      ],
    });
    expect([for (final e in errors) e.split(':').first], [for (final f in ['elapsedSec', 'maxHr', 'avgCadence', 'elevationGainM', 'calories', 'title']) 'cardio[0].$f']);
  });
}
