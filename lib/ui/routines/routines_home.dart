import 'package:flutter/material.dart';

import '../../data/db.dart';
import '../../data/records.dart';
import '../../data/stats.dart';
import '../backup/backup_screen.dart';
import '../core/theme.dart';
import '../recap/recap_card.dart';
import '../stats/stats_screen.dart';
import '../workouts/workout_screen.dart';
import '../running/record_screen.dart';
import 'routine_editor.dart';
import 'start.dart';

/// Home tab: backup reminder, the workout in progress, "Start workout", quick starts, last workout and this week.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.stores});

  final Stores stores;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
            RecapCard(stores: stores),
            // No engine here: restored rows go up with the next periodic sync.
            BackupReminderCard(
              onOpen: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => BackupScreen(catalog: stores.catalog, engine: null))),
            ),
            RecordingBanner(stores: stores),
            StreamBuilder<Workout?>(
              stream: stores.workouts.watchActive(),
              builder: (context, snap) => snap.data == null
                  ? const SizedBox.shrink()
                  : TileGroup(title: 'Today', children: [
                      ListTile(
                        leading: const IconTile(Icons.timer),
                        title: const Text('Workout in progress'),
                        subtitle: const Text('Tap to resume'),
                        onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
                            builder: (_) => WorkoutScreen(store: stores.workouts, catalog: stores.catalog, workoutId: snap.data!.id))),
                      ),
                    ]),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start workout'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => StartWorkoutScreen(stores: stores))),
              ),
            ),
            StatsBuilder(stores: stores, builder: (context, d) => _Summary(stores, d)),
          ]),
        ),
      );
}

class _Summary extends StatelessWidget {
  const _Summary(this.stores, this.d);

  final Stores stores;
  final StatsData d;

  @override
  Widget build(BuildContext context) {
    final names = {for (final r in d.routines) r.id: r.name};
    final recent = <String>{
      for (final w in d.workouts)
        if (w.routineId case final id? when names.containsKey(id)) id,
      ...names.keys, // never-done routines fill the rest
    }.take(splitCycle.length); // room for every routine in the cycle
    final volumes = volumeByWorkout(d.rows);
    final last = d.workouts.firstOrNull;
    final monday = mondayOf(DateTime.now());
    final week = [for (final w in d.workouts) if (!w.startedAt.isBefore(monday)) w];
    final cardioSec = d.cardio.where((c) => !c.startedAt.isBefore(monday)).fold(0, (t, c) => t + c.durationSec);
    final sessions = sessionsByExercise(d.rows);
    final lifts = [
      for (final id in sessions.keys)
        if (mainLiftRank(d.exercises[id]?.libraryId) < mainLifts.length) id,
    ]..sort((a, b) => mainLiftRank(d.exercises[a]?.libraryId).compareTo(mainLiftRank(d.exercises[b]?.libraryId)));
    final prs = last == null
        ? 0
        : prEvents(sessions, (id) => d.exercises[id]?.loadType ?? 'weighted')
            .where((p) => p.workout.id == last.id)
            .length;
    final (name: next, routineId: nextId) = nextInCycle(d.workouts, names);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TileGroup(title: 'Next in cycle', children: [
        ListTile(
          leading: const IconTile(Icons.repeat),
          title: Text(next),
          subtitle: Text(nextId == null ? 'No saved workout named $next' : 'Tap to start'),
          onTap: nextId == null ? null : () => startStrength(context, stores, routineId: nextId, now: true),
        ),
      ]),
      if (recent.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final id in recent)
              ActionChip(
                avatar: const Icon(Icons.play_arrow),
                label: Text(names[id]!),
                onPressed: () => startStrength(context, stores, routineId: id, now: true),
              ),
          ]),
        ),
      TileGroup(title: 'This week', children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            StatChip('Workouts', '${week.length}'),
            StatChip('Lifted', fmtVolume(week.fold(0.0, (t, w) => t + (volumes[w.id] ?? 0)))),
            StatChip('Cardio', fmtDuration(Duration(seconds: cardioSec))),
          ]),
        ),
      ]),
      if (lifts.isNotEmpty)
        TileGroup(title: 'Estimated 1RM', children: [
          for (final id in lifts)
            () {
              final e = d.exercises[id];
              final loadType = e?.loadType ?? 'weighted';
              return ListTile(
                dense: true,
                title: Text(e?.name ?? '…'),
                trailing: Text(fmtBest(loadType, records(loadType, [for (final (_, sets) in sessions[id]!) sets]))),
                onTap: () => openExercise(context, stores, e),
              );
            }(),
        ]),
      if (last != null)
        TileGroup(title: 'Last workout', children: [
          ListTile(
            leading: const IconTile(Icons.history),
            title: Text(names[last.routineId] ?? 'Workout'),
            subtitle: Text([
              fmtDate(last.startedAt),
              fmtDuration((last.finishedAt ?? last.startedAt).difference(last.startedAt)),
              fmtVolume(volumes[last.id] ?? 0),
              if (prs > 0) '$prs PR${prs == 1 ? '' : 's'} 🏆',
            ].join(' · ')),
          ),
        ]),
    ]);
  }
}

/// Workouts tab: top tabs Saved, Stats, Exercises and Records.
class WorkoutsTab extends StatelessWidget {
  const WorkoutsTab({super.key, required this.stores});

  final Stores stores;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: [
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            tabs: [Tab(text: 'Saved'), Tab(text: 'Stats'), Tab(text: 'Exercises'), Tab(text: 'Records')],
          ),
          Expanded(
            child: TabBarView(children: [
              _SavedWorkouts(stores: stores),
              WorkoutStatsPage(stores: stores),
              ExercisesPage(stores: stores),
              RecordsPage(stores: stores),
            ]),
          ),
        ]),
      );
}

/// The saved workouts (reads the local store, so it works offline) plus "New workout".
class _SavedWorkouts extends StatelessWidget {
  const _SavedWorkouts({required this.stores});

  final Stores stores;

  void _open(BuildContext context, String id, {bool isNew = false}) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => RoutineEditor(stores: stores, routineId: id, isNew: isNew)));

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('New workout'),
          onPressed: () async {
            final id = await stores.routines.create('New workout');
            if (context.mounted) _open(context, id, isNew: true);
          },
        ),
        body: StreamBuilder<List<Routine>>(
          stream: stores.routines.watchRoutines(),
          builder: (context, snap) {
            final routines = snap.data;
            if (routines == null) return const Center(child: CircularProgressIndicator());
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: ListView(padding: const EdgeInsets.only(bottom: 88), children: [
                  TileGroup(children: [
                    if (routines.isEmpty) const ListTile(title: Text('No saved workouts yet')),
                    for (final r in routines)
                      ListTile(
                        leading: const IconTile(Icons.fitness_center),
                        title: Text(r.name),
                        subtitle: r.stickyNote == null || r.stickyNote!.isEmpty ? null : Text(r.stickyNote!),
                        onTap: () => _open(context, r.id),
                        trailing: PopupMenuButton<String>(
                          onSelected: (a) async {
                            if (a == 'start') {
                              final now = await askWhen(context, r.name);
                              if (now != null && context.mounted) await startStrength(context, stores, routineId: r.id, now: now);
                            } else {
                              final copy = await stores.routines.duplicate(r.id);
                              if (context.mounted) _open(context, copy);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'start', child: Text('Start')),
                            PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                          ],
                        ),
                      ),
                  ]),
                ]),
              ),
            );
          },
        ),
      );
}
