import 'package:flutter/material.dart';

import '../../data/recap.dart';
import '../routines/start.dart';
import '../stats/stats_screen.dart';
import 'recap_screen.dart';

/// Home's way into the Year recap, there from 1 December to 31 January when the year has anything in it.
class RecapCard extends StatelessWidget {
  const RecapCard({super.key, required this.stores, this.now});

  final Stores stores;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final now = this.now ?? DateTime.now(), year = recapYear(now);
    if (year == null) return const SizedBox.shrink();
    return StreamBuilder<StatsData>(
      stream: watchStats(stores),
      builder: (context, snap) {
        final d = snap.data;
        if (d == null) return const SizedBox.shrink();
        String loadType(String id) => d.exercises[id]?.loadType ?? 'weighted';
        final recap = yearRecap(year, workouts: d.workouts, rows: d.rows, cardio: d.cardio, loadType: loadType, now: now);
        if (recap == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          // One sweep of light when Home opens, then still.
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: -1, end: 1),
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 2400),
            curve: Curves.easeInOut,
            builder: (context, t, child) => DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: LinearGradient(begin: Alignment(t - 1.6, -1), end: Alignment(t + 1, 1), colors: const [Color(0xFF4DF3E6), Color(0xFF5A86FF), Color(0xFFC05CFF), Color(0xFFFF6FB5)]),
                boxShadow: const [BoxShadow(color: Color(0x887A5CFF), blurRadius: 22)],
              ),
              child: child,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () => Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
                  pageBuilder: (_, _, _) => RecapScreen(recap: recap, exerciseName: (id) => d.exercises[id]?.name ?? 'Unknown exercise', loadType: loadType),
                  transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
                )),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Your $year', style: const TextStyle(fontSize: 30, height: 1.1, fontWeight: FontWeight.w500, color: Color(0xFF0D0B2B))),
                        const Text('It’s ready. Turn the lights down.', style: TextStyle(fontSize: 15, color: Color(0xFF0D0B2B))),
                      ]),
                    ),
                    const Icon(Icons.play_circle_fill, size: 48, color: Color(0xFF0D0B2B)),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
