import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/cardio.dart';
import 'package:timburr/data/db.dart';
import 'package:timburr/data/intervals.dart';
import 'package:timburr/data/recording.dart';
import 'package:timburr/data/track.dart';
import 'package:timburr/ui/cardio/run_page.dart';

Track track({bool gps = true, bool hr = true, bool alt = false, List<int>? laps}) => Track(
      laps: laps,
      time: [for (var i = 0; i < 700; i++) i],
      distance: [for (var i = 0; i < 700; i++) i * 3.0],
      lat: gps ? [for (var i = 0; i < 700; i++) 32.0 + i * 0.00003] : null,
      lon: gps ? [for (var i = 0; i < 700; i++) 34.8] : null,
      hr: hr ? [for (var i = 0; i < 700; i++) 150] : null,
      altitude: alt ? [for (var i = 0; i < 700; i++) 20 + i * 0.01] : null, // climbs 7 m, 3.3 m per km
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_map caches tiles in the app cache directory.
  final cache = Directory.systemTemp.createTempSync('tiles');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => cache.path);

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1)); // drift closes its stream with a zero timer
  }

  /// [earlier5k]: a 5.1 km Run at 4 m/s 20 days before, whose 5 km Best effort sets the pace zones.
  Future<void> show(WidgetTester tester, {required bool gps, bool hr = true, bool alt = false, List<int>? laps, bool earlier5k = false, double? cadence}) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDb(NativeDatabase.memory());
    addTearDown(db.close);
    final store = CardioStore(db);
    if (earlier5k) {
      final far = Track(time: [for (var i = 0; i <= 1275; i++) i], distance: [for (var i = 0; i <= 1275; i++) i * 4.0]);
      await tester.runAsync(() => store.ingest(Recording(source: 'file', type: 'run', start: DateTime(2026, 10, 21, 7), elapsedSec: 1275, externalId: 'b', distanceKm: 5.1, track: far)));
    }
    final id = await tester.runAsync(() async => (await store.ingest(Recording(source: 'file', type: 'run', start: DateTime(2026, 11, 10, 7), elapsedSec: 699, externalId: 'a', distanceKm: 2.1, avgCadence: cadence, track: track(gps: gps, hr: hr, alt: alt, laps: laps)))).id!);
    await tester.pumpWidget(MaterialApp(home: RunPage(store: store, id: id!)));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a Run with altitude shows its grade-adjusted pace and a second line on the pace chart; one without shows neither', (tester) async {
    int lines() => tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData.length;
    await show(tester, gps: true, alt: true);
    expect(find.text('GAP'), findsOneWidget);
    expect(find.text('5:27 /km'), findsOneWidget); // a 5:33 pace: 3.3 m up per km is worth about 6 s/km (Minetti et al. 2002)
    expect(lines(), 2);
    await close(tester);
    await show(tester, gps: true);
    expect(find.text('GAP'), findsNothing);
    expect(lines(), 1);
    await close(tester);
  });

  testWidgets('a Run with a route shows the map, its credit, stats and splits', (tester) async {
    await show(tester, gps: true);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('OpenStreetMap'), findsOneWidget);
    expect(find.text('Morning run'), findsOneWidget);
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.text('Walking time'), findsOneWidget);
    expect(find.text('km 1'), findsOneWidget);
    expect(find.text('Heart rate'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Run with altitude shows descent, min and max and each split\'s elevation; one without shows - and no elevation', (tester) async {
    await show(tester, gps: true, alt: true);
    expect(find.text('Descent'), findsOneWidget);
    expect(find.text('Min elevation'), findsOneWidget);
    expect(find.text('27 m'), findsOneWidget); // max
    expect(find.text('+3 m'), findsNWidgets(2)); // km 1 and km 2
    await close(tester);
    await show(tester, gps: true);
    expect(find.text('Descent'), findsOneWidget);
    expect(find.text('+3 m'), findsNothing);
    expect(find.text('km 1'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Run with Lap marks lists its laps, one without lists none', (tester) async {
    await show(tester, gps: true, laps: [200, 450]);
    expect(find.text('Laps'), findsOneWidget);
    expect(find.text('Lap 1'), findsOneWidget);
    expect(find.text('Lap 3'), findsOneWidget);
    expect(find.text('3:20 · 0.60 km'), findsOneWidget);
    await close(tester);
    await show(tester, gps: true);
    expect(find.text('Laps'), findsNothing);
    await close(tester);
  });

  testWidgets('a Run with cadence shows it in steps a minute, one without shows -', (tester) async {
    await show(tester, gps: true, cadence: 161.4);
    expect(find.text('Avg cadence'), findsOneWidget);
    expect(find.text('161 spm'), findsOneWidget);
    await close(tester);
    await show(tester, gps: true);
    expect(find.text('Avg cadence'), findsOneWidget);
    expect(find.text('161 spm'), findsNothing);
    expect(find.descendant(of: find.ancestor(of: find.text('Avg cadence'), matching: find.byType(Column)).first, matching: find.text('-')), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Run with a route has a Replay button; a build without a Mapbox token says so instead of a blank map', (tester) async {
    await show(tester, gps: true);
    await tester.tap(find.text('Replay'));
    await tester.pumpAndSettle();
    expect(find.text('This build has no Mapbox token, so the replay map can\'t load.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Run without a route has the same page and no map', (tester) async {
    await show(tester, gps: false);
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Replay'), findsNothing);
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.text('km 1'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Run with heart rate shows the zone bar, a Run without hides it', (tester) async {
    await show(tester, gps: true); // 150 bpm of the default Max HR 190 is zone 4
    expect(find.text('Heart rate zones'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('35'), findsOneWidget); // Relative Effort: 699 s in zone 3 = 11.65 min x 3
    await close(tester);
    await show(tester, gps: true, hr: false);
    expect(find.text('Heart rate zones'), findsNothing);
    expect(find.text('Relative Effort'), findsOneWidget);
    expect(find.text('35'), findsNothing); // no HR, no score
    await close(tester);
  });

  testWidgets('a Run shows its time in pace zone from an earlier 5 km, or says why it has no pace zones', (tester) async {
    await show(tester, gps: true, hr: false, earlier5k: true); // threshold 4:21 /km from 5 km in 20:50; 5:33 /km is Zone 2
    expect(find.text('Pace zones'), findsOneWidget);
    expect(find.text('Z6'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.textContaining('Threshold 4:21 /km'), findsOneWidget);
    await close(tester);
    await show(tester, gps: true, hr: false);
    expect(find.text('Pace zones'), findsOneWidget);
    expect(find.textContaining('No pace zones for this Run.'), findsOneWidget);
    expect(find.text('Z6'), findsNothing);
    await close(tester);
  });

  testWidgets('openRun from a tab keeps the bottom bar', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDb(NativeDatabase.memory());
    addTearDown(db.close);
    final store = CardioStore(db);
    final id = await tester.runAsync(() async => (await store.ingest(Recording(source: 'file', type: 'run', start: DateTime(2026, 11, 10, 7), elapsedSec: 699, externalId: 'a', distanceKm: 2.1, track: track(gps: false)))).id!);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: const Text('bottom bar'),
        body: Navigator(onGenerateRoute: (_) => MaterialPageRoute(builder: (context) => TextButton(onPressed: () => openRun(context, store, id!), child: const Text('open')))),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.text('bottom bar'), findsOneWidget);
    await close(tester);
  });

  /// An Interval run of warm-up, two rounds of rep 2:00 and recovery 1:00, and cool-down, at 3 m/s and 150 bpm, on its Run page.
  /// [plan]: its copy of the plan; none is a free run.
  Future<void> showInterval(WidgetTester tester, {IntervalPlan? plan}) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDb(NativeDatabase.memory());
    addTearDown(db.close);
    final store = CardioStore(db);
    StepMark m(StepKind k, int start, int end) => StepMark(k, start, end, end - start, (end - start) * 3.0);
    final t = track();
    final steps = [m(StepKind.warmup, 0, 100), m(StepKind.rep, 100, 220), m(StepKind.recovery, 220, 280), m(StepKind.rep, 280, 400), m(StepKind.recovery, 400, 460), m(StepKind.cooldown, 460, 699)];
    final id = await tester.runAsync(() async => (await store.ingest(Recording(source: 'file', type: 'interval', start: DateTime(2026, 11, 10, 7), elapsedSec: 699, externalId: 'a', distanceKm: 2.1,
        plan: plan, track: Track(time: t.time, distance: t.distance, lat: t.lat, lon: t.lon, hr: t.hr, steps: steps)))).id!);
    await tester.pumpWidget(MaterialApp(home: RunPage(store: store, id: id!)));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('an Interval run\'s Steps section opens with the totals of each Step kind', (tester) async {
    await showInterval(tester);
    expect(find.text('Steps'), findsOneWidget);
    expect(find.text('Reps'), findsNWidgets(2)); // its totals row and the filter
    expect(find.text('2 · 0.72 km · 4:00 · 5:33 /km'), findsOneWidget); // 240 s over 720 m
    expect(find.text('Fastest: Rep 1 · 5:33 /km'), findsOneWidget);
    expect(find.text('Recoveries'), findsNWidgets(2));
    expect(find.text('2 · 0.36 km · 2:00 · 5:33 /km'), findsOneWidget);
    expect(find.text('Warm-up'), findsNWidgets(2)); // its totals row, then its own row
    expect(find.text('Cool-down'), findsNWidgets(2));
    expect(find.text('Rep 2'), findsOneWidget); // the Steps themselves follow
    expect(find.textContaining('Round'), findsNothing); // a free Interval run is flat
    await close(tester);
  });

  testWidgets('the Steps table has a column per value, HR zone included, and the filter shows only Reps or only Recoveries', (tester) async {
    await showInterval(tester);
    final filter = find.byKey(const Key('steps-filter'));
    void counts(Map<String, int> n) => n.forEach((text, c) => expect(find.text(text), findsNWidgets(c), reason: text));
    final rep1 = find.byKey(const Key('step-row-1')); // the Steps in running order: Warm-up, Rep 1, Recovery, Rep 2, Recovery, Cool-down
    expect(find.text('Zone'), findsOneWidget); // the table's header
    for (final cell in ['Rep 1', '2:00', '0.36', '5:33', '150', 'Z3']) { // Z3: 150 bpm of the default Max HR 190
      expect(find.descendant(of: rep1, matching: find.text(cell)), findsOneWidget);
    }
    counts({'Warm-up': 2, 'Rep 2': 1, 'Recovery': 2}); // Warm-up: its total and its row

    await tester.tap(find.descendant(of: filter, matching: find.text('Reps')));
    await tester.pump();
    counts({'Rep 1': 1, 'Rep 2': 1, 'Recovery': 0, 'Warm-up': 0, 'Cool-down': 0});
    expect(find.text('2 · 0.72 km · 4:00 · 5:33 /km'), findsOneWidget); // the Reps total stays
    expect(find.text('2 · 0.36 km · 2:00 · 5:33 /km'), findsNothing); // the Recoveries total goes

    await tester.tap(find.descendant(of: filter, matching: find.text('Recoveries')));
    await tester.pump();
    counts({'Rep 1': 0, 'Recovery': 2, 'Warm-up': 0});
    expect(find.text('2 · 0.36 km · 2:00 · 5:33 /km'), findsOneWidget);

    await tester.tap(find.descendant(of: filter, matching: find.text('All')));
    await tester.pump();
    counts({'Rep 1': 1, 'Recovery': 2, 'Warm-up': 2});
    await close(tester);
  });

  /// Taps the Steps chart [sec] seconds into a run of [total] seconds, low enough to hit any bar.
  Future<void> tapChart(WidgetTester tester, int sec, int total) async {
    final chart = find.byKey(const Key('steps-chart'));
    await tester.ensureVisible(chart);
    final r = tester.getRect(chart);
    await tester.tapAt(Offset(r.left + r.width * sec / total, r.bottom - 2));
    await tester.pump();
  }

  testWidgets('tapping a bar of the Steps chart shows its header and selects its row in the Steps table', (tester) async {
    await showInterval(tester);
    expect(find.text('Tap a bar'), findsOneWidget);
    expect(find.byKey(const Key('selected-step')), findsNothing);
    await tapChart(tester, 340, 699); // Rep 2 runs 280-400
    expect(find.text('Rep 2 · 5:33 /km · 150 bpm'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('selected-step')), matching: find.byKey(const Key('step-row-3'))), findsOneWidget);
    await tapChart(tester, 50, 699);
    expect(find.text('Warm-up · 5:33 /km · 150 bpm'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('selected-step')), matching: find.byKey(const Key('step-row-0'))), findsOneWidget);
    await close(tester);
  });

  testWidgets('a Run with Laps gets the Steps chart from its Laps, and a tapped bar selects its Lap', (tester) async {
    await show(tester, gps: true, laps: [200, 450]);
    await tapChart(tester, 300, 699); // Lap 2 runs 200-450
    expect(find.text('Lap 2 · 5:33 /km · 150 bpm'), findsOneWidget);
    final lap2 = tester.widget<ListTile>(find.ancestor(of: find.text('Lap 2'), matching: find.byType(ListTile)));
    expect(lap2.selected, isTrue);
    await close(tester);
    await show(tester, gps: true);
    expect(find.byKey(const Key('steps-chart')), findsNothing); // no Laps, no Steps: no chart
    await close(tester);
  });

  testWidgets('with pace zones, each split shows its zone and a tapped bar adds its zone to the header; without, neither', (tester) async {
    Finder splitZone(String split) => find.descendant(of: find.ancestor(of: find.text(split), matching: find.byType(ListTile)), matching: find.byKey(const Key('split-zone')));
    await show(tester, gps: true, earlier5k: true, laps: [200, 450]); // threshold 4:21 /km; 5:33 /km is Zone 2
    expect(tester.widget<Text>(find.descendant(of: splitZone('km 1'), matching: find.byType(Text))).data, 'Z2');
    expect(splitZone('km 2'), findsOneWidget);
    await tapChart(tester, 300, 699);
    expect(find.text('Lap 2 · 5:33 /km · Zone 2 · Endurance · 150 bpm'), findsOneWidget);
    await close(tester);
    await show(tester, gps: true, laps: [200, 450]);
    expect(splitZone('km 1'), findsNothing);
    await tapChart(tester, 300, 699);
    expect(find.text('Lap 2 · 5:33 /km · 150 bpm'), findsOneWidget);
    await close(tester);
  });

  testWidgets("each rep with a Target pace shows it and how far off it was, and the Reps total the on-target %; a free run shows neither", (tester) async {
    // The reps run at 5:33 /km: 3 s off the first rep's 5:30, 13 s off the second's 5:20.
    await showInterval(tester, plan: IntervalPlan(name: 'Two', items: [
      const PlanStep('w', StepKind.warmup, null),
      const PlanStep('r1', StepKind.rep, StepTarget.time(120), pace: 330),
      const PlanStep('c', StepKind.recovery, StepTarget.time(60)),
      const PlanStep('r2', StepKind.rep, StepTarget.time(120), pace: 320),
      const PlanStep('c2', StepKind.recovery, StepTarget.time(60)),
    ]));
    expect(find.descendant(of: find.byKey(const Key('step-row-1')), matching: find.text('Target 5:30 /km · 3 s slow')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('step-row-3')), matching: find.text('Target 5:20 /km · 13 s slow')), findsOneWidget);
    expect(find.textContaining('Target'), findsNWidgets(2)); // the recoveries and the warm-up have no Target pace
    expect(find.textContaining('On target: 50% of reps'), findsOneWidget); // under the fastest rep
    await close(tester);

    await showInterval(tester);
    expect(find.textContaining('Target'), findsNothing);
    expect(find.textContaining('On target'), findsNothing);
    await close(tester);
  });

  testWidgets('Apply plan lays a saved plan over a plain Run from the warm-up end, with a preview before saving', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDb(NativeDatabase.memory());
    addTearDown(db.close);
    final store = CardioStore(db);
    final id = await tester.runAsync(() async {
      await store.intervals.add(IntervalPlan(name: 'Ladder', items: [
        const PlanStep('w', StepKind.warmup, null),
        PlanRepeat('x', 2, [const PlanStep('r', StepKind.rep, StepTarget.time(120)), const PlanStep('c', StepKind.recovery, StepTarget.time(60))]),
      ]));
      await store.intervals.add(IntervalPlan(name: 'Open', items: [const PlanStep('r', StepKind.rep, StepTarget.time(60)), const PlanStep('c', StepKind.recovery, null), const PlanStep('r2', StepKind.rep, StepTarget.time(60))]));
      return (await store.ingest(Recording(source: 'file', type: 'run', start: DateTime(2026, 11, 10, 7), elapsedSec: 699, externalId: 'a', distanceKm: 2.1, track: track(gps: false)))).id!;
    });
    await tester.pumpWidget(MaterialApp(home: RunPage(store: store, id: id!)));
    Future<void> settle() async {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    await settle();
    expect(find.text('Steps'), findsNothing); // a plain Run has no Steps section
    await tester.tap(find.text('Apply plan'));
    await settle();
    expect(find.text('Open'), findsNothing); // an open Step after the first: it cannot be laid over a track
    await tester.tap(find.text('Ladder'));
    await settle();
    await tester.enterText(find.byType(TextField), '100');
    await settle();
    expect(find.text('1:00'), findsWidgets); // the warm-up end, as typed
    expect(find.text('Rep 2'), findsOneWidget);
    expect(find.textContaining('0.36 km · 2:00'), findsNWidgets(2)); // each rep: 120 s at 3 m/s
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 5; i++) {
      await settle(); // the save takes several database round trips
    }
    final run = await tester.runAsync(() => store.watch(id).first);
    expect((run!.type, run.intervalPlan != null), ('interval', true));
    expect(find.text('Steps'), findsOneWidget); // back on the Run page, now with its Steps
    expect(find.text('Apply plan'), findsOneWidget); // and it can be applied again
    expect(find.byKey(const Key('round-1')), findsOneWidget); // its Steps grouped under the Repeat's Rounds: before Rep 1 (row 1) and Rep 2 (row 3)
    expect(find.byKey(const Key('round-3')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('round-3')), matching: find.text('Round 2')), findsOneWidget);
    await close(tester);
  });
}
