import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/recap.dart';
import '../../data/records.dart' show fmtNum;
import '../../data/running.dart';
import 'recap_kit.dart';

const _cyan = Color(0xFF4DF3E6), _blue = Color(0xFF5A86FF), _violet = Color(0xFFC05CFF), _lime = Color(0xFFE4FF3D), _ink = Color(0xFF1B0B12);

Color _strandColor(double t) => t < 0.5 ? Color.lerp(_cyan, _blue, t * 2)! : Color.lerp(_blue, _violet, t * 2 - 1)!;

/// Digit [c] as one pen stroke in a box 0.62 wide and 1 tall.
Path _digit(String c) {
  final p = Path();
  switch (c) {
    case '0':
      p.addOval(const Rect.fromLTRB(0.02, 0, 0.6, 1));
    case '1':
      p
        ..moveTo(0.12, 0.2)
        ..lineTo(0.36, 0)
        ..lineTo(0.36, 1);
    case '2':
      p
        ..moveTo(0.04, 0.27)
        ..cubicTo(0.04, -0.09, 0.6, -0.1, 0.6, 0.28)
        ..cubicTo(0.6, 0.52, 0.2, 0.72, 0.03, 1)
        ..lineTo(0.62, 1);
    case '3':
      p
        ..moveTo(0.05, 0.16)
        ..cubicTo(0.16, -0.06, 0.58, -0.06, 0.58, 0.25)
        ..cubicTo(0.58, 0.44, 0.4, 0.48, 0.26, 0.48)
        ..cubicTo(0.44, 0.48, 0.62, 0.54, 0.62, 0.74)
        ..cubicTo(0.62, 1.06, 0.14, 1.08, 0.02, 0.82);
    case '4':
      p
        ..moveTo(0.46, 1)
        ..lineTo(0.46, 0)
        ..lineTo(0, 0.7)
        ..lineTo(0.62, 0.7);
    case '5':
      p
        ..moveTo(0.56, 0)
        ..lineTo(0.12, 0)
        ..lineTo(0.07, 0.44)
        ..cubicTo(0.25, 0.3, 0.62, 0.34, 0.62, 0.68)
        ..cubicTo(0.62, 1.06, 0.14, 1.08, 0.01, 0.84);
    case '6':
      p
        ..moveTo(0.5, 0.02)
        ..cubicTo(0.2, 0.12, 0.02, 0.42, 0.02, 0.68)
        ..cubicTo(0.02, 1.1, 0.6, 1.1, 0.6, 0.68)
        ..cubicTo(0.6, 0.3, 0.08, 0.3, 0.03, 0.64);
    case '7':
      p
        ..moveTo(0.02, 0)
        ..lineTo(0.6, 0)
        ..lineTo(0.2, 1);
    case '8':
      p
        ..moveTo(0.31, 0.47)
        ..cubicTo(-0.02, 0.4, 0, 0, 0.31, 0)
        ..cubicTo(0.62, 0, 0.64, 0.4, 0.31, 0.47)
        ..cubicTo(-0.1, 0.55, -0.08, 1, 0.31, 1)
        ..cubicTo(0.7, 1, 0.72, 0.55, 0.31, 0.47);
    default: // 9
      p
        ..moveTo(0.12, 0.98)
        ..cubicTo(0.42, 0.88, 0.6, 0.58, 0.6, 0.32)
        ..cubicTo(0.6, -0.1, 0.02, -0.1, 0.02, 0.32)
        ..cubicTo(0.02, 0.7, 0.54, 0.7, 0.59, 0.36);
  }
  return p;
}

typedef _Strand = ({List<Offset> flower, List<Offset> digit, double tone});

const _points = 44;

