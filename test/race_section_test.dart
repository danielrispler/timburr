import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/cardio.dart';
import 'package:timburr/data/db.dart';
import 'package:timburr/data/recording.dart';
import 'package:timburr/data/track.dart';
import 'package:timburr/ui/running/race_predictor.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  /// Progress's race section after a Run of [km] km at 4 m/s 10 days ago.
  Future<void> show(WidgetTester tester, double km) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDb(NativeDatabase.memory());
    addTearDown(db.close);
    final store = CardioStore(db);
    final end = (km * 250).round();
    final t = Track(time: [for (var i = 0; i <= end; i++) i], distance: [for (var i = 0; i <= end; i++) i * 4.0]);
    await tester.runAsync(() => store.ingest(Recording(source: 'file', type: 'run', start: DateTime.now().subtract(const Duration(days: 10)), elapsedSec: end, externalId: 'a', distanceKm: km, track: t)));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: RaceSection(store: store, runs: store.watchAll())))));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1)); // drift closes its stream with a zero timer
  }

  testWidgets('the current pace zones show with their ranges next to the race predictions', (tester) async {
    await show(tester, 5.1); // 5 km in 20:50 predicts 10 km in 43:26: threshold 4:21 /km
    expect(find.text('Race predictions'), findsOneWidget);
    expect(find.text('Zone 1 · Recovery'), findsOneWidget);
    expect(find.text('5:36 /km or slower'), findsOneWidget); // 129% of 4:21
    expect(find.text('Zone 6 · Anaerobic'), findsOneWidget);
    expect(find.text('faster than 3:55 /km'), findsOneWidget); // 90%
    await close(tester);
  });

  testWidgets('with Best efforts but no 10 km prediction, the section says why there are no pace zones', (tester) async {
    await show(tester, 1.7); // a mile predicts only the 5 km
    expect(find.text('Race predictions'), findsOneWidget);
    expect(find.textContaining('No pace zones yet.'), findsOneWidget);
    await close(tester);
  });
}
