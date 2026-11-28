import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timburr/data/catalog.dart' show libraryRowId;
import 'package:timburr/data/db.dart';
import 'package:timburr/data/error_log.dart';
import 'package:timburr/data/sync.dart';
import 'package:timburr/data/track.dart';

/// In-memory Supabase: last write wins by updated_at and bumps server_updated_at, like touch_row.
class FakeRemote implements Remote {
  final tables = <String, Map<String, Map<String, Object?>>>{};
  final upserts = <String>[];
  final failOn = <String>{};
  final rejectIds = <String>{};
  final unreachable = <String>{}; // tables whose requests fail like Android cutting a backgrounded app's network
  Future<void> Function(String table)? onPage;
  Future<void> Function(String table)? onUpsert;
  var _clock = DateTime.utc(2026, 10, 24);

  @override
  Future<void> upsert(String table, List<Map<String, Object?>> rows) async {
    if (failOn.contains(table)) throw Exception('boom $table');
    if (rows.any((r) => rejectIds.contains(r['id']))) throw Exception('rejected');
    if (unreachable.contains(table)) throw const SocketException('Failed host lookup', osError: OSError('No address associated with hostname', 7));
    upserts.add(table);
    await onUpsert?.call(table);
    final t = tables.putIfAbsent(table, () => {});
    for (final r in rows) {
      final old = t[r['id']];
      if (old != null && DateTime.parse(r['updated_at'] as String).isBefore(DateTime.parse(old['updated_at'] as String))) {
        continue;
      }
      _clock = _clock.add(const Duration(milliseconds: 1));
      t[r['id'] as String] = {...?old, ...r, 'user_id': 'u1', 'server_updated_at': _clock.toIso8601String()};
    }
  }

