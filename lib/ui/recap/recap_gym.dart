import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/recap.dart';
import '../../data/records.dart' show fmtNum;
import 'recap_kit.dart';

/// A large adult blue whale.
const _whaleKg = 150000.0;

/// The whale in a box about 108 wide and 46 tall, its belly resting near y = 37. [smile] opens from 0 to 1.
void _whale(Canvas canvas, {double smile = 0, double flap = 0}) {
  const back = Color(0xFF6FB7FF), deep = Color(0xFF2E6BD6), belly = Color(0xFFE6F4FF);
  final tail = Path()
    ..moveTo(9, 12)
    ..cubicTo(4, 9, 0, 3 - flap, -9, 1 - flap * 2)
    ..cubicTo(-7, 7 - flap, -6, 11, -3, 14)
    ..cubicTo(-8, 17, -11, 23 + flap, -11, 29 + flap * 2)
    ..cubicTo(-2, 27 + flap, 6, 22, 9, 18)
    ..close();
  canvas.drawPath(tail, Paint()..color = deep);
  final body = Path()
    ..moveTo(5, 12)
    ..cubicTo(24, 9, 38, -1, 62, 0)
    ..cubicTo(84, 1, 100, 8, 100, 19)
    ..cubicTo(100, 30, 84, 37, 62, 37)
    ..cubicTo(38, 37, 22, 25, 5, 18)
    ..close();
  canvas.drawPath(body, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [back, deep]).createShader(const Rect.fromLTRB(0, 0, 100, 37)));
  canvas
    ..save()
    ..clipPath(body);
  final under = Path()
    ..moveTo(101, 19)
    ..cubicTo(82, 25, 58, 22, 30, 28)
    ..lineTo(40, 42)
    ..lineTo(101, 42)
    ..close();
  canvas.drawPath(under, Paint()..color = belly);
  for (var i = 0; i < 6; i++) {
    canvas.drawPath(
        Path()
          ..moveTo(98 - i * 2.0, 23.5 + i * 2.2)
          ..cubicTo(80, 27 + i * 2.2, 62, 26 + i * 2.2, 44 + i * 2.0, 28.5 + i * 1.8),
        stroke(const Color(0x553C7CD8), 0.6));
  }
  canvas.restore();
  canvas.drawPath(
      Path()
        ..moveTo(68, 26)
        ..cubicTo(66, 34, 58, 43 + flap, 48, 46 + flap * 2)
        ..cubicTo(48, 38, 52, 30, 57, 25)
        ..close(),
      Paint()..color = const Color(0xFF2A5FC2));
  canvas.drawPath(
      Path()
        ..moveTo(99.5, 19)
        ..quadraticBezierTo(90, 22.5 + smile * 2, 82, 20 - smile * 2.5),
      stroke(const Color(0xFF173B85), 0.9));
  canvas.drawCircle(const Offset(80, 15.5), 1.9, Paint()..color = Colors.white);
  canvas.drawCircle(const Offset(80.4, 15.7), 1.2, Paint()..color = const Color(0xFF0B1B3D));
  if (smile > 0) canvas.drawCircle(const Offset(77.5, 20), 1.8, Paint()..color = const Color(0xFFFF9EB5).withValues(alpha: 0.7 * smile));
}

String _since(YearRecap r) => r.gymSince == null ? '' : 'The gym log only started in ${recapMonths[r.gymSince!.month - 1]}.';

