import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import 'best_efforts.dart';
import 'db.dart';
import 'error_log.dart';

/// The narrow slice of Supabase sync needs. Rows are JSON maps keyed by SQL column name.
abstract class Remote {
  Future<void> upsert(String table, List<Map<String, Object?>> rows);

  /// Up to [limit] rows ordered by (`server_updated_at`, `id`): all when [since] is null,
  /// `server_updated_at >= since` when [afterId] is null, else strictly after the key (since, afterId).
  Future<List<Map<String, Object?>>> changedSince(String table, DateTime? since, String? afterId, int limit);
}

/// Push then pull, one table at a time in dependency order. See docs/design.md, Sync.
class SyncEngine {
  SyncEngine(this._db, this._remote, {Future<bool> Function()? isOnline, this.errors, this.pageSize = 1000, this.chunkSize = 500})
      : _isOnline = isOnline ?? (() async => true);

  final AppDb _db;
  final Remote _remote;
  final Future<bool> Function() _isOnline;
  final ErrorLog? errors;
  final int pageSize, chunkSize;

  final error = ValueNotifier<String?>(null);
  final offline = ValueNotifier<bool>(false);

  static const overlap = Duration(seconds: 5);

  List<TableInfo> get _tables => _db.syncedTables;

  Future<void>? _running;
  bool _again = false;

  /// Runs one sync. A call made while one is running queues exactly one more run.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      do {
        _again = false;
        await _once();
      } while (_again);
    }()
        .whenComplete(() => _running = null);
  }

  final _rejected = <String>[];

  Future<void> _once() async {
    offline.value = !await _isOnline();
    if (offline.value) return;
    _rejected.clear();
    try {
      // One snapshot of every table before pushing: a child saved mid-push (a track, a set) waits for
      // the next sync with its parent instead of reaching the server before it.
      final dirty = await _db.transaction(() async => [
            for (final t in _tables)
              await _db.customSelect('select * from ${t.actualTableName} where dirty = 1', readsFrom: {t}).get(),
          ]);
      for (var i = 0; i < _tables.length; i++) {
        await _push(_tables[i], dirty[i]);
      }
      for (final t in _tables) {
        await _pull(t);
      }
      error.value = _rejected.isEmpty ? null : 'Rejected: ${_rejected.join(', ')}';
    } on SocketException {
      // The network went away mid-sync: Android cuts a backgrounded app's network a few seconds after it leaves
      // the screen, so a sync started on screen can lose it. Nothing is lost; dirty rows stay dirty and the next sync retries.
      offline.value = true;
    } catch (e, st) {
      error.value = '$e';
      await errors?.record('sync', e, st);
    }
    // Even after a failed sync, so a sync that always fails still reports itself.
    try {
      await errors?.push(_remote);
    } catch (_) {} // stays local; the next sync retries
  }

  Future<void> _push(TableInfo table, List<QueryRow> rows) async {
    final name = table.actualTableName;
    for (var i = 0; i < rows.length; i += chunkSize) {
      final chunk = rows.sublist(i, (i + chunkSize).clamp(0, rows.length));
      var pushed = chunk;
      try {
        await _remote.upsert(name, [for (final r in chunk) _toRemote(table, r.data)]);
      } on SocketException {
        rethrow; // no network: the rows are fine, so do not retry and reject them one by one
      } catch (_) {
        // One bad row must not block the rest: retry singly, skip and report what still fails. It stays dirty.
        pushed = [];
        for (final r in chunk) {
          try {
            await _remote.upsert(name, [_toRemote(table, r.data)]);
            pushed.add(r);
          } on SocketException {
            rethrow;
          } catch (e, st) {
            _rejected.add('$name ${r.data['id']}');
            await errors?.record('sync', e, st, {'table': name, 'id': r.data['id']});
          }
        }
      }
      // Only rows untouched since we read them; an edit made mid-push keeps dirty = 1.
      for (final r in pushed) {
        await _db.customUpdate('update $name set dirty = 0 where id = ? and updated_at = ?',
            variables: [Variable(r.data['id']), Variable(r.data['updated_at'])], updates: {table});
      }
    }
  }

  Future<void> _pull(TableInfo table) async {
    final name = table.actualTableName;
    final cursorRow = await (_db.select(_db.syncCursors)..where((c) => c.syncedTable.equals(name))).getSingleOrNull();
    final since = cursorRow?.cursor?.subtract(overlap);
    DateTime? newest = cursorRow?.cursor, key = since;
    String? afterId;
    final touched = <String>{}; // Runs whose Best efforts may have changed
    while (true) {
      // Keyset, not OFFSET: a row bumped mid-pull moves behind the key and is still reached.
      final page = await _remote.changedSince(name, key, afterId, pageSize);
      await _db.transaction(() async {
        for (final r in page) {
          await _apply(table, r);
          if (name == 'cardio') touched.add(r['id'] as String);
          if (name == 'cardio_tracks') touched.add(r['cardio_id'] as String);
          final s = DateTime.parse(r['server_updated_at'] as String);
          if (newest == null || s.isAfter(newest!)) newest = s;
        }
      });
      if (page.length < pageSize) break;
      key = DateTime.parse(page.last['server_updated_at'] as String);
      afterId = page.last['id'] as String;
    }
    await _db.rebuildBestEfforts(touched);
    if (newest != null) {
      await _db.into(_db.syncCursors).insertOnConflictUpdate(SyncCursorsCompanion.insert(syncedTable: name, cursor: Value(newest)));
    }
  }

  /// Last write wins: apply only a row that is new here or newer than the local copy.
  Future<void> _apply(TableInfo table, Map<String, Object?> remote) async {
    final name = table.actualTableName;
    final local = await _db.customSelect('select updated_at from $name where id = ?', variables: [Variable(remote['id'])]).getSingleOrNull();
    final remoteAt = DateTime.parse(remote['updated_at'] as String);
    if (local != null && !remoteAt.isAfter(DateTime.parse(local.data['updated_at'] as String))) return;
    final values = {...rowFromJson(table, remote), 'dirty': 0};
    final cols = values.keys.join(', ');
    await _db.customInsert(
      'insert into $name ($cols) values (${List.filled(values.length, '?').join(', ')}) '
      'on conflict (id) do update set ${values.keys.map((k) => '$k = excluded.$k').join(', ')}',
      variables: [for (final v in values.values) Variable(v)],
      updates: {table},
    );
  }

  Map<String, Object?> _toRemote(TableInfo table, Map<String, Object?> raw) => {
        for (final MapEntry(:key, :value) in rowToJson(table, raw).entries)
          if (!(key == 'user_id' && value == null) && key != 'server_updated_at') key: value,
      };

  /// Rows not yet pushed, across all tables.
  Future<int> pending() => watchPending().first;

  Stream<int> watchPending() => _db
      .customSelect(_tables.map((t) => 'select count(*) as n from ${t.actualTableName} where dirty = 1').join(' union all '),
          readsFrom: _tables.toSet())
      .watch()
      .map((rows) => rows.fold(0, (sum, r) => sum + r.read<int>('n')));

  /// Deletes the local copy, children first. Callers check [pending] is 0 first.
  Future<void> wipe() => _db.transaction(() async {
        for (final t in _tables.reversed) {
          await _db.delete(t).go();
        }
        await _db.delete(_db.syncCursors).go();
        await _db.delete(_db.bestEfforts).go();
      });
}

