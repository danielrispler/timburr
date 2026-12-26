import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/cardio.dart';
import 'package:timburr/data/db.dart';
import 'package:timburr/data/recording.dart';
import 'package:timburr/data/track.dart';
import 'package:timburr/ui/cardio/run_page.dart';
import 'package:timburr/ui/cardio/share_run.dart';
import 'package:timburr/ui/core/theme.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('share'), shared = <Map>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
  messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
    shared.add(call.arguments as Map);
    return 'com.whatsapp';
  });
  setUp(shared.clear);
  tearDownAll(() => dir.deleteSync(recursive: true));

  // The real font: the test one is wide enough to overflow the map credit.
  setUpAll(() async {
    final font = FontLoader('GoogleSans');
    for (final w in [400, 500]) {
      font.addFont(rootBundle.load('assets/fonts/GoogleSans-$w.ttf'));
    }
    await font.load();
  });

  /// Lets the database, the export isolate and the picture finish: until [done], at most 5 s.
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool shows(Finder f) => f.evaluate().isNotEmpty;

  /// Opens the Run page of a 2.1 km Run and its Share sheet.
  Future<void> openShare(WidgetTester tester, {bool gps = true}) async {
    tester.view.physicalSize = const Size(412, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDb(NativeDatabase.memory());
    addTearDown(db.close);
    final store = CardioStore(db);
    final id = await tester.runAsync(() async => (await store.ingest(Recording(
          source: 'file',
          type: 'run',
          start: DateTime(2026, 11, 10, 7),
          elapsedSec: 699,
          externalId: 'a',
          distanceKm: 2.1,
          notes: 'knee hurt',
          track: Track(
            time: [for (var i = 0; i < 700; i++) i],
            distance: [for (var i = 0; i < 700; i++) i * 3.0],
            lat: gps ? [for (var i = 0; i < 700; i++) 32.0 + i * 0.00003] : null,
            lon: gps ? [for (var i = 0; i < 700; i++) 34.8] : null,
            hr: [for (var i = 0; i < 700; i++) 150],
          ),
        ))).id!);
    await tester.pumpWidget(MaterialApp(theme: buildDarkTheme(), home: RunPage(store: store, id: id!)));
    await settle(tester, () => shows(find.text('Splits')));
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1)); // drift closes its stream with a zero timer
  }

  Finder onCard(Finder f) => find.descendant(of: find.byType(RunShareCard), matching: f);

  testWidgets('Picture previews the Run without its notes and shares it as a 1080 px wide PNG', (tester) async {
    await openShare(tester);
    await tester.tap(find.text('Picture'));
    await settle(tester, () => shows(find.byType(RunShareCard)));
    expect(onCard(find.byType(FlutterMap)), findsOneWidget);
    expect(onCard(find.text('OpenStreetMap')), findsOneWidget); // the credit is part of the picture
    for (final s in ['Morning run', '2.10 km', '5:33 /km', 'Moving time', 'Heart rate zones']) {
      expect(onCard(find.text(s)), findsOneWidget, reason: s);
    }
    expect(onCard(find.textContaining('Splits', findRichText: true)), findsOneWidget);
    expect(onCard(find.text('-')), findsNothing); // a number the Run lacks is left out
    expect(onCard(find.text('knee hurt')), findsNothing);

    await tester.tap(find.text('Share'));
    await settle(tester, () => shared.isNotEmpty);
    final path = (shared.single['paths'] as List).single as String;
    expect(path, endsWith('/timburr-run-2026-11-10.png'));
    expect(shared.single['mimeTypes'], ['image/png']);
    final png = File(path).readAsBytesSync();
    expect(ByteData.sublistView(png).getUint32(16), 1080); // the width in the PNG header
    await close(tester);
  });

  testWidgets('Show map off leaves the map out; a Run without a route has no switch', (tester) async {
    await openShare(tester);
    await tester.tap(find.text('Picture'));
    await settle(tester, () => shows(find.byType(RunShareCard)));
    await tester.tap(find.text('Show map'));
    await tester.pump();
    expect(onCard(find.byType(FlutterMap)), findsNothing);
    expect(onCard(find.text('2.10 km')), findsOneWidget);
    await close(tester);

    await openShare(tester, gps: false);
    await tester.tap(find.text('Picture'));
    await settle(tester, () => shows(find.byType(RunShareCard)));
    expect(find.text('Show map'), findsNothing);
    expect(onCard(find.text('2.10 km')), findsOneWidget);
    await close(tester);
  });

  testWidgets('JSON file shares the Run in the import format', (tester) async {
    await openShare(tester);
    await tester.tap(find.text('JSON file'));
    await settle(tester, () => shared.isNotEmpty);
    final path = (shared.single['paths'] as List).single as String;
    expect(path, endsWith('/timburr-run-2026-11-10.json'));
    expect(shared.single['mimeTypes'], ['application/json']);
    final doc = jsonDecode(File(path).readAsStringSync()) as Map;
    expect((doc['cardio'] as List).single['notes'], 'knee hurt');
    await close(tester);
  });
}
