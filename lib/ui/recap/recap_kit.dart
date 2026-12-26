import 'dart:math';

import 'package:flutter/material.dart';

/// Every slide is laid out this wide and at least [recapHeight] tall, then scaled to the phone or to the shared picture.
const recapWidth = 360.0, recapHeight = 640.0;

/// One screen of the story. [build] depends only on the seconds since the slide opened, so holding it is a stopped clock
/// and the shared picture is its last moment.
class RecapSlide {
  const RecapSlide({required this.name, required this.seconds, required this.build, this.beats = const []});

  /// Used in the shared file's name.
  final String name;
  final double seconds;

  /// The moments the phone vibrates.
  final List<double> beats;
  final Widget Function(double s) build;
}

/// 0 to 1 while [s] goes from [from] to [to].
double ramp(double s, double from, double to, [Curve curve = Curves.linear]) => curve.transform(((s - from) / (to - from)).clamp(0.0, 1.0));

double mix(double a, double b, double t) => a + (b - a) * t;

/// 1,234,567
String grouped(num v) => v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

const recapMonths = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// A painter that draws through [draw]; the slides build a new one each frame.
class Art extends CustomPainter {
  const Art(this.draw);

  final void Function(Canvas canvas, Size size) draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);

  @override
  bool shouldRepaint(Art old) => true;
}

/// Full-screen art with text at the top and the bottom, clear of the story's progress bars.
class Scene extends StatelessWidget {
  const Scene({super.key, required this.art, this.top = const [], this.bottom = const [], this.align = CrossAxisAlignment.start});

  final void Function(Canvas, Size) art;
  final List<Widget> top, bottom;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        ClipRect(child: CustomPaint(painter: Art(art))),
        Positioned(left: 28, right: 28, top: 84, child: Column(crossAxisAlignment: align, children: top)),
        Positioned(left: 28, right: 28, bottom: 44, child: Column(crossAxisAlignment: align, children: bottom)),
      ]);
}

/// Text that rises into place at [at] seconds, and leaves at [until].
class Say extends StatelessWidget {
  const Say(this.text, this.s, {super.key, required this.at, this.until, this.size = 24, this.color = Colors.white, this.pop = false, this.line = false, this.center = false});

  final String text;
  final double s, at, size;
  final double? until;
  final Color color;

  /// Bounces in instead of rising. / Stays on one line and shrinks to fit.
  final bool pop, line, center;

