import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../data/recap.dart';
import '../core/share_file.dart';
import 'recap_kit.dart';
import 'recap_slides.dart';

/// The Year recap: slides that play by themselves. Tap right or left to move, hold to pause, share any slide as a picture.
/// With the phone's animations off, each slide shows its last moment and waits for a tap.
class RecapScreen extends StatefulWidget {
  const RecapScreen({super.key, required this.recap, required this.exerciseName, required this.loadType});

  final YearRecap recap;
  final String Function(String exerciseId) exerciseName, loadType;

  @override
  State<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<RecapScreen> with SingleTickerProviderStateMixin {
  late final List<RecapSlide> _slides = recapSlides(widget.recap, widget.exerciseName, widget.loadType);
  late final AnimationController _clock = AnimationController(vsync: this)
    ..addListener(_vibrate)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && !_still && !_last) _go(_i + 1);
    });
  final _picture = GlobalKey();
  final _held = Stopwatch();
  int _i = 0;
  int? _under; // the slide the current one opens over
  double _felt = 0;
  bool _still = false, _started = false, _sharing = false;

  bool get _last => _i == _slides.length - 1;
  double get _seconds => _clock.value * _slides[_i].seconds;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (!_started) _play();
    _started = true;
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _play() {
    _felt = 0;
    _clock.duration = Duration(milliseconds: (_slides[_i].seconds * 1000).round());
    _still ? _clock.value = 1 : _clock.forward(from: 0);
  }

  void _go(int i) {
    if (i < 0 || i >= _slides.length) return _resume();
    setState(() {
      _under = _still || i <= _i ? null : _i;
      _i = i;
    });
    _play();
  }

  void _resume() {
    if (!_still && !_sharing && _clock.value < 1) _clock.forward();
  }

  void _vibrate() {
    final now = _seconds;
    if (!_still && _slides[_i].beats.any((b) => b > _felt && b <= now)) HapticFeedback.heavyImpact();
    _felt = now;
  }

  Future<void> _share() async {
    _clock.stop();
    setState(() => _sharing = true);
    await tryShare(context, 'share_recap', () async {
      await WidgetsBinding.instance.endOfFrame;
      final image = await (_picture.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1080 / recapWidth);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await shareFile('timburr-${widget.recap.year}-${_slides[_i].name}.png', png!.buffer.asUint8List(), 'image/png');
    });
    if (!mounted) return;
    setState(() => _sharing = false);
    _resume();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: MediaQuery.withNoTextScaling(
          // Ends above the navigation bar, which would cover the last line.
          child: SafeArea(
            top: false,
            child: LayoutBuilder(builder: (context, box) {
              final height = (recapWidth * box.maxHeight / box.maxWidth).clamp(recapHeight, 900.0);
              Widget fit(Widget child, {double? h, Key? key}) => FittedBox(child: RepaintBoundary(key: key, child: SizedBox(width: recapWidth, height: h ?? height, child: child)));
              return Stack(fit: StackFit.expand, children: [
                // The shared picture is drawn behind the story, which covers it.
                if (_sharing)
                  fit(
                      key: _picture,
                      h: recapHeight,
                      Stack(fit: StackFit.expand, children: [
                        _slides[_i].build(_slides[_i].seconds),
                        Positioned(left: 28, top: 36, child: Text('Timburr · ${widget.recap.year}', style: const TextStyle(fontFamily: 'GoogleSans', fontSize: 14, color: Colors.white70))),
                      ])),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) {
                    _held
                      ..reset()
                      ..start();
                    _clock.stop();
                  },
                  onTapCancel: _resume,
                  onTapUp: (d) => _held.elapsedMilliseconds > 250 ? _resume() : _go(d.localPosition.dx < box.maxWidth / 3 ? _i - 1 : _i + 1),
                  child: AnimatedBuilder(
                    animation: _clock,
                    builder: (context, _) {
                      final open = ramp(_seconds, 0, 0.55, Curves.easeInOutCubic);
                      return Stack(fit: StackFit.expand, children: [
                        const ColoredBox(color: Colors.black),
                        if (_under case final u? when open < 1) fit(_slides[u].build(_slides[u].seconds)),
                        ClipPath(clipper: _under == null ? null : _Iris(open), child: fit(_slides[_i].build(_seconds))),
                      ]);
                    },
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                    child: Column(children: [
                      AnimatedBuilder(
                        animation: _clock,
                        builder: (context, _) => Row(children: [
                          for (var i = 0; i < _slides.length; i++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: LinearProgressIndicator(
                                    value: i < _i ? 1 : (i > _i ? 0 : _clock.value), minHeight: 3, borderRadius: BorderRadius.circular(2), color: Colors.white, backgroundColor: Colors.white30),
                              ),
                            ),
                        ]),
                      ),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        IconButton(icon: const Icon(Icons.share), color: Colors.white, tooltip: 'Share this slide', onPressed: _sharing ? null : _share),
                        IconButton(icon: const Icon(Icons.close), color: Colors.white, tooltip: 'Close', onPressed: () => Navigator.of(context).pop()),
                      ]),
                      const Spacer(),
                      if (_last)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12, right: 8),
                          child: TextButton.icon(
                            style: TextButton.styleFrom(foregroundColor: Colors.white),
                            icon: const Icon(Icons.replay),
                            label: const Text('Watch again'),
                            onPressed: () => _go(0),
                          ),
                        ),
                    ]),
                  ),
                ),
              ]);
            }),
          ),
        ),
      );
}

/// A circle growing from the middle until it covers everything.
class _Iris extends CustomClipper<Path> {
  const _Iris(this.t);

  final double t;

  @override
  Path getClip(Size size) => Path()..addOval(Rect.fromCircle(center: size.center(Offset.zero), radius: size.longestSide * 0.62 * t));

  @override
  bool shouldReclip(_Iris old) => old.t != t;
}