/// Columns stored locally as JSON text: Postgres arrays and jsonb remotely.
const _jsonColumns = {'muscles', 'alternative_ids', 'edited_fields', 'structure', 'interval_plan'};

/// A raw local row as JSON in the Supabase wire shape, every column except local `dirty`.
Map<String, Object?> rowToJson(TableInfo table, Map<String, Object?> raw) => {
      for (final c in table.$columns)
        if (c.name != 'dirty')
          c.name: switch (raw[c.name]) {
            null => null,
            final v when c.type == DriftSqlType.dateTime => DateTime.parse(v as String).toUtc().toIso8601String(),
            final v when c.type == DriftSqlType.bool => v == 1,
            final String v when _jsonColumns.contains(c.name) => jsonDecode(v),
            final v => v,
          },
    };

/// The inverse of [rowToJson]: SQL values for the columns present in [json], `dirty` excluded.
Map<String, Object?> rowFromJson(TableInfo table, Map<String, Object?> json) => {
      for (final c in table.$columns)
        if (c.name != 'dirty' && json.containsKey(c.name))
          c.name: switch (json[c.name]) {
            String s when c.type == DriftSqlType.dateTime => DateTime.parse(s).toLocal(), // local writes store a local offset; match so text sort works
            List l => jsonEncode(l),
            Map m => jsonEncode(m),
            num n when c.type == DriftSqlType.double => n.toDouble(),
            final v => v,
          },
    };
