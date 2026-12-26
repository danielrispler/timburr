import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/cardio.dart';
import 'package:timburr/data/catalog.dart';
import 'package:timburr/data/db.dart';
import 'package:timburr/data/recap.dart';
import 'package:timburr/data/routines.dart';
import 'package:timburr/data/workouts.dart';
import 'package:timburr/ui/core/theme.dart';
import 'package:timburr/ui/recap/recap_card.dart';
import 'package:timburr/ui/recap/recap_screen.dart';
import 'package:timburr/ui/recap/recap_slides.dart';
import 'package:timburr/ui/routines/start.dart';
import 'package:timburr/ui/stats/stats_screen.dart';

CardioData _run(DateTime at, double km, {String? route}) => CardioData(
    id: '$at', createdAt: at, updatedAt: at, dirty: 0, editedFields: const [], type: 'run', startedAt: at, distanceKm: km, durationSec: 1800, route: route);

YearRecap _recap({bool gym = true, bool runs = true, bool lastYear = true, bool routes = true}) {
  final w = [
    for (var i = 0; i < 3; i++)
      Workout(id: 'w$i', createdAt: DateTime(2026, 10, i + 1), updatedAt: DateTime(2026), dirty: 0, startedAt: DateTime(2026, 10, i + 1, 18), finishedAt: DateTime(2026, 10, i + 1, 19)),
  ];
  return yearRecap(
    2026,
    workouts: gym ? w : [],
    rows: [
      if (gym)
        for (final (i, x) in w.indexed)
          (
            workout: x,
            exerciseId: 'squat',
            set: WorkoutSet(isDrop: false, id: 's$i', createdAt: x.startedAt, updatedAt: x.startedAt, dirty: 0, workoutExerciseId: 'we', setNumber: 1, weightKg: 100.0 + i * 10, reps: 100, done: true),
          ),
    ],
    cardio: [
      if (lastYear) _run(DateTime(2025, 5, 1, 19), 10),
      if (runs)
        for (var d = 1; d <= 6; d++) _run(DateTime(2026, d, 2, 19), 4.0 + d, route: routes ? '32,34;32.01,34.01;32.02,34;32,34' : null),
    ],
    loadType: (_) => 'weighted',
    now: DateTime(2026, 12, 26),
  )!;
}