/// One strand of light per route (routes repeat when there are few): first a petal of a flower, every route from the same spark,
/// then a piece of one of the year's digits. Units: the flower's radius is 1, the digits are placed in canvas points around the middle.
List<_Strand> _strands(YearRecap r) {
  final n = max(28, r.routes.length), digits = '${r.year}';
  final petals = <List<Offset>>[];
  for (final route in r.routes) {
    final flat = flatRoute(route, _points);
    var reach = 0.01;
    for (final p in flat) {
      reach = max(reach, (p - flat.first).distance);
    }
    petals.add([for (final p in flat) (p - flat.first) / reach]);
  }
  if (petals.isEmpty) petals.add([for (var i = 0; i < _points; i++) Offset(i / (_points - 1), sin(i / _points * pi * 2) * 0.12)]);
  return [
    for (var i = 0; i < n; i++)
      () {
        final petal = petals[i % petals.length], d = i % digits.length, part = i ~/ digits.length, parts = (n - d + digits.length - 1) ~/ digits.length;
        final far = petal.reduce((a, b) => a.distance > b.distance ? a : b);
        final turn = i / n * 2 * pi - far.direction, reach = 0.72 + 0.28 * ((i * 7) % 5) / 4;
        final m = _digit(digits[d]).computeMetrics().first;
        return (
          flower: [for (final p in petal) Offset(p.dx * cos(turn) - p.dy * sin(turn), p.dx * sin(turn) + p.dy * cos(turn)) * reach],
          digit: [
            for (var k = 0; k < _points; k++)
              () {
                final o = m.getTangentForOffset(m.length * (part + k / (_points - 1)) / parts)!.position;
                return Offset((d.isEven ? -146 : 20) + o.dx * 205, (d < 2 ? -222 : 22) + o.dy * 200);
              }(),
          ],
          tone: i / n,
        );
      }(),
  ];
}

/// The strands [grown] (0 to 1) out of the spark and [formed] (0 to 1) into the year, around [mid].
void _paintStrands(Canvas canvas, Offset mid, List<_Strand> strands, {required double radius, required double grown, required double formed, double s = 0, double width = 2.2}) {
  final spin = s * 0.16;
  for (final (i, st) in strands.indexed) {
    final late = (i * 11 % strands.length) / strands.length;
    final g = ramp(grown, late * 0.35, 0.65 + late * 0.35, Curves.easeInOutSine), f = ramp(formed, late * 0.45, 0.55 + late * 0.45, Curves.easeInOutCubic);
    if (g == 0) continue;
    final count = max(2, (g * _points).round()), swirl = spin + f * (1 - f) * 5 * (i.isEven ? 1 : -1);
    final pts = [
      for (var k = 0; k < count; k++)
        () {
          final a = st.flower[k] * radius * (1 - 0.12 * f);
          final o = Offset(a.dx * cos(swirl) - a.dy * sin(swirl), a.dx * sin(swirl) + a.dy * cos(swirl));
          return mid + Offset.lerp(o, st.digit[k], f)!;
        }(),
    ];
    final color = _strandColor((st.tone + s * 0.05) % 1);
    neon(canvas, lineThrough(pts), color, width: mix(width * 0.7, width * 1.7, f), alpha: mix(0.8, 1, f));
    if (g < 1) glow(canvas, pts.last, 11, color);
    if (f == 1) {
      // A pulse runs along the finished digit.
      final head = ((s * 0.55 + (i ~/ 4) * 0.13) % 1 * _points).floor();
      glow(canvas, pts[min(head, pts.length - 1)], 13, Colors.white.withValues(alpha: 0.7));
    }
  }
}

/// The flower of routes alone, for the recap's card.
void Function(Canvas, Offset, double) routeFlower(YearRecap r) {
  final strands = _strands(r);
  return (canvas, mid, radius) => _paintStrands(canvas, mid, strands, radius: radius, grown: 1, formed: 0, width: 1.6);
}

