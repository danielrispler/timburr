import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/recap.dart';
import '../../data/records.dart' show fmtNum;
import 'recap_gym.dart';
import 'recap_kit.dart';
import 'recap_running.dart';

/// The story of [r], in order. A slide the year has no data for is left out.
List<RecapSlide> recapSlides(YearRecap r, String Function(String exerciseId) exerciseName, String Function(String exerciseId) loadType) => [
      igniteSlide(r),
      ?raceSlide(r),
      ?longestSlide(r),
      ?skylineSlide(r),
      ?whaleSlide(r),
      ?fireworksSlide(r, exerciseName, loadType),
      ?evolutionSlide(r),
      cardSlide(r),
    ];

RecapSlide cardSlide(YearRecap r) {
  final flower = routeFlower(r);
  return RecapSlide(name: 'card', seconds: 7, beats: const [2.1], build: (s) => _CardScene(r, s, flower));
}

class _CardScene extends StatefulWidget {
  const _CardScene(this.recap, this.s, this.flower);

  final YearRecap recap;
  final double s;
  final void Function(Canvas, Offset, double) flower;

  @override
  State<_CardScene> createState() => _CardSceneState();
}

class _CardSceneState extends State<_CardScene> {
  Offset _tilt = Offset.zero; // -1 to 1 each way, from the finger

  @override
  Widget build(BuildContext context) {
    final s = widget.s, landed = ramp(s, 2.1, 2.6);
    final turn = (1 - ramp(s, 0.2, 2.1, Curves.easeOutCubic)) * 5 * pi, idle = Offset(sin(s * 1.5) * 0.35, cos(s * 1.2) * 0.2) * landed * (1 - ramp(s, 5.6, 7) * 0.4);
    final tilt = _tilt == Offset.zero ? idle : _tilt, back = cos(turn) < 0;
    return Scene(
      align: CrossAxisAlignment.center,
      art: (canvas, size) {
        backdrop(canvas, size, const [Color(0xFF10122B), Color(0xFF2B1E6B), Color(0xFF0B0C1E)]);
        final mid = Offset(size.width / 2, size.height * 0.5);
        glow(canvas, mid, 330, const Color(0xFF6E5BFF).withValues(alpha: 0.4));
        dust(canvas, size, s, Colors.white, n: 60);
        burst(canvas, mid, s - 2.1, const Color(0xFF4DF3E6), sparks: 60, speed: 900, life: 1.6, width: 3);
        burst(canvas, mid, s - 2.2, const Color(0xFFFFE14D), seed: 3, sparks: 44, speed: 640, life: 1.6, width: 3);
      },
      top: [
        SizedBox(
          height: 430,
          child: GestureDetector(
            onPanUpdate: (d) => setState(() => _tilt = Offset((_tilt.dx + d.delta.dx / 110).clamp(-1, 1), (_tilt.dy + d.delta.dy / 150).clamp(-1, 1))),
            onPanEnd: (_) => setState(() => _tilt = Offset.zero),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0014)
                ..rotateX(-tilt.dy * 0.42)
                ..rotateY(tilt.dx * 0.5 + turn)
                ..scaleByDouble(mix(0.3, 1, ramp(s, 0, 1.6, Curves.easeOutCubic)), mix(0.3, 1, ramp(s, 0, 1.6, Curves.easeOutCubic)), 1, 1),
              child: back ? const _CardBack() : _CardFace(widget.recap, tilt, ramp(s, 2.2, 3.4), widget.flower),
            ),
          ),
        ),
      ],
      bottom: [Say('One of one. Tilt it with your finger.', s, at: 3.4, until: 6.3, size: 16, color: Colors.white70, center: true), const SizedBox(height: 34)],
    );
  }
}

const _holo = [Color(0xFF4DF3E6), Color(0xFF5A86FF), Color(0xFFC05CFF), Color(0xFFFF6FB5), Color(0xFFFFE14D), Color(0xFF7DFFB0), Color(0xFF4DF3E6)];

class _CardBack extends StatelessWidget {
  const _CardBack();

  @override
  Widget build(BuildContext context) => Container(
        width: 292,
        height: 430,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const SweepGradient(colors: _holo)),
        padding: const EdgeInsets.all(8),
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), color: const Color(0xFF14163A)),
          child: CustomPaint(
            painter: Art((canvas, size) {
              canvas
                ..translate(size.width / 2, size.height / 2)
                ..scale(0.8);
              paintLoad(canvas, LoadStage.log);
            }),
          ),
        ),
      );
}

class _CardFace extends StatelessWidget {
  const _CardFace(this.r, this.tilt, this.sweep, this.flower);

  final YearRecap r;
  final Offset tilt;

  /// The light that runs over the card once when it lands, 0 to 1.
  final double sweep;
  final void Function(Canvas, Offset, double) flower;