/// Null when the year's volume is under a tenth of a whale.
RecapSlide? whaleSlide(YearRecap r) {
  if (r.volume < _whaleKg / 10) return null;
  const squat = 0.9, stand = 2.3, press = 4.3, lock = 5.1;
  final whales = r.volume / _whaleKg;
  return RecapSlide(
    name: 'lifted',
    seconds: 9.5,
    beats: const [stand, press, lock, lock + 0.12, lock + 0.24],
    build: (s) {
      final up = ramp(s, stand, press, const Cubic(0.6, 0.0, 0.7, 0.6)), out = ramp(s, press, lock, Curves.easeInBack), landed = ramp(s, lock, lock + 0.9);
      final strain = s > squat && s < lock ? 1.0 : 0.0;
      return Scene(
        art: (canvas, size) {
          final hit = s >= lock ? exp(-(s - lock) * 4.5) : 0.0, shake = 16 * hit + 1.5 * strain * ramp(s, stand, press);
          canvas
            ..save()
            ..translate(sin(s * 71) * shake, cos(s * 83) * shake);
          final big = Offset.zero & size;
          canvas.drawRect(
              big.inflate(24), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF00D1C7), Color(0xFF0087D8), Color(0xFF05276E)]).createShader(big));
          final floor = size.height * 0.79, mid = size.width / 2;
          // Rays from behind the lift, once it is locked out.
          final rays = Path();
          for (var i = 0; i < 14; i++) {
            final a = i / 14 * 2 * pi + s * 0.18;
            rays.addPolygon([Offset(mid, floor - 190), Offset(mid + cos(a) * 700, floor - 190 + sin(a) * 700), Offset(mid + cos(a + 0.2) * 700, floor - 190 + sin(a + 0.2) * 700)], true);
          }
          canvas.drawPath(rays, Paint()..color = Colors.white.withValues(alpha: 0.13 * landed));
          dust(canvas, size, s, Colors.white, n: 34, rise: 26);
          canvas.drawRect(Rect.fromLTRB(-30, floor, size.width + 30, size.height + 30), Paint()..color = const Color(0xFF041A4D));
          canvas.drawOval(Rect.fromCenter(center: Offset(mid, floor + 3), width: 210, height: 14), Paint()..color = const Color(0x66000000));

          // You, from the front: squat under the bar, stand up, press.
          const ink = Color(0xFF041233), leg = 34.5, arm = 27.0;
          final wobble = strain * sin(s * 38) * 1.4 * (up + out);
          final hip = Offset(mid + wobble, floor - mix(26, 69.5, up)), neck = hip + Offset(-wobble * 0.6, -48), hold = neck.dy + mix(4, -50, out);
          for (final side in [-1.0, 1.0]) {
            final foot = Offset(mid + side * mix(27, 17, up), floor - 3), h = hip + Offset(side * 8, 0);
            canvas.drawPath(lineThrough([h, joint(h, foot, leg, side * -1), foot, foot + Offset(side * 9, 0)]), stroke(ink, 12));
            final sh = neck + Offset(side * 14, 4), hand = Offset(mid + side * 34, hold);
            canvas.drawPath(lineThrough([sh, joint(sh, hand, arm, side * (out > 0.5 ? -1 : 1)), hand]), stroke(ink, 9));
          }
          canvas.drawPath(lineThrough([neck + const Offset(-13, 5), neck + const Offset(13, 5), hip + const Offset(7, 0), hip + const Offset(-7, 0)])..close(), Paint()..color = ink);
          canvas.drawPath(lineThrough([neck + const Offset(-13, 5), neck + const Offset(13, 5), hip + const Offset(7, 0), hip + const Offset(-7, 0)])..close(), stroke(ink, 9));
          canvas.drawCircle(neck + const Offset(0, -15), 12, Paint()..color = ink);
          canvas.drawLine(neck + const Offset(-10, -18), neck + const Offset(10, -18), stroke(const Color(0xFFFFE14D), 4));

          // The bar bends under what lies on it.
          final bend = mix(9, 5, landed) + 5 * hit * sin(s * 40), bar = Path()
            ..moveTo(mid - 164, hold + bend)
            ..quadraticBezierTo(mid, hold - bend, mid + 164, hold + bend);
          canvas.drawPath(bar, stroke(const Color(0xFFE8EEF7), 6));
          for (final side in [-1.0, 1.0]) {
            for (final (k, h) in const [58.0, 48.0, 36.0].indexed) {
              canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(mid + side * (134 + k * 10), hold + bend * 0.7), width: 8.5, height: h), const Radius.circular(3)),
                  Paint()..color = const [Color(0xFFFF4D5E), Color(0xFFFFE14D), Color(0xFF23D18B)][k]);
            }
          }
          canvas
            ..save()
            ..translate(mid - 118, hold - 98 - 5 * sin(s * 2.2) * landed - 26 * sin(pi * ramp(s, lock, lock + 0.45)))
            ..scale(2.55);
          _whale(canvas, smile: landed, flap: 2.2 * sin(s * (strain > 0 ? 11 : 4)));
          canvas.restore();
          // The spout.
          final spout = s - lock - 0.25;
          if (spout > 0) {
            final hole = Offset(mid + 62, hold - 100), rnd = Random(9), high = ((hole.dy - 200) / 120).clamp(0.35, 1.0); // below the text
            for (var i = 0; i < 46; i++) {
              final t = (spout * 1.1 + rnd.nextDouble()) % 1.0, vx = (rnd.nextDouble() - 0.5) * 120, vy = 170 + rnd.nextDouble() * 90;
              if (spout < 1 && t > spout) continue;
              canvas.drawCircle(hole + Offset(vx * t, (-vy * t + 210 * t * t) * high), 3.4 * (1 - t * 0.5), Paint()..color = Colors.white.withValues(alpha: 0.85 * (1 - t)));
            }
          }
          if (strain > 0) {
            for (var i = 0; i < 6; i++) {
              final t = (s * 1.3 + i / 6) % 1.0, side = i.isEven ? 1 : -1;
              canvas.drawCircle(neck + Offset(side * (14 + 26 * t), -20 - 16 * t + 40 * t * t), 2.2, Paint()..color = Colors.white.withValues(alpha: (1 - t) * up));
            }
          }
          canvas.restore();
          if (hit > 0.05) canvas.drawRect(big, Paint()..color = Colors.white.withValues(alpha: 0.55 * hit));
        },
        top: [
          Say('You lifted', s, at: 0.2, size: 24),
          Say('${grouped(r.volume * ramp(s, squat, lock, Curves.easeInQuad))} kg', s, at: 0.5, size: 64, line: true),
          const SizedBox(height: 4),
          Say('That’s ${fmtNum(whales)} blue whale${fmtNum(whales) == '1' ? '' : 's'}.', s, at: lock + 0.5, size: 28, color: const Color(0xFFFFF07A), pop: true, line: true),
        ],
        bottom: [Say('This one is fine. A little confused. ${_since(r)}', s, at: lock + 1.4, size: 18)],
      );
    },
  );
}