RecapSlide igniteSlide(YearRecap r) {
  final strands = _strands(r), n = r.routes.length;
  return RecapSlide(
    name: 'year',
    seconds: 8,
    beats: const [0.6, 5.05],
    build: (s) => Scene(
      art: (canvas, size) {
        // Between the texts, smaller when the picture is short.
        final mid = Offset(size.width / 2, 150 + (size.height - 240) / 2), fit = min(1.0, (size.height - 240) / 470);
        backdrop(canvas, size, const [Color(0xFF070A1F), Color(0xFF1A0E45), Color(0xFF070A1F)]);
        dust(canvas, size, s, Colors.white70);
        final hit = ramp(s, 5.05, 6.2, Curves.easeOutCubic), breath = 1 + 0.015 * sin(s * 2.4), inhale = 1 - 0.14 * sin(pi * ramp(s, 3.2, 3.9));
        glow(canvas, mid, 210 * ramp(s, 0.3, 3.2), _violet.withValues(alpha: 0.26 * (1 - ramp(s, 3.6, 5))));
        canvas
          ..save()
          ..translate(mid.dx, mid.dy)
          ..scale(fit * (breath * inhale + 0.05 * sin(pi * ramp(s, 5.05, 5.5))))
          ..translate(-mid.dx, -mid.dy);
        _paintStrands(canvas, mid, strands, radius: 165, grown: ramp(s, 0.6, 3.3), formed: ramp(s, 3.6, 5.1), s: s);
        canvas.restore();
        final spark = ramp(s, 0, 0.6) * (1 - ramp(s, 3.4, 4));
        glow(canvas, mid, (24 + 6 * sin(s * 9)) * spark, Colors.white.withValues(alpha: spark));
        if (hit > 0 && hit < 1) {
          canvas.drawCircle(mid, 60 + 420 * hit, stroke(Colors.white.withValues(alpha: 0.5 * (1 - hit)), 26 * (1 - hit), blend: BlendMode.plus));
          canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: 0.35 * (1 - ramp(s, 5.05, 5.4))));
        }
      },
      top: [
        Stack(children: [
          Say(n == 0 ? 'Every rep.' : '$n route${n == 1 ? '' : 's'}.', s, at: 0.5, until: 3.5, size: 46, line: true),
          Say('One year.', s, at: 5.2, size: 46, line: true),
        ]),
      ],
      bottom: [
        Say(n == 0 ? 'Here is what you did with it.' : 'Your own legs drew this.', s, at: 5.7, size: 22, color: Colors.white70),
      ],
    ),
  );
}

/// A runner heading right, [phase] in radians of the stride, [h] tall, standing on [ground].
void _runner(Canvas canvas, Offset ground, double h, double phase, Color c) {
  final leg = h * 0.27, arm = h * 0.17, lean = 0.2;
  final hip = ground + Offset(0, -h * 0.5 - h * 0.045 * cos(phase * 2).abs());
  Offset dir(double a, double len) => Offset(sin(a), cos(a)) * len;
  final neck = hip + dir(pi - lean, h * 0.3), head = neck + dir(pi - lean - 0.12, h * 0.13);
  final limb = stroke(c, h * 0.075);
  for (final side in [pi, 0.0]) {
    final p = phase + side;
    final thigh = 0.18 + 0.8 * sin(p), knee = 0.3 + 1.35 * max(0.0, cos(p + 0.35));
    final k = hip + dir(thigh, leg), f = k + dir(thigh - knee, leg);
    canvas.drawPath(lineThrough([hip, k, f, f + dir(thigh - knee + 1.45, h * 0.075)]), limb);
    final up = -0.95 * sin(p) - 0.15, e = neck + dir(up, arm);
    canvas.drawPath(lineThrough([neck, e, e + dir(up + 1.6, arm)]), stroke(c, h * 0.06));
  }
  canvas.drawLine(neck, hip, stroke(c, h * 0.12));
  canvas.drawCircle(head, h * 0.075, Paint()..color = c);
}

