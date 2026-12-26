import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/intervals.dart';
import '../../data/run_summary.dart';
import 'pace_zones.dart';

/// The Steps chart, like Strava's Laps chart: one bar per Step (or Lap), as wide as it lasted and as tall as its pace (faster is taller).
/// Reps (and Laps) are strong, the other Steps pale, in the colour of their pace zone when the Run has pace zones; a Step without distance is a
/// low bar. Tapping a bar sets [selected] to its index, which the
/// Steps table (or the Laps list) highlights, and shows its header ("Rep 3 · 4:36 /km · 172 bpm").
/// Drawn by hand because the chart package spaces bars evenly.
class StepsChart extends StatelessWidget {
  const StepsChart(this.bars, {super.key, required this.selected});

  final List<StepBar> bars;
  final ValueNotifier<int?> selected;

  static const _height = 120.0;

  /// The bar [x] pixels in on a chart [width] wide; null past the ends.
  int? _barAt(double x, double width) {
    final from = bars.first.startSec, to = bars.last.startSec + bars.last.sec;
    final sec = from + x / width * (to - from);
    for (final (i, b) in bars.indexed) {
      if (sec >= b.startSec && sec < b.startSec + b.sec) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
        valueListenable: selected,
        builder: (context, sel, _) {
          final at = sel != null && sel < bars.length ? sel : null;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(at == null ? 'Tap a bar' : bars[at].header, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  key: const Key('steps-chart'),
                  onTapUp: (d) => selected.value = _barAt(d.localPosition.dx, box.maxWidth),
                  child: CustomPaint(size: Size(box.maxWidth, _height), painter: _BarsPainter(bars, at, Theme.of(context).colorScheme)),
                ),
              ),
            ]),
          );
        },
      );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.bars, this.selected, this.colors);

  final List<StepBar> bars;
  final int? selected;
  final ColorScheme colors;

  /// A bar without a pace is this share of the full height; the slowest bar with a pace is [_floor], the fastest the full height.
  static const _low = 0.08, _floor = 0.3;

  @override
  void paint(Canvas canvas, Size size) {
    final from = bars.first.startSec, to = bars.last.startSec + bars.last.sec;
    if (to <= from) return;
    final speeds = [for (final b in bars) if (b.paceSecPerKm != null) 1 / b.paceSecPerKm!];
    final slow = speeds.fold(double.infinity, min), fast = speeds.fold(0.0, max);
    for (final (i, b) in bars.indexed) {
      final pace = b.paceSecPerKm;
      final share = pace == null ? _low : fast <= slow ? 1.0 : _floor + (1 - _floor) * (1 / pace - slow) / (fast - slow);
      final left = (b.startSec - from) / (to - from) * size.width, right = (b.startSec + b.sec - from) / (to - from) * size.width;
      final rect = Rect.fromLTRB(left, size.height * (1 - share), max(left + 1, right - 1), size.height); // 1 px gap between bars
      final strong = b.kind == null || b.kind == StepKind.rep;
      final color = b.paceZone == null ? colors.primary : paceZoneColors[b.paceZone! - 1];
      canvas.drawRect(rect, Paint()..color = strong ? color : color.withValues(alpha: 0.3));
      if (i == selected) {
        canvas.drawRect(rect.deflate(1), Paint()
          ..color = colors.onSurface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.bars != bars || old.selected != selected || old.colors != colors;
}