/// One burst per PR. Null without PRs.
RecapSlide? fireworksSlide(YearRecap r, String Function(String) name, String Function(String) loadType) {
  final gain = r.biggestGain;
  if (r.prs == 0 || gain == null) return null;
  const from = 0.9, to = 5.2, finale = 5.9;
  const colors = [Color(0xFFFF4FA3), Color(0xFFFFD84D), Color(0xFF4DF3E6), Color(0xFFFF8A4C), Color(0xFFB07CFF), Color(0xFF8DFF6A)];
  // They come faster and faster.
  final times = [for (var i = 0; i < r.prs; i++) mix(from, to, r.prs == 1 ? 0.5 : pow(i / (r.prs - 1), 0.6).toDouble())];
  final unit = switch (loadType(gain.exerciseId)) { 'timed' => 's', 'bodyweight' => 'reps', _ => 'kg' };
  final max1 = unit == 'kg' ? ' estimated 1RM' : '';
  return RecapSlide(
    name: 'prs',
    seconds: 10,
    beats: [for (var i = 0; i < times.length; i += max(1, times.length ~/ 8)) times[i], finale, finale + 0.1],
    build: (s) => Scene(
      art: (canvas, size) {
        backdrop(canvas, size, const [Color(0xFF3A0050), Color(0xFF8A0F6B), Color(0xFFE0336F)]);
        dust(canvas, size, s, Colors.white54, n: 50, rise: 0);
        final rnd = Random(21);
        for (final (i, at) in times.indexed) {
          final p = Offset(size.width * (0.1 + 0.8 * rnd.nextDouble()), size.height * (0.3 + 0.36 * rnd.nextDouble())), c = colors[i % colors.length], age = s - at;
          if (age > -0.45 && age < 0) {
            final t = ramp(age, -0.45, 0, Curves.easeOut), y = mix(size.height * 0.9, p.dy, t);
            canvas.drawLine(Offset(p.dx, y), Offset(p.dx, y + 34 * (1 - t) + 4), stroke(c, 2.4));
          }
          burst(canvas, p, age, c, seed: i, speed: 200 + rnd.nextDouble() * 140);
        }
        final heart = Offset(size.width / 2, size.height * 0.45);
        for (var k = 0; k < 4; k++) {
          burst(canvas, heart, s - finale - k * 0.13, colors[k], seed: 90 + k, sparks: 54, speed: 720 - k * 130, life: 2.6, width: 3);
        }
        // The last picture keeps a sky full of sparks.
        for (var k = 0; k < 9; k++) {
          final loop = (s - finale - 1 + k * 0.23) % 2.1;
          if (s > finale + 1 + k * 0.15) burst(canvas, Offset(size.width * (0.08 + 0.84 * ((k * 5) % 9) / 8), size.height * (0.42 + 0.09 * (k % 3))), loop, colors[k % colors.length], seed: k, speed: 270, sparks: 34);
        }
        // A crowd at the bottom, arms up.
        final crowd = Paint()..color = const Color(0xFF25002F), low = size.height - 44;
        canvas.drawRect(Rect.fromLTRB(0, low + 22, size.width, size.height), crowd);
        for (var i = 0; i < 17; i++) {
          final x = i * size.width / 16, jump = 7 * max(0.0, sin(s * 6 + i * 1.9)), y = low - (i * 5 % 3) * 9 - jump, wave = 4 * sin(s * 5 + i);
          canvas
            ..drawCircle(Offset(x, y), 7.5, crowd)
            ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x - 12, y + 9, x + 12, size.height + 20), const Radius.circular(9)), crowd);
          if (i % 3 != 1) {
            canvas
              ..drawPath(lineThrough([Offset(x - 9, y + 13), Offset(x - 15, y + 2), Offset(x - 12 + wave, y - 18)]), stroke(crowd.color, 4.5))
              ..drawPath(lineThrough([Offset(x + 9, y + 13), Offset(x + 15, y + 2), Offset(x + 12 + wave, y - 18)]), stroke(crowd.color, 4.5));
          }
        }
      },
      top: [
        Stack(children: [
          Say('${times.where((t) => t <= s).length}', s, at: 0.5, until: finale - 0.2, size: 130, line: true),
          Say('+${gain.percent}%', s, at: finale, size: 112, color: const Color(0xFFFFE14D), pop: true, line: true),
        ]),
        Stack(children: [
          Say(r.prs == 1 ? 'gym PR. It counts.' : 'gym PRs. One rocket each.', s, at: 0.7, until: finale - 0.2, size: 24),
          Say('${name(gain.exerciseId)}\nfrom ${fmtNum(gain.from)} to ${fmtNum(gain.to)} $unit$max1', s, at: finale + 0.5, size: 19),
        ]),
      ],
      bottom: [
        Say('Your biggest gain. Nobody saw it coming.', s, at: finale + 1.2, size: 18),
        const SizedBox(height: 70),
      ],
    ),
  );
}