  @override
  Widget build(BuildContext context) {
    final t = ramp(s, at, at + 0.5, Curves.easeOutCubic), out = until == null ? 0.0 : ramp(s, until!, until! + 0.25);
    final body = Text(
      text,
      maxLines: line ? 1 : null,
      textAlign: center ? TextAlign.center : null,
      style: TextStyle(
        fontFamily: 'GoogleSans',
        fontSize: size,
        height: size > 40 ? 1 : 1.25,
        letterSpacing: size > 40 ? -size * 0.03 : 0,
        fontWeight: FontWeight.w500,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Opacity(
      opacity: t * (1 - out),
      child: Transform(
        alignment: center ? Alignment.center : Alignment.centerLeft,
        transform: pop
            ? Matrix4.diagonal3Values(mix(0.3, 1, ramp(s, at, at + 0.7, Curves.easeOutBack)), mix(0.3, 1, ramp(s, at, at + 0.7, Curves.easeOutBack)), 1)
            : Matrix4.translationValues(0, 18 * (1 - t), 0),
        child: line ? FittedBox(fit: BoxFit.scaleDown, alignment: center ? Alignment.center : Alignment.centerLeft, child: body) : body,
      ),
    );
  }
}

Paint stroke(Color c, double width, {BlendMode blend = BlendMode.srcOver}) => Paint()
  ..color = c
  ..strokeWidth = width
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..blendMode = blend;

/// [path] as a neon tube: wide faint strokes under a bright one. A blur per frame would be too slow.
void neon(Canvas canvas, Path path, Color c, {double width = 2.4, double alpha = 1}) {
  for (final (w, a) in const [(7.0, 0.07), (4.0, 0.14), (2.0, 0.3), (1.0, 1.0)]) {
    canvas.drawPath(path, stroke(c.withValues(alpha: a * alpha), width * w, blend: BlendMode.plus));
  }
  canvas.drawPath(path, stroke(Colors.white.withValues(alpha: 0.7 * alpha), width * 0.4));
}

/// A soft round light.
void glow(Canvas canvas, Offset at, double radius, Color c) => canvas.drawCircle(
    at,
    radius,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(colors: [c, c.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: at, radius: radius)));

void backdrop(Canvas canvas, Size size, List<Color> colors) => canvas.drawRect(Offset.zero & size,
    Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors).createShader(Offset.zero & size));

/// Slow specks of light, the same ones every time.
void dust(Canvas canvas, Size size, double s, Color c, {int n = 40, int seed = 7, double rise = 8}) {
  final r = Random(seed);
  for (var i = 0; i < n; i++) {
    final x = r.nextDouble() * size.width, y0 = r.nextDouble() * size.height, z = 0.3 + r.nextDouble(), phase = r.nextDouble() * 2 * pi;
    canvas.drawCircle(Offset(x + sin(s * 0.6 + phase) * 6, (y0 - s * rise * z) % size.height), z * 1.1,
        Paint()..color = c.withValues(alpha: c.a * (0.35 + 0.35 * sin(s * 2 + phase))));
  }
}

/// One firework burst [age] seconds after it went off: sparks slowed by the air and pulled down.
void burst(Canvas canvas, Offset at, double age, Color c, {int seed = 0, int sparks = 28, double speed = 260, double life = 1.6, double width = 2.2}) {
  if (age < 0 || age > life) return;
  final r = Random(seed), fade = 1 - age / life;
  Offset where(double angle, double v, double t) => at + Offset(cos(angle), sin(angle)) * (v * (1 - exp(-3 * t)) / 3) + Offset(0, 34 * t * t);
  final path = Path();
  for (var i = 0; i < sparks; i++) {
    final a = i / sparks * 2 * pi + r.nextDouble() * 0.2, v = speed * (0.65 + 0.35 * r.nextDouble());
    final p = where(a, v, age), q = where(a, v, max(0, age - 0.08 - age * 0.09));
    path
      ..moveTo(q.dx, q.dy)
      ..lineTo(p.dx, p.dy);
  }
  canvas.drawPath(path, stroke(c.withValues(alpha: 0.25 * fade), width * 3, blend: BlendMode.plus));
  canvas.drawPath(path, stroke(Color.lerp(c, Colors.white, max(0, 1 - age * 3))!.withValues(alpha: fade), width));
  if (age < 0.25) glow(canvas, at, speed * 0.35, c.withValues(alpha: 0.7 * (1 - age / 0.25)));
}

/// Paper confetti thrown up from the bottom at second 0 of [age].
void confetti(Canvas canvas, Size size, double age, List<Color> colors, {int n = 90}) {
  if (age < 0) return;
  final r = Random(3);
  for (var i = 0; i < n; i++) {
    final side = i.isEven ? -1.0 : 1.0, x0 = size.width / 2 - side * size.width * 0.55;
    final vx = side * (60 + r.nextDouble() * 330), vy = -(420 + r.nextDouble() * 520), spin = r.nextDouble() * 9 + 3, w = 5 + r.nextDouble() * 6;
    final drag = (1 - exp(-1.4 * age)) / 1.4;
    final p = Offset(x0 + vx * drag, size.height * 0.8 + vy * drag + 95 * age * age);
    if (p.dy > size.height + 20) continue;
    canvas
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(age * spin)
      ..scale(1, cos(age * spin * 1.3));
    canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: w, height: w * 0.6), Paint()..color = colors[i % colors.length]);
    canvas.restore();
  }
}

/// [points] as [n] points at equal distances along their line.
List<Offset> resample(List<Offset> points, int n) {
  final at = [0.0];
  for (var i = 1; i < points.length; i++) {
    at.add(at.last + (points[i] - points[i - 1]).distance);
  }
  if (at.last == 0) return List.filled(n, points.first);
  var j = 0;
  return [
    for (var i = 0; i < n; i++)
      () {
        final d = at.last * i / (n - 1);
        while (j < at.length - 2 && at[j + 1] < d) {
          j++;
        }
        final span = at[j + 1] - at[j];
        return Offset.lerp(points[j], points[j + 1], span == 0 ? 0 : ((d - at[j]) / span).clamp(0.0, 1.0))!;
      }(),
  ];
}

/// A route as flat points around (0, 0), its longer side 2 wide, north up.
List<Offset> flatRoute(List<(double, double)> route, int n) {
  final k = cos(route.first.$1 * pi / 180);
  final p = [for (final (lat, lon) in route) Offset((lon - route.first.$2) * k, route.first.$1 - lat)];
  var box = Rect.fromPoints(p.first, p.first);
  for (final o in p) {
    box = box.expandToInclude(Rect.fromPoints(o, o));
  }
  final scale = box.longestSide == 0 ? 0.0 : 2 / box.longestSide;
  return resample([for (final o in p) (o - box.center) * scale], n);
}

Path lineThrough(Iterable<Offset> points) {
  final path = Path();
  var first = true;
  for (final p in points) {
    first ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    first = false;
  }
  return path;
}

/// The bend of a two-part limb of [len] + [len] from [a] to [b]; [side] picks which way it bends.
Offset joint(Offset a, Offset b, double len, double side) {
  final d = b - a, half = d.distance / 2, h = sqrt(max(0, len * len - half * half));
  return (a + b) / 2 + (d.distance == 0 ? Offset.zero : Offset(-d.dy, d.dx) / d.distance * h * side);
}