List<String> _names(YearRecap r) => [for (final s in recapSlides(r, (_) => 'Squat', (_) => 'weighted')) s.name];

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('recap'), shared = <Map>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
  messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
    shared.add(call.arguments as Map);
    return 'com.whatsapp';
  });
  setUp(shared.clear);
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUpAll(() async {
    final font = FontLoader('GoogleSans');
    for (final w in [400, 500]) {
      font.addFont(rootBundle.load('assets/fonts/GoogleSans-$w.ttf'));
    }
    await font.load();
  });

  Future<void> open(WidgetTester tester, YearRecap r, {bool still = false}) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildDarkTheme(),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: still), child: child!),
      home: RecapScreen(recap: r, exerciseName: (_) => 'Squat', loadType: (_) => 'weighted'),
    ));
  }

  const right = Offset(350, 500), left = Offset(40, 500);

  test('a slide without data is left out', () {
    expect(_names(_recap()), ['year', 'race', 'longest', 'runner-type', 'lifted', 'prs', 'evolution', 'card']);
    expect(_names(_recap(gym: false, lastYear: false)), ['year', 'longest', 'runner-type', 'card']);
    expect(_names(_recap(runs: false, lastYear: false)), ['year', 'lifted', 'prs', 'evolution', 'card']);
    expect(_names(_recap(routes: false)), isNot(contains('longest')));
  });

  testWidgets('every slide draws at every moment, on a phone and at the picture size, whatever is missing', (tester) async {
    for (final r in [_recap(), _recap(gym: false, lastYear: false), _recap(runs: false, lastYear: false), _recap(routes: false)]) {
      for (final slide in recapSlides(r, (_) => 'A very long exercise name that goes on for a while', (_) => 'bodyweight')) {
        for (final h in [640.0, 800.0]) {
          for (var i = 0; i <= 8; i++) {
            await tester.pumpWidget(MaterialApp(home: Material(child: Center(child: FittedBox(child: SizedBox(width: 360, height: h, child: slide.build(slide.seconds * i / 8)))))));
            expect(tester.takeException(), null, reason: '${slide.name} at $i/8, $h tall');
          }
        }
      }
    }
  });

  testWidgets('plays by itself to the card and stays there; Watch again starts over', (tester) async {
    await open(tester, _recap());
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('6 routes.'), findsOneWidget);
    for (var i = 0; i < 160 && find.text('Watch again').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Watch again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Night runner'), findsOneWidget);
    await tester.tap(find.text('Watch again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('6 routes.'), findsOneWidget);
  });

  testWidgets('tap right and left move, a hold pauses', (tester) async {
    await open(tester, _recap());
    await tester.tapAt(right);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.textContaining('last year’s you'), findsOneWidget);

    final hold = await tester.startGesture(right);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 60));
    expect(find.textContaining('last year’s you'), findsOneWidget);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300))); // a hold is told by the real clock
    await hold.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('last year’s you'), findsOneWidget);

    await tester.tapAt(left);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('6 routes.'), findsOneWidget);
  });

  testWidgets('with animations off a slide shows its end and waits for a tap', (tester) async {
    await open(tester, _recap(), still: true);
    await tester.pump(const Duration(seconds: 60));
    expect(find.text('Your own legs drew this.'), findsOneWidget);
    await tester.tapAt(right);
    await tester.pump();
    expect(find.text('4.5×'), findsOneWidget); // 45 km against 10
  });

  testWidgets('nothing of the story lies under the navigation bar', (tester) async {
    await open(tester, _recap(), still: true);
    // Daniel's phone: 360 x 780 with a 48 tall three-button bar.
    tester.view.physicalSize = const Size(360, 780);
    tester.view.padding = const FakeViewPadding(top: 34, bottom: 48);
    await tester.pump();
    for (final last in ['Your own legs drew this.', 'We don’t talk about', 'The couch didn’t', 'The owls', 'A little confused', 'Nobody saw it', 'getting heavier']) {
      expect(tester.getRect(find.textContaining(last)).bottom, lessThanOrEqualTo(780 - 48), reason: last);
      await tester.tapAt(const Offset(300, 400));
      await tester.pump();
    }
    expect(tester.getRect(find.text('Watch again')).bottom, lessThanOrEqualTo(780 - 48));
  });

  testWidgets('Share makes a 1080 x 1920 picture of the slide', (tester) async {
    await open(tester, _recap());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Share this slide'));
    for (var i = 0; i < 100 && shared.isEmpty; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final path = (shared.single['paths'] as List).single as String;
    expect(path, endsWith('/timburr-2026-year.png'));
    final png = ByteData.sublistView(File(path).readAsBytesSync());
    expect((png.getUint32(16), png.getUint32(20)), (1080, 1920));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), null);
  });

  testWidgets('Home shows the card in December and January only, and only with something logged', (tester) async {
    /// The stores with their stats stream already running, so its queries are on the real clock and not the test's.
    Future<Stores> stores({required bool run}) async => (await tester.runAsync(() async {
          final db = AppDb(NativeDatabase.memory());
          final s = (routines: RoutineStore(db), workouts: WorkoutStore(db), cardio: CardioStore(db), catalog: Catalog(db, () async => '[]'));
          if (run) await s.cardio.save(type: 'run', startedAt: DateTime(2026, 5, 1, 7), distanceKm: 5, durationSec: 1500);
          await watchStats(s).first;
          return s;
        }))!;
    Future<void> show(Stores s, DateTime now) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: RecapCard(key: UniqueKey(), stores: s, now: now))));
      await tester.pumpAndSettle();
    }

    await show(await stores(run: false), DateTime(2026, 12, 5));
    expect(find.text('Your 2026'), findsNothing);
    final s = await stores(run: true);
    await show(s, DateTime(2026, 12, 5));
    expect(find.text('Your 2026'), findsOneWidget);
    await show(s, DateTime(2027, 2, 1));
    expect(find.text('Your 2026'), findsNothing);
    await show(s, DateTime(2027, 1, 31));
    await tester.tap(find.text('Your 2026'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(RecapScreen), findsOneWidget);
  });
}