/// The year's load, around (0, 0) and about 230 wide; [white] 1 is its bare silhouette.
void paintLoad(Canvas canvas, LoadStage stage, {double white = 0}) {
  if (white > 0) canvas.saveLayer(const Rect.fromLTRB(-170, -170, 170, 170), Paint()..colorFilter = ColorFilter.mode(Colors.white.withValues(alpha: white), BlendMode.srcATop));
  switch (stage) {
    case LoadStage.log:
      canvas
        ..save()
        ..rotate(-0.32);
      const body = Rect.fromLTRB(-98, -40, 104, 40);
      canvas.drawRRect(
          RRect.fromRectAndCorners(body, topRight: const Radius.elliptical(17, 40), bottomRight: const Radius.elliptical(17, 40)),
          Paint()
            ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE2A561), Color(0xFFB06F34), Color(0xFF6B3B17)], stops: [0, 0.5, 1]).createShader(body));
      canvas
        ..save()
        ..clipRRect(RRect.fromRectAndCorners(body, topRight: const Radius.elliptical(17, 40), bottomRight: const Radius.elliptical(17, 40)));
      for (var i = 0; i < 6; i++) {
        final y = -30.0 + i * 12;
        canvas.drawPath(
            Path()
              ..moveTo(-84, y)
              ..cubicTo(-40, y - 9 + i * 2, 0, y + 10 - i, 40, y)
              ..cubicTo(60, y - 5, 80, y + 4, 106 - (y / 14) * (y / 14), y + 1),
            stroke(const Color(0x885A2F10), 2.2));
      }
      canvas.restore();
      canvas.drawOval(const Rect.fromLTRB(20, -10, 48, 6), stroke(const Color(0xAA5A2F10), 2.4));
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(50, -56, 64, -34), const Radius.circular(6)), Paint()..color = const Color(0xFF9A5D2A));
      const end = Rect.fromLTRB(-117, -40, -79, 40);
      canvas.drawOval(end, Paint()..color = const Color(0xFFF3CB92));
      for (var i = 1; i < 5; i++) {
        canvas.drawOval(end.shrink(i / 5), stroke(const Color(0xFFB47B42), 1.6));
      }
      canvas.drawOval(end, stroke(const Color(0xFF6B3B17), 4));
      canvas.restore();
    case LoadStage.beam:
      const push = Offset(150, -62), at = Offset(-108, 32);
      const shape = [Offset(0, -56), Offset(66, -56), Offset(66, -38), Offset(41, -38), Offset(41, 38), Offset(66, 38), Offset(66, 56), Offset(0, 56), Offset(0, 38), Offset(25, 38), Offset(25, -38), Offset(0, -38)];
      void side(int a, int b, Color near, Color away) {
        final p = shape[a] + at, q = shape[b] + at;
        canvas.drawPath(Path()..addPolygon([p, q, q + push, p + push], true), Paint()..shader = LinearGradient(colors: [near, away]).createShader(Rect.fromPoints(p, q + push)));
      }
      side(3, 4, const Color(0xFF5B6B80), const Color(0xFF2E3A4A));
      side(4, 5, const Color(0xFFB9C7D8), const Color(0xFF6E7F94));
      side(5, 6, const Color(0xFF73859B), const Color(0xFF3B495B));
      side(1, 2, const Color(0xFF73859B), const Color(0xFF3B495B));
      side(0, 1, const Color(0xFFEAF2FB), const Color(0xFF8FA3BA));
      canvas.drawPath(Path()..addPolygon([for (final p in shape) p + at], true),
          Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFF7FBFF), Color(0xFF9DB0C6), Color(0xFFD5E0EC)]).createShader(const Rect.fromLTRB(-108, -24, -42, 88)));
      for (var i = 0; i < 4; i++) {
        final o = Offset(41, 0) + at + push * ((i + 0.7) / 4.4);
        canvas
          ..drawCircle(o + const Offset(0, -16), 3.6, Paint()..color = const Color(0xFFC9D6E4))
          ..drawCircle(o + const Offset(0, 16), 3.6, Paint()..color = const Color(0xFFC9D6E4));
      }
    case LoadStage.pillars:
      final rnd = Random(4);
      for (final x in [-92.0, 22.0]) {
        const top = -92.0, low = 104.0, wide = 52.0, deep = Offset(20, -13);
        for (var i = 0; i < 4; i++) {
          final b = Offset(x + 10 + i * 14, top - 2);
          canvas.drawLine(b, b + Offset(2.0 * (i - 1), -26), stroke(const Color(0xFFB8623A), 4));
        }
        canvas.drawPath(Path()..addPolygon([Offset(x, top), Offset(x, top) + deep, Offset(x + wide, top) + deep, Offset(x + wide, top)], true), Paint()..color = const Color(0xFFE4E1DA));
        canvas.drawPath(Path()..addPolygon([Offset(x + wide, top), Offset(x + wide, top) + deep, Offset(x + wide, low) + deep, Offset(x + wide, low)], true), Paint()..color = const Color(0xFF7F7C78));
        final face = Rect.fromLTRB(x, top, x + wide, low);
        canvas.drawRect(face, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFD3D0C9), Color(0xFFA29F99)]).createShader(face));
        for (var i = 0; i < 46; i++) {
          canvas.drawCircle(Offset(x + 3 + rnd.nextDouble() * (wide - 6), top + 4 + rnd.nextDouble() * 188), 0.7 + rnd.nextDouble() * 1.4, Paint()..color = const Color(0x55605D58));
        }
        for (final y in [-30.0, 40.0]) {
          canvas.drawLine(Offset(x, y), Offset(x + wide, y), stroke(const Color(0x66605D58), 1.6));
        }
      }
  }
  if (white > 0) canvas.restore();
}