  @override
  Widget build(BuildContext context) {
    TextStyle style(double size, [Color c = Colors.white]) => TextStyle(fontFamily: 'GoogleSans', fontSize: size, height: 1.15, fontWeight: FontWeight.w500, color: c);
    final stage = LoadStage.of(r.volume), lifted = r.volume > 0;
    final who = switch (r.runner) {
      RunnerType.night => 'Night runner',
      RunnerType.earlyBird => 'Early bird',
      RunnerType.daylight => 'Daylight runner',
      null => 'Iron only',
    };
    final stats = [
      if (r.runs.count > 0) ('${fmtNum(r.runs.km)} km', 'run'),
      if (r.longest?.distanceKm case final km?) ('${fmtNum(km)} km', 'longest run'),
      if (lifted) ('${grouped(r.volume)} kg', 'lifted'),
      if (r.prs > 0) ('${r.prs}', 'gym PRs'),
      ('${r.activeDays}', 'active days'),
      ('${r.bestStreak} wk', 'best streak'),
    ];
    final light = Alignment(tilt.dx * 1.6, tilt.dy * 1.6);
    return Container(
      width: 292,
      height: 430,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: SweepGradient(colors: _holo, transform: GradientRotation(tilt.dx * 1.8 + tilt.dy)),
        boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 30, offset: Offset(0, 18))],
      ),
      padding: const EdgeInsets.all(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Stack(fit: StackFit.expand, children: [
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1D2050), Color(0xFF0F1130)]))),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(who, style: style(21)), Text('${r.year}', style: style(21, const Color(0xFFFFE14D)))]),
              Text(lifted ? 'Carries ${stage == LoadStage.pillars ? '' : 'a '}${loadName(stage)}' : 'Travels light', style: style(13, Colors.white70)),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  width: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white38, width: 1.5), gradient: const RadialGradient(colors: [Color(0xFF3B2C8F), Color(0xFF0B0C22)])),
                  child: CustomPaint(
                    painter: Art((canvas, size) {
                      // Two layers that slide apart as the card tilts.
                      final mid = size.center(Offset.zero);
                      flower(canvas, mid - tilt * 7, 92);
                      if (!lifted) return;
                      canvas
                        ..translate(mid.dx + tilt.dx * 12, mid.dy + tilt.dy * 10 + 4)
                        ..scale(0.62);
                      paintLoad(canvas, stage);
                    }),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < stats.length; i += 2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    for (final (value, label) in stats.skip(i).take(2))
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: style(19))),
                          Text(label, style: style(11.5, Colors.white60)),
                        ]),
                      ),
                  ]),
                ),
              Text('Timburr · 1 of 1', style: style(10, Colors.white38)),
            ]),
          ),
          // The foil: rainbow bands and a spot of light that follow the tilt.
          IgnorePointer(
            child: CustomPaint(
              painter: Art((canvas, size) {
                final all = Offset.zero & size, shift = tilt.dx * 0.9 + tilt.dy * 0.5;
                canvas.drawRect(
                    all,
                    Paint()
                      ..blendMode = BlendMode.plus
                      ..shader = LinearGradient(
                              begin: Alignment(-1 + shift, -1), end: Alignment(0.2 + shift, 0.4), tileMode: TileMode.mirror, colors: [for (final c in _holo) c.withValues(alpha: 0.05 + 0.13 * min(1, tilt.distance))])
                          .createShader(all));
                canvas.drawRect(
                    all,
                    Paint()
                      ..blendMode = BlendMode.plus
                      ..shader = RadialGradient(center: light, radius: 0.8, colors: [Colors.white.withValues(alpha: 0.2), Colors.white.withValues(alpha: 0)]).createShader(all));
                final rnd = Random(12);
                for (var i = 0; i < 46; i++) {
                  final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height), on = pow(max(0.0, sin(rnd.nextDouble() * 6.3 + tilt.dx * 6 + tilt.dy * 5)), 6).toDouble();
                  canvas
                    ..drawLine(o - Offset(4 * on, 0), o + Offset(4 * on, 0), stroke(Colors.white.withValues(alpha: 0.8 * on), 1))
                    ..drawLine(o - Offset(0, 4 * on), o + Offset(0, 4 * on), stroke(Colors.white.withValues(alpha: 0.8 * on), 1));
                }
                if (sweep > 0 && sweep < 1) {
                  final x = mix(-120, size.width + 120, sweep);
                  canvas.drawPath(Path()..addPolygon([Offset(x, 0), Offset(x + 60, 0), Offset(x - 30, size.height), Offset(x - 90, size.height)], true),
                      Paint()
                        ..blendMode = BlendMode.plus
                        ..color = Colors.white.withValues(alpha: 0.28));
                }
              }),
            ),
          ),
        ]),
      ),
    );
  }
}