  @override
  Future<List<Map<String, Object?>>> changedSince(String table, DateTime? since, String? afterId, int limit) async {
    if (unreachable.contains(table)) throw const SocketException('Failed host lookup', osError: OSError('No address associated with hostname', 7));
    if (failOn.contains(table)) throw Exception('boom $table');
    await onPage?.call(table);
    int cmp(Map<String, Object?> r) {
      final c = DateTime.parse(r['server_updated_at'] as String).compareTo(since!);
      return c != 0 ? c : (afterId == null ? 0 : (r['id'] as String).compareTo(afterId));
    }
    final rows = (tables[table]?.values ?? const <Map<String, Object?>>[])
        .where((r) => since == null || (afterId == null ? cmp(r) >= 0 : cmp(r) > 0))
        .toList()
      ..sort((a, b) {
        final c = (a['server_updated_at'] as String).compareTo(b['server_updated_at'] as String);
        return c != 0 ? c : (a['id'] as String).compareTo(b['id'] as String);
      });
    return rows.take(limit).toList();
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDb db;
  late FakeRemote remote;
  late SyncEngine engine;
  final dbs = <AppDb>[];
  AppDb newDb() => AppDb(NativeDatabase.memory())..also(dbs.add);

  setUp(() {
    db = newDb();
    remote = FakeRemote();
    engine = SyncEngine(db, remote, pageSize: 2, chunkSize: 2);
  });
  tearDown(() async {
    for (final d in dbs) {
      await d.close();
    }
    dbs.clear();
  });

  Future<void> seedWorkout(AppDb d) async {
    await d.save(d.exercises, {'id': 'e1', 'name': 'Curl', 'load_type': 'weighted', 'muscles': ['biceps']});
    await d.save(d.workouts, {'id': 'w1', 'started_at': DateTime.utc(2026, 10, 24)});
    await d.save(d.workoutExercises, {'id': 'we1', 'workout_id': 'w1', 'exercise_id': 'e1', 'position': 0});
    for (var i = 0; i < 3; i++) {
      await d.save(d.workoutSets, {'id': 's$i', 'workout_exercise_id': 'we1', 'set_number': i, 'weight_kg': 20.5, 'reps': 8, 'done': true});
    }
  }

  test('push sends dirty rows parents first, in chunks, and clears dirty', () async {
    await seedWorkout(db);
    expect(await engine.pending(), 6);
    await engine.sync();
    expect(remote.upserts, ['exercises', 'workouts', 'workout_exercises', 'sets', 'sets']);
    expect(await engine.pending(), 0);
    final set = remote.tables['sets']!['s1']!;
    expect(set['done'], true);
    expect(set['weight_kg'], 20.5);
    expect(remote.tables['exercises']!['e1']!['muscles'], ['biceps']);
    expect(set.containsKey('dirty'), isFalse);
  });

  test('a Run, its track and the settings push after their parents and pull onto a fresh phone', () async {
    await db.save(db.shoes, {'id': 'shoe1', 'name': 'Pegasus'});
    await db.save(db.cardio, {'id': 'c1', 'shoe_id': 'shoe1', 'type': 'run', 'started_at': DateTime.utc(2026, 10, 3), 'distance_km': 5.0, 'duration_sec': 1500, 'edited_fields': ['title']});
    await db.save(db.cardioTracks, {'id': 't1', 'cardio_id': 'c1', 'points': 'H4sIAAAA'});
    await db.save(db.appSettings, {'id': 'settings1', 'max_hr': 190, 'stride_m': 0.92});
    await db.save(db.goals, {'id': 'goals1', 'weekly_km': 30.0, 'yearly_km': 1500.0});
    await engine.sync();
    expect(remote.upserts, ['shoes', 'cardio', 'cardio_tracks', 'settings', 'goals']);
    expect(remote.tables['cardio']!['c1']!['edited_fields'], ['title']);

    final other = newDb();
    await SyncEngine(other, remote).sync();
    expect((await other.select(other.cardioTracks).getSingle()).points, 'H4sIAAAA');
    expect((await other.select(other.appSettings).getSingle()).maxHr, 190);
    expect((await other.select(other.goals).getSingle()).yearlyKm, 1500.0);
    expect((await other.select(other.cardio).getSingle()).shoeId, 'shoe1');
    expect((await other.select(other.cardio).getSingle()).editedFields, ['title']);
  });

  test('an Interval plan and an Interval run push their JSON as objects (jsonb) and pull back unchanged', () async {
    const structure = '{"name":"6 × 400","reps":6,"rep":{"m":400},"recovery":{"s":90}}';
    await db.save(db.intervalPlans, {'id': 'p1', 'name': '6 × 400', 'structure': structure});
    await db.save(db.cardio, {'id': 'c1', 'type': 'interval', 'started_at': DateTime.utc(2026, 11, 27), 'distance_km': 6.0, 'duration_sec': 1800, 'interval_plan_id': 'p1', 'interval_plan': structure});
    await engine.sync();
    expect(remote.upserts, ['interval_plans', 'cardio']);
    expect(remote.tables['interval_plans']!['p1']!['structure'], {'name': '6 × 400', 'reps': 6, 'rep': {'m': 400}, 'recovery': {'s': 90}});
    expect((remote.tables['cardio']!['c1']!['interval_plan'] as Map)['reps'], 6);

    final other = newDb();
    await SyncEngine(other, remote).sync();
    expect((await other.select(other.intervalPlans).getSingle()).structure, structure);
    final c = await other.select(other.cardio).getSingle();
    expect((c.type, c.intervalPlanId, c.intervalPlan), ('interval', 'p1', structure));
  });

  test('the treadmill columns of an old row (incline, steps, calories) push and pull with their edited fields', () async {
    await db.save(db.cardio, {'id': 'c1', 'type': 'treadmill', 'started_at': DateTime.utc(2026, 10, 3), 'distance_km': 4.8, 'duration_sec': 1500, 'incline_pct': 1.5, 'steps': 6100, 'calories': 380, 'edited_fields': ['steps', 'incline_pct']});
    await engine.sync();
    final row = remote.tables['cardio']!['c1']!;
    expect((row['incline_pct'], row['steps'], row['calories']), (1.5, 6100, 380));
    expect(row['edited_fields'], ['steps', 'incline_pct']);

    final other = newDb();
    await SyncEngine(other, remote).sync();
    final c = await other.select(other.cardio).getSingle();
    expect((c.inclinePct, c.steps, c.calories), (1.5, 6100, 380));
    expect(c.editedFields, ['steps', 'incline_pct']);
  });

  test('a pulled Run and track rebuild the Best efforts, a pulled old treadmill row adds none', () async {
    final track = Track(time: [for (var i = 0; i <= 300; i++) i], distance: [for (var i = 0; i <= 300; i++) i * 4.0]).encode();
    await db.save(db.cardio, {'id': 'c1', 'type': 'run', 'started_at': DateTime.utc(2026, 10, 3), 'distance_km': 1.2, 'duration_sec': 300});
    await db.save(db.cardioTracks, {'id': 't1', 'cardio_id': 'c1', 'points': track});
    await db.save(db.cardio, {'id': 'c2', 'type': 'treadmill', 'started_at': DateTime.utc(2026, 10, 4), 'distance_km': 1.2, 'duration_sec': 300});
    await db.save(db.cardioTracks, {'id': 't2', 'cardio_id': 'c2', 'points': track});
    await engine.sync();

    final other = newDb();
    await SyncEngine(other, remote).sync();
    expect({for (final b in await other.select(other.bestEfforts).get()) b.cardioId}, {'c1'});
  });

  test('an edit made during the push stays dirty', () async {
    await db.save(db.routines, {'id': 'r1', 'name': 'Push'});
    remote.onUpsert = (_) async {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await db.save(db.routines, {'id': 'r1', 'name': 'Push day'});
    };
    await engine.sync();
    expect(await engine.pending(), 1);
    remote.onUpsert = null;
    await engine.sync();
    expect(await engine.pending(), 0);
    expect(remote.tables['routines']!['r1']!['name'], 'Push day');
  });

  test('a Run and track saved during the push wait for the next sync, so no track reaches the server before its Run', () async {
    await db.save(db.cardio, {'id': 'c1', 'type': 'run', 'started_at': DateTime.utc(2026, 10, 3), 'distance_km': 5.0, 'duration_sec': 1500});
    await db.save(db.cardioTracks, {'id': 't1', 'cardio_id': 'c1', 'points': 'H4sIAAAA'});
    remote.onUpsert = (table) async {
      if (table != 'cardio') return;
      remote.onUpsert = null;
      await db.save(db.cardio, {'id': 'c2', 'type': 'run', 'started_at': DateTime.utc(2026, 10, 4), 'distance_km': 5.0, 'duration_sec': 1500});
      await db.save(db.cardioTracks, {'id': 't2', 'cardio_id': 'c2', 'points': 'H4sIAAAA'});
    };
    await engine.sync();
    expect(remote.tables['cardio_tracks']!.keys, ['t1']);
    expect(await engine.pending(), 2);
    await engine.sync();
    expect(remote.tables['cardio_tracks']!.keys.toSet(), {'t1', 't2'});
    expect(await engine.pending(), 0);
  });

  test('fresh install pulls everything, paged, and soft deletes propagate', () async {
    await seedWorkout(db);
    await db.save(db.workoutSets, {'id': 's2', 'workout_exercise_id': 'we1', 'set_number': 2, 'deleted_at': DateTime.now()}); // shortcut: save needs full rows (#6 gap)
    await engine.sync();

    final other = newDb();
    await SyncEngine(other, remote, pageSize: 2).sync();
    final sets = await other.select(other.workoutSets).get();
    expect(sets, hasLength(3));
    expect(sets.where((s) => s.deletedAt != null).map((s) => s.id), ['s2']);
    expect(sets.first.done, isTrue);
    expect((await other.select(other.exercises).getSingle()).muscles, ['biceps']);
    expect(await SyncEngine(other, remote).pending(), 0);
  });

  test('re-pulling the cursor overlap is a no-op', () async {
    await db.save(db.routines, {'id': 'r1', 'name': 'Push'});
    await engine.sync();
    // Same updated_at as the server copy: the overlap re-delivers it, and it must not be re-applied.
    await db.customStatement("update routines set name = 'local'");
    await engine.sync();
    expect((await db.select(db.routines).getSingle()).name, 'local');
  });

  test('last write wins both ways', () async {
    final b = newDb();
    final engineB = SyncEngine(b, remote);
    await db.save(db.routines, {'id': 'r1', 'name': 'A old'});
    await engine.sync();
    await engineB.sync();

    // B edits later than A; A pushes its older edit last.
    await db.save(db.routines, {'id': 'r1', 'name': 'A'});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.save(b.routines, {'id': 'r1', 'name': 'B'});
    await engineB.sync();
    await engine.sync();
    expect(remote.tables['routines']!['r1']!['name'], 'B');
    expect((await db.select(db.routines).getSingle()).name, 'B');

    // A edits later: B pulls it over its older copy.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await db.save(db.routines, {'id': 'r1', 'name': 'A newest'});
    await engine.sync();
    await engineB.sync();
    expect((await b.select(b.routines).getSingle()).name, 'A newest');
  });

  test('a failing table stops sync, keeps rows dirty, and the next sync retries', () async {
    await seedWorkout(db);
    remote.failOn.add('workouts');
    await engine.sync();
    expect(engine.error.value, contains('boom workouts'));
    expect(remote.upserts, ['exercises', 'workout_exercises', 'sets', 'sets']); // children reach the fake; Postgres FKs would reject them
    expect(await engine.pending(), 1);

    remote.failOn.clear();
    await engine.sync();
    expect(engine.error.value, isNull);
    expect(await engine.pending(), 0);
  });

  // Android blocks a backgrounded app's network while a sync it started on screen is still running.
  test('losing the network mid-sync reads as offline, not an error, and logs nothing', () async {
    final log = ErrorLog(db, os: 'test');
    engine = SyncEngine(db, remote, errors: log, pageSize: 2, chunkSize: 2);
    await seedWorkout(db);
    remote.unreachable.add('sets'); // the sets push fails, which ends the sync before any pull
    await engine.sync();
    expect(engine.error.value, isNull);
    expect(engine.offline.value, isTrue);
    expect(await db.select(db.errorLogs).get(), isEmpty);
    expect(remote.tables['app_errors'], isNull); // the end of a sync pushes the log, so check the server too
    expect(await engine.pending(), 3); // the sets stay dirty, not rejected one by one

    remote.unreachable.clear();
    await engine.sync();
    expect(engine.offline.value, isFalse);
    expect(await engine.pending(), 0);
  });

  test('losing the network during a pull reads as offline', () async {
    final log = ErrorLog(db, os: 'test');
    engine = SyncEngine(db, remote, errors: log);
    await seedWorkout(db);
    remote.unreachable.add('routines'); // nothing dirty there, so only its pull fails
    await engine.sync();
    expect(engine.error.value, isNull);
    expect(engine.offline.value, isTrue);
    expect(await db.select(db.errorLogs).get(), isEmpty);
    expect(remote.tables['app_errors'], isNull); // the end of a sync pushes the log, so check the server too
  });

  test('losing the network while retrying a failed chunk row by row stops the retry', () async {
    final log = ErrorLog(db, os: 'test');
    engine = SyncEngine(db, remote, errors: log, chunkSize: 2);
    await seedWorkout(db);
    remote.rejectIds.add('s1'); // the chunk [s0, s1] fails, then s0 alone hits the dead network
    remote.unreachable.add('sets');
    await engine.sync();
    expect(engine.error.value, isNull);
    expect(engine.offline.value, isTrue);
    expect(await db.select(db.errorLogs).get(), isEmpty);
    expect(remote.tables['app_errors'], isNull); // s0 stopped the retry, so s1 was never tried or reported
    expect(await engine.pending(), 3);
  });

  test('a rejected row is skipped and reported; the rest sync', () async {
    await seedWorkout(db);
    remote.rejectIds.add('s1');
    await engine.sync();
    expect(remote.tables['sets']!.keys, unorderedEquals(['s0', 's2']));
    expect(remote.tables['workout_exercises']!.keys, ['we1']);
    expect(engine.error.value, allOf(contains('sets'), contains('s1')));
    expect(await engine.pending(), 1);

    remote.rejectIds.clear();
    await engine.sync();
    expect(engine.error.value, isNull);
    expect(await engine.pending(), 0);
  });

  test('a row updated between pull pages is still fetched', () async {
    for (final id in ['r1', 'r2', 'r3', 'r4']) {
      await db.save(db.routines, {'id': id, 'name': id});
    }
    await engine.sync();
    final other = newDb();
    var pages = 0;
    remote.onPage = (table) async {
      // After page one, r1 moves to the end of the order; OFFSET paging would then skip r3.
      if (table == 'routines' && ++pages == 2) {
        await remote.upsert('routines', [{...remote.tables['routines']!['r1']!, 'name': 'r1b', 'updated_at': DateTime.now().toUtc().toIso8601String()}]);
      }
    };
    await SyncEngine(other, remote, pageSize: 2).sync();
    final names = (await other.select(other.routines).get()).map((r) => r.name);
    expect(names, unorderedEquals(['r1b', 'r2', 'r3', 'r4']));
  });

  test('two offline devices configuring the same library exercise end with one row', () async {
    final b = newDb();
    final id = libraryRowId('Barbell_Curl');
    expect(libraryRowId('Barbell_Curl'), id);
    await db.save(db.exercises, {'id': id, 'library_id': 'Barbell_Curl', 'sticky_note': 'A'});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.save(b.exercises, {'id': id, 'library_id': 'Barbell_Curl', 'last_rest_sec': 90});
    await engine.sync();
    await SyncEngine(b, remote).sync();
    await engine.sync();
    expect(remote.tables['exercises'], hasLength(1));
    expect((await db.select(db.exercises).get()).single.lastRestSec, 90);
  });

  test('offline skips sync and wipe clears the local copy', () async {
    await seedWorkout(db);
    await db.into(db.bestEfforts).insert(BestEffortsCompanion.insert(cardioId: 'c1', distanceM: 1000, seconds: 240));
    final offline = SyncEngine(db, remote, isOnline: () async => false);
    await offline.sync();
    expect(offline.offline.value, isTrue);
    expect(remote.upserts, isEmpty);

    await engine.sync();
    await engine.wipe();
    expect(await db.select(db.workoutSets).get(), isEmpty);
    expect(await db.select(db.syncCursors).get(), isEmpty);
    expect(await db.select(db.bestEfforts).get(), isEmpty);
  });
  // Mis-sorted as text only where UTC is behind local time by 3h or more, for example TZ=Asia/Jerusalem.
  test('pulled datetimes sort with local writes by started_at', () async {
    await db.save(db.workouts, {'id': 'local', 'started_at': DateTime(2026, 10, 24, 12)});
    final pulled = rowFromJson(db.workouts, {'id': 'pulled', 'started_at': DateTime(2026, 10, 24, 14).toUtc().toIso8601String()});
    await db.save(db.workouts, pulled);
    final rows = await db.customSelect('select id from workouts order by started_at').get();
    expect(rows.map((r) => r.read<String>('id')), ['local', 'pulled']);
  });

}

extension<T> on T {
  void also(void Function(T) f) => f(this);

}