extension on Rect {
  /// Smaller by the share [by] on every side, around the same middle.
  Rect shrink(double by) => Rect.fromCenter(center: center, width: width * (1 - by), height: height * (1 - by));
}

String loadName(LoadStage s) => switch (s) {
      LoadStage.log => 'log',
      LoadStage.beam => 'steel beam',
      LoadStage.pillars => 'concrete pillars',
    };

/// The load evolves to what the year's volume earned. Null without lifted weight.
RecapSlide? evolutionSlide(YearRecap r) {
  if (r.volume <= 0) return null;
  final now = LoadStage.of(r.volume), evolves = now != LoadStage.log, was = evolves ? LoadStage.values[now.index - 1] : now, next = now.next;
  const start = 1.9, flash = 5.0;
  final settled = evolves ? flash : 1.6;
  String loud(LoadStage s) => loadName(s).toUpperCase();
  return RecapSlide(
    name: 'evolution',
    seconds: evolves ? 10.5 : 7,
    beats: evolves ? const [start, 3, 3.8, 4.4, flash, flash + 0.12] : const [1.6],
    build: (s) {
      final after = s >= settled;
      final says = !after ? 'What? Your ${loud(was)}\nis evolving!' : (evolves ? 'Congratulations! Your ${loud(was)}\nevolved into ${now == LoadStage.beam ? 'a ' : ''}${loud(now)}!' : 'Your ${loud(now)} is getting heavier…');
      final typed = !after ? (evolves ? ramp(s, 0.4, 1.6) : 0.0) : ramp(s, settled + 0.4, settled + 1.9);
      return Scene(
        art: (canvas, size) {
          final mid = Offset(size.width / 2, size.height * 0.40), morph = evolves ? ramp(s, start, flash) : 0.0;
          backdrop(canvas, size, after ? const [Color(0xFFFFC93C), Color(0xFFFF8B2B), Color(0xFFE2541B)] : [Color.lerp(const Color(0xFFFFC93C), const Color(0xFF131328), min(1, morph * 4))!, Color.lerp(const Color(0xFFE2541B), const Color(0xFF2B2B66), min(1, morph * 4))!]);
          final rays = Path();
          for (var i = 0; i < 12; i++) {
            final a = i / 12 * 2 * pi + s * (after ? 0.25 : 0.1 + morph * 1.2);
            rays.addPolygon([mid, mid + Offset(cos(a), sin(a)) * 800, mid + Offset(cos(a + 0.26), sin(a + 0.26)) * 800], true);
          }
          canvas.drawPath(rays, Paint()..color = Colors.white.withValues(alpha: after ? 0.22 : 0.07 + 0.1 * morph));
          if (morph > 0 && morph < 1) {
            final rnd = Random(8);
            for (var i = 0; i < 40; i++) {
              final t = (s * 0.9 + rnd.nextDouble()) % 1.0, a = rnd.nextDouble() * 2 * pi;
              canvas.drawCircle(mid + Offset(cos(a), sin(a)) * 260 * (1 - t), 2.4 * t, Paint()..color = Colors.white.withValues(alpha: t));
            }
          }
          // The silhouettes swap faster and faster until the flash.
          final swap = 0.5 - 0.5 * cos(pow(morph, 2.2) * 2 * pi * 9.5), pop = after ? mix(0.6, 1, ramp(s, settled, settled + 0.8, Curves.elasticOut)) : 1.0;
          void load(LoadStage which, double scale, double white) {
            if (scale < 0.05) return;
            canvas
              ..save()
              ..translate(mid.dx, mid.dy + 5 * sin(s * 2))
              ..scale(1.12 * scale);
            paintLoad(canvas, which, white: white);
            canvas.restore();
          }

          if (after) {
            canvas.drawOval(Rect.fromCenter(center: mid + const Offset(0, 140), width: 230, height: 22), Paint()..color = const Color(0x44702000));
            load(now, pop, 1 - ramp(s, settled, settled + 0.5));
          } else {
            final white = ramp(morph, 0, 0.14);
            load(was, morph == 0 ? 1 : 1 - swap, white);
            if (morph > 0) load(now, swap, 1);
          }
          if (evolves) {
            burst(canvas, mid, s - flash, Colors.white, sparks: 60, speed: 800, life: 1.8, width: 3);
            burst(canvas, mid, s - flash - 0.1, const Color(0xFFFFF3A0), seed: 5, sparks: 44, speed: 560, life: 1.8, width: 3);
            if (s > flash - 0.25) canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: after ? 1 - ramp(s, flash, flash + 0.6) : ramp(s, flash - 0.25, flash)));
          }
        },
        bottom: [
          if (after && next != null)
            Opacity(
              opacity: ramp(s, settled + 2, settled + 2.5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Next: ${loud(next)}', style: const TextStyle(fontFamily: 'GoogleSans', fontSize: 18, fontWeight: FontWeight.w500, color: Colors.white)),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(value: r.volume / next.fromKg * ramp(s, settled + 2.2, settled + 3.4, Curves.easeOutCubic), minHeight: 14, color: Colors.white, backgroundColor: const Color(0x55702000)),
                ),
                const SizedBox(height: 4),
                Text('${grouped(r.volume)} of ${grouped(next.fromKg)} kg in one year', style: const TextStyle(fontFamily: 'GoogleSans', fontSize: 14, color: Colors.white)),
                const SizedBox(height: 14),
              ]),
            ),
          Container(
            width: double.infinity,
            height: 88,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFF23233A), width: 4)),
            child: FittedBox(
              alignment: Alignment.topLeft,
              fit: BoxFit.scaleDown,
              child: Text(says.substring(0, (says.length * typed).round()), style: const TextStyle(fontFamily: 'GoogleSans', fontSize: 19, height: 1.4, fontWeight: FontWeight.w500, color: Color(0xFF23233A))),
            ),
          ),
          const SizedBox(height: 8),
        ],
      );
    },
  );
}