/// Null without Runs in both years.
RecapSlide? raceSlide(YearRecap r) {
  final mine = r.runs.km, ghost = r.lastYear.km, top = max(mine, ghost);
  if (mine <= 0 || ghost <= 0) return null;
  const go = 1.0, end = 6.0, perKm = 34.0;
  final won = mine >= ghost, ratio = mine / ghost;
  double kmAt(double s) => top * ramp(s, go, end, const Cubic(0.35, 0, 0.75, 1));
  String km(double v) => '${fmtNum(v)} km';
  final q = r.quietest;
  return RecapSlide(
    name: 'race',
    seconds: 10,
    beats: const [go, end],
    build: (s) {
      final now = kmAt(s), done = s >= end;
      return Scene(
        art: (canvas, size) {
          backdrop(canvas, size, const [Color(0xFFFF7A3D), Color(0xFFFF4B4B)]);
          final ground = size.height * 0.66, world = now * perKm + s * 30;
          canvas.drawCircle(Offset(size.width * 0.68, ground - 130), 118, Paint()..color = const Color(0xFFFFD166));
          // Hills far away, then the road with a post every 10 km.
          for (final (depth, base, tall, color) in const [(0.12, -6.0, 60.0, Color(0xFFF2543F)), (0.3, 4.0, 34.0, Color(0xFFD93A3F))]) {
            final hills = Path()..moveTo(0, size.height);
            for (var x = 0.0; x <= size.width + 6; x += 6) {
              final w = x + world * depth;
              hills.lineTo(x, ground + base - tall * (0.5 + 0.5 * sin(w * 0.013) * cos(w * 0.0061 + 1)));
            }
            canvas.drawPath(hills..lineTo(size.width + 6, size.height), Paint()..color = color);
          }
          canvas.drawRect(Rect.fromLTRB(0, ground, size.width, size.height), Paint()..color = _ink);
          for (var x = -(world % 70); x < size.width; x += 70) {
            canvas.drawLine(Offset(x, ground + 34), Offset(x + 34, ground + 34), stroke(Colors.white24, 4));
          }
          const me = 190.0;
          for (var post = 10; post <= top; post += 10) {
            final x = me + (post - now) * perKm - (done ? (s - end) * 30 : 0);
            if (x < -40 || x > size.width + 40) continue;
            canvas.drawLine(Offset(x, ground), Offset(x, ground - 96), stroke(_ink, 4));
            canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, ground - 108), width: 46, height: 26), const Radius.circular(6)), Paint()..color = _ink);
            _label(canvas, '$post', Offset(x, ground - 108), 15, Colors.white);
          }
          final fast = ramp(s, go, go + 1) * (1 - ramp(s, end - 0.3, end + 0.4)), rnd = Random(5);
          for (var i = 0; i < 16; i++) {
            final y = ground - 20 - rnd.nextDouble() * 330, x = size.width - ((s * (900 + rnd.nextDouble() * 700) + i * 97) % (size.width + 200));
            canvas.drawLine(Offset(x, y), Offset(x + 90, y), stroke(Colors.white.withValues(alpha: 0.4 * fast), 2));
          }
          final phase = 2 * pi * (min(s, end) * 2.7 + max(0, s - end) * 1.5);
          // Both run level until the shorter year is used up; that one then falls behind the camera.
          final lesser = min(mine, ghost), behind = max(0.0, now - lesser) * perKm + (now >= lesser ? max(0, s - end) * 30 : 0);
          void other(double x) {
            if (x < -60) return;
            canvas.saveLayer(null, Paint()..color = Colors.white.withValues(alpha: 0.6)); // see-through as a whole, not limb by limb
            _runner(canvas, Offset(x, ground), 132, now < lesser ? phase + 1 : 1.2, Colors.white);
            canvas.restore();
            _label(canvas, won ? '${r.year - 1}' : '${r.year}', Offset(x, ground - 154), 15, Colors.white);
          }

          other(92 - behind);
          _runner(canvas, Offset(me, ground), 156, phase, _ink);
          if (!done) _label(canvas, won ? '${r.year}' : '${r.year - 1}', Offset(me + 14, ground - 184), 18, _ink);
          confetti(canvas, size, s - end, const [_lime, Colors.white, Color(0xFFFFD166), _ink]);
        },
        top: [
          Stack(children: [
            Say('You\nvs. last year’s you', s, at: 0.1, until: end - 0.2, size: 34, color: _ink),
            Say('${fmtNum(ratio)}×', s, at: end, size: 120, color: _ink, pop: true, line: true),
          ]),
          Say(won ? 'the distance of ${r.year - 1}' : 'the distance. ${r.year - 1} wins this one.', s, at: end + 0.4, size: 22, color: _ink),
        ],
        bottom: [
          Say(done ? km(mine) : km(won ? now : min(now, mine)), s, at: go, size: 52, line: true),
          Say('against ${km(ghost)} in ${r.year - 1}', s, at: end + 0.7, size: 18, color: Colors.white70),
          const SizedBox(height: 8),
          if (q != null) Say('${recapMonths[q.month - 1]}: ${km(q.km)}. We don’t talk about ${recapMonths[q.month - 1]}.', s, at: end + 1.6, size: 18, color: _lime),
        ],
      );
    },
  );
}

void _label(Canvas canvas, String text, Offset mid, double size, Color c) {
  final t = TextPainter(text: TextSpan(text: text, style: TextStyle(fontFamily: 'GoogleSans', fontSize: size, fontWeight: FontWeight.w500, color: c)), textDirection: TextDirection.ltr)..layout();
  t.paint(canvas, mid - Offset(t.width / 2, t.height / 2));
  t.dispose();
}

/// Null when the longest Run has no route to draw.
RecapSlide? longestSlide(YearRecap r) {
  final run = r.longest, route = parseRoute(run?.route);
  if (run == null || route.length < 2) return null;
  const n = 220, from = 0.7, to = 5.2;
  final north = flatRoute(route, n), km = run.distanceKm!, at = run.startedAt.toLocal();
  // Turned so its long way lies across the screen; the camera ends a little to its side.
  var long = const Offset(1, 0);
  for (final p in north) {
    for (final q in north) {
      if ((p - q).distance > long.distance) long = p - q;
    }
  }
  final turn = -atan(long.dy / (long.dx == 0 ? 1e-9 : long.dx)), size0 = 2 / max(2.0, long.distance);
  final turned = [for (final p in north) Offset(p.dx * cos(turn) - p.dy * sin(turn), p.dx * sin(turn) + p.dy * cos(turn)) * size0];
  var box = Rect.fromPoints(turned.first, turned.first);
  for (final p in turned) {
    box = box.expandToInclude(Rect.fromPoints(p, p));
  }
  final flat = [for (final p in turned) p - box.center];
  return RecapSlide(
    name: 'longest',
    seconds: 8.5,
    beats: const [to],
    build: (s) {
      final drawn = ramp(s, from, to, Curves.easeInOutSine);
      return Scene(
        art: (canvas, size) {
          backdrop(canvas, size, const [Color(0xFF7B2BFF), Color(0xFF4A12C9), Color(0xFF1E0766)]);
          final mid = Offset(size.width / 2, size.height * 0.6);
          final yaw = -2 + 1.35 * ramp(s, 0, 8.5, Curves.easeOutCubic), tilt = mix(0.6, 0.85, ramp(s, to, 7.5, Curves.easeInOut));
          // The ground plane turned by [yaw] and seen at a slant; [up] lifts a point off it.
          Offset see(Offset p, [double up = 0]) {
            final x = p.dx * cos(yaw) - p.dy * sin(yaw), y = p.dx * sin(yaw) + p.dy * cos(yaw), depth = 1 / (1 - 0.22 * y);
            return mid + Offset(x * 158 * depth, (y * 158 * tilt - up * 158) * depth);
          }

          for (var i = -6; i <= 6; i++) {
            final g = i / 4, line = stroke(Colors.white.withValues(alpha: 0.10 * ramp(s, 0, 1)), 1);
            canvas
              ..drawLine(see(Offset(g, -1.5)), see(Offset(g, 1.5)), line)
              ..drawLine(see(Offset(-1.5, g)), see(Offset(1.5, g)), line);
          }
          final count = max(2, (drawn * n).round()), high = 0.3 + 0.03 * sin(s * 2);
          final ground = [for (var i = 0; i < count; i++) see(flat[i])], crest = [for (var i = 0; i < count; i++) see(flat[i], high)];
          canvas.drawPath(lineThrough(ground), stroke(const Color(0x66000000), 5));
          // A curtain of light hangs from the route to the ground.
          for (var i = 0; i < count - 1; i++) {
            final quad = Path()..addPolygon([crest[i], crest[i + 1], ground[i + 1], ground[i]], true);
            canvas.drawPath(quad, Paint()
                  ..blendMode = BlendMode.plus
                  ..color = const Color(0xFFFF9A3D).withValues(alpha: 0.24 + 0.1 * sin(i * 0.2 - s * 5)));
          }
          canvas.drawPath(lineThrough(crest), stroke(_lime.withValues(alpha: 0.25), 9));
          canvas.drawPath(lineThrough(crest), stroke(_lime, 3.4));
          for (var k = 1; k <= km; k++) {
            final i = (k / km * (n - 1)).round(), born = drawn * (n - 1) - i;
            if (born < 0) continue;
            final pop = ramp(born, 0, 14, Curves.easeOutBack), tip = see(flat[i], high + 0.16 * pop);
            canvas.drawLine(see(flat[i], high), tip, stroke(Colors.white, 1.6));
            canvas.drawCircle(tip, 10 * pop, Paint()..color = Colors.white);
            if (pop > 0.8) _label(canvas, '$k', tip, 12, const Color(0xFF3A0CA3));
          }
          if (drawn > 0 && drawn < 1) {
            glow(canvas, crest.last, 34, Colors.white);
            final rnd = Random((s * 30).floor());
            for (var i = 0; i < 10; i++) {
              final a = rnd.nextDouble() * 2 * pi, d = rnd.nextDouble() * 24;
              canvas.drawCircle(crest.last + Offset(cos(a), sin(a)) * d, 1.4, Paint()..color = _lime);
            }
          }
          burst(canvas, crest.last, s - to, _lime, speed: 420, sparks: 40);
          burst(canvas, crest.last, s - to - 0.15, Colors.white, seed: 2, speed: 300);
        },
        top: [
          Say(r.longestEver ? 'Your longest run. Ever.' : 'Your longest run of ${r.year}', s, at: 0.2, size: 24),
          Say('${(km * drawn).toStringAsFixed(1)} km', s, at: 0.6, size: 92, color: _lime, line: true),
        ],
        bottom: [
          Say('${at.day} ${recapMonths[at.month - 1]}. The couch didn’t recognise you.', s, at: to + 0.5, size: 22),
        ],
      );
    },
  );
}

const _sky = <(double, Color, Color)>[
  (4, Color(0xFF0B1038), Color(0xFF2A1F5E)),
  (6.5, Color(0xFF4A5BB5), Color(0xFFFF9E7A)),
  (9, Color(0xFF3E9BFF), Color(0xFFBDE6FF)),
  (16, Color(0xFF3388F5), Color(0xFFCDEBFF)),
  (18.2, Color(0xFF7A3E9D), Color(0xFFFF8A4C)),
  (19.8, Color(0xFF2B1B62), Color(0xFFD9487D)),
  (21.5, Color(0xFF0A0E33), Color(0xFF3A226B)),
  (28, Color(0xFF070922), Color(0xFF1B1548)),
];

/// The year's start hours as a city: one tower per hour, one lit window per Run. Null under 5 Runs.
RecapSlide? skylineSlide(YearRecap r) {
  final type = r.runner;
  if (type == null || r.runs.count < 5) return null;
  // Hours run 4:00 to 3:00 the next morning, so a night out stays in one piece.
  final count = [for (var i = 0; i < 24; i++) r.runHours[(i + 4) % 24]];
  var a = count.indexWhere((n) => n > 0), b = count.lastIndexWhere((n) => n > 0);
  while (b - a < 13) {
    if (a > 0) a--;
    if (b < 23 && b - a < 13) b++;
  }
  final most = count.reduce(max), mine = [for (var i = 0; i < 24; i++) if (RunnerType.at((i + 4) % 24) == type) count[i]].reduce((x, y) => x + y);
  final (title, fact, joke) = switch (type) {
    RunnerType.night => ('Night\nrunner', 'started after 18:00', 'The owls know you by name.'),
    RunnerType.earlyBird => ('Early\nbird', 'started before 10:00', 'Roosters set their alarm by you.'),
    RunnerType.daylight => ('Daylight\nrunner', 'started between 10:00 and 18:00', 'Sunscreen brands should call you.'),
  };
  const from = 0.6, to = 5.6;
  return RecapSlide(
    name: 'runner-type',
    seconds: 9,
    beats: const [to + 0.2],
    build: (s) {
      final hour = mix(a + 4.0, b + 5.0, ramp(s, from, to)), clock = min(hour, b + 4.99);
      final i = max(1, _sky.indexWhere((k) => k.$1 >= hour)), p = _sky[i - 1], q = _sky[i], t = ramp(hour, p.$1, q.$1);
      final night = ramp(hour, 18.5, 20.5) + (1 - ramp(hour, 5, 6.5));
      return Scene(
        art: (canvas, size) {
          backdrop(canvas, size, [Color.lerp(p.$2, q.$2, t)!, Color.lerp(p.$3, q.$3, t)!]);
          final ground = size.height - 152, rnd = Random(11);
          for (var k = 0; k < 70; k++) {
            final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * ground * 0.75), tw = 0.5 + 0.5 * sin(s * 3 + k * 1.7);
            canvas.drawCircle(o, 0.7 + rnd.nextDouble(), Paint()..color = Colors.white.withValues(alpha: night.clamp(0, 1) * tw));
          }
          // The sun crosses from 6 to 19, the moon follows it.
          Offset arc(double k) => Offset(mix(-30, size.width + 30, k), ground - 90 - sin(k * pi) * size.height * 0.36);
          final sun = arc((hour - 6) / 13), moon = arc(((hour - 18) / 7).clamp(-0.2, 0.8));
          if (hour > 5.5 && hour < 19.6) {
            canvas.drawCircle(sun, 130, Paint()..shader = const RadialGradient(colors: [Color(0xAAFFF0C0), Color(0x00FFF0C0)]).createShader(Rect.fromCircle(center: sun, radius: 130)));
            canvas.drawCircle(sun, 30, Paint()..color = Color.lerp(const Color(0xFFFFF3C4), const Color(0xFFFF7A45), ramp(hour, 15.5, 18.5))!);
          }
          if (hour > 18.3) {
            glow(canvas, moon, 90, const Color(0x55CFE0FF));
            canvas.drawPath(
                Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: moon, radius: 25)), Path()..addOval(Rect.fromCircle(center: moon + const Offset(11, -7), radius: 21))),
                Paint()..color = const Color(0xFFF4F1DE));
          }
          final n = b - a + 1, wide = (size.width - 20) / n, floor = min(19.0, 230 / most), dark = Color.lerp(const Color(0xFF274B7A), const Color(0xFF0B0B22), ramp(hour, 15, 20))!;
          final far = Path();
          for (var k = 0; k < 14; k++) {
            far.addRect(Rect.fromLTRB(k * size.width / 14, ground - 46 - rnd.nextDouble() * 80, (k + 1) * size.width / 14, ground));
          }
          canvas.drawPath(far, Paint()..color = dark.withValues(alpha: 0.35));
          for (var k = a; k <= b; k++) {
            final x = 10 + (k - a) * wide, up = ramp(hour, k + 3.6, k + 4.6, Curves.easeOutBack), h = 20 + (k * 7 % 4) * 5 + count[k] * floor * up;
            final own = RunnerType.at((k + 4) % 24) == type;
            canvas.drawRect(Rect.fromLTRB(x + 1, ground - h - (count[k] > 0 ? 8 : 0), x + wide - 1, size.height), Paint()..color = dark);
            if (count[k] == most) canvas.drawLine(Offset(x + wide / 2, ground - h - 8), Offset(x + wide / 2, ground - h - 26 * up), stroke(dark, 2));
            for (var w = 0; w < count[k]; w++) {
              if (hour < k + 4 + w / count[k]) break;
              final win = Rect.fromLTRB(x + wide * 0.24, ground - 14 - (w + 1) * floor, x + wide * 0.76, ground - 14 - (w + 1) * floor + floor * 0.6);
              if (own) glow(canvas, win.center, wide * 0.9, const Color(0x55FFC94D));
              canvas.drawRRect(RRect.fromRectAndRadius(win, const Radius.circular(1.5)), Paint()..color = own ? const Color(0xFFFFD75E) : const Color(0xFFFFF1C2).withValues(alpha: 0.75));
            }
          }
          canvas.drawRect(Rect.fromLTRB(0, ground, size.width, size.height), Paint()..color = dark);
          for (var k = a; k <= b; k += 3) {
            _label(canvas, '${(k + 4) % 24}', Offset(10 + (k - a + 0.5) * wide, ground + 12), 12, Colors.white60);
          }
        },
        top: [
          Stack(children: [
            Say('${(clock.floor() % 24).toString().padLeft(2, '0')}:${((clock % 1) * 60).floor().toString().padLeft(2, '0')}', s, at: 0.1, until: to, size: 84, line: true),
            Say(title, s, at: to + 0.2, size: 68, pop: true),
          ]),
          Say('When do you run?', s, at: 0.3, until: to, size: 22),
        ],
        bottom: [
          Say('$mine of ${r.runs.count} runs $fact. $joke', s, at: to + 0.8, size: 20),
        ],
      );
    },
  );
}
