import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:latlong2/latlong.dart';
// Prefixed: Mapbox exports turf's Point and Position, which clash with the app's names.
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;

import '../../config.dart';
import '../../data/cardio.dart';
import '../../data/replay.dart';
import '../../data/track.dart';

/// The Replay: a Run's route on Mapbox satellite imagery over 3D terrain, played back by a marker the camera follows from behind and
/// above, with the route drawn behind it, an Interval run's reps marked, and the live pace, elevation and distance over the map.
/// The only Mapbox map in the app; every other map stays on OpenStreetMap. Without a token, offline,
/// or with the token refused, it says the map can't load instead of showing a blank screen.
class ReplayScreen extends StatefulWidget {
  const ReplayScreen({super.key, required this.track, this.repSpansKm = const []});

  final Track track; // with at least two positions
  final List<(double, double)> repSpansKm; // an Interval run's reps, as the Run page summary has them

  @override
  State<ReplayScreen> createState() => _ReplayScreenState();
}

const _routeSource = 'route', _routeLayer = 'route-line', _aheadLayer = 'route-ahead', _aheadCasingLayer = 'route-ahead-casing', _terrainSource = 'terrain';
const _repSource = 'reps', _repLayer = 'rep-line', _markerSource = 'marker', _markerLayer = 'marker-dot';
const _routeColor = Color(0xFFFC5200); // Strava-style orange, readable on satellite imagery
const _repColor = Color(0xFFFFD600); // yellow: under the orange line behind the marker it shows as a border, ahead of it as the line
const _pitch = 60.0;
const _cameraBackM = 400.0, _cameraUpM = 250.0; // the follow camera: this far behind the marker and above the ground under it
const _elevationEvery = 10; // frames between asks for the terrain height under the marker; the camera eases toward it anyway

class _ReplayScreenState extends State<ReplayScreen> with SingleTickerProviderStateMixin {
  mb.MapboxMap? _map;
  String? _problem; // why the map can't load, shown over it
  int _attempt = 0; // bumped by Try again to build a fresh map

  late final Replay? _replay = Replay.of(widget.track); // null when the track has no times to play by: the route is then only shown
  late final List<LatLng> _route = trackPositions(widget.track);
  late final Ticker _ticker;
  Duration? _lastTick;
  double _fraction = 0, _speed = 1;
  bool _ready = false; // the replay's layers are on the map and it has drawn there; until then the map is covered
  int _inFlight = 0; // frames sent to the map and not yet applied
  int _frame = 0; // frames sent, to ask for the terrain height every [_elevationEvery]
  mb.GeoJsonSource? _marker;
  double _ground = 0; // terrain height under the marker, as the map last reported it
  CameraFollower? _camera; // set once the layers are on the map
  double? _flyIn; // seconds into the fly-in, while the camera comes down to the start; the replay plays once it is null
  Completer<void>? _idle; // completed by the map's next idle: it has drawn everything for its camera

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onMapCreated(mb.MapboxMap map) => _map = map; // the SDK shows the Mapbox logo and attribution itself; left at their defaults

  Future<void> _onStyleLoaded(mb.StyleLoadedEventData _) async {
    final map = _map;
    if (map == null) return;
    try {
      // Points of interest and transit stops crowd the satellite view; road and place names stay.
      await map.setStyleImportConfigProperties('basemap', {'showPointOfInterestLabels': false, 'showTransitLabels': false});
    } on PlatformException catch (e) {
      debugPrint('Replay labels not hidden: $e');
    }
    await map.addStyleSource(_terrainSource, jsonEncode({'type': 'raster-dem', 'url': 'mapbox://mapbox.mapbox-terrain-dem-v1', 'tileSize': 514}));
    await map.setStyleTerrain(jsonEncode({'source': _terrainSource, 'exaggeration': 1.5}));
    final replay = _replay;
    final route = replay == null ? _route : [for (final (lat, lon) in replay.route) LatLng(lat, lon)];
    await map.addSource(mb.GeoJsonSource(id: _routeSource, data: jsonEncode(_lineGeoJson([route])), lineMetrics: true));
    if (replay != null) {
      // The whole route faintly (white over a dark casing, so it shows on sand and concrete), the reps over it, then the route run so far
      // in orange, trimmed at the marker each frame.
      await map.addLayer(mb.LineLayer(
          id: _aheadCasingLayer, sourceId: _routeSource, lineColor: Colors.black.toARGB32(), lineOpacity: 0.5, lineWidth: 6, lineCap: mb.LineCap.ROUND, lineJoin: mb.LineJoin.ROUND));
      await map.addLayer(mb.LineLayer(
          id: _aheadLayer, sourceId: _routeSource, lineColor: Colors.white.toARGB32(), lineOpacity: 0.9, lineWidth: 3, lineCap: mb.LineCap.ROUND, lineJoin: mb.LineJoin.ROUND));
      final reps = replay.paths(widget.repSpansKm);
      if (reps.isNotEmpty) {
        await map.addSource(mb.GeoJsonSource(id: _repSource, data: jsonEncode(_lineGeoJson([for (final r in reps) [for (final (lat, lon) in r) LatLng(lat, lon)]]))));
        await map.addLayer(mb.LineLayer(id: _repLayer, sourceId: _repSource, lineColor: _repColor.toARGB32(), lineWidth: 7, lineCap: mb.LineCap.ROUND, lineJoin: mb.LineJoin.ROUND));
      }
    }
    await map.addLayer(mb.LineLayer(
        id: _routeLayer, sourceId: _routeSource, lineColor: _routeColor.toARGB32(), lineWidth: 4, lineCap: mb.LineCap.ROUND, lineJoin: mb.LineJoin.ROUND,
        lineTrimOffset: replay == null ? null : [0.0, 1.0]));
    if (replay == null) {
      final camera = await map.cameraForCoordinatesPadding(
          [for (final p in _route) _point(p)], mb.CameraOptions(pitch: _pitch, bearing: 0), mb.MbxEdgeInsets(top: 80, left: 40, bottom: 80, right: 40), null, null);
      await map.setCamera(camera);
      return;
    }
    final start = replay.at(0);
    await map.addSource(mb.GeoJsonSource(id: _markerSource, data: jsonEncode(_pointGeoJson(start))));
    await map.addLayer(mb.CircleLayer(
        id: _markerLayer, sourceId: _markerSource, circleRadius: 7, circleColor: _routeColor.toARGB32(), circleStrokeWidth: 2.5, circleStrokeColor: Colors.white.toARGB32()));
    _marker = await map.getSource(_markerSource) as mb.GeoJsonSource?;
    _ground = await map.getElevation(_point(LatLng(start.lat, start.lon))) ?? 0; // 0 while the terrain there loads; eased in later
    if (!mounted || _map != map) return;
    // The fly-in is the follow camera itself, started high above the start and stepped down by the Ticker, so only one thing ever moves
    // the camera. (Mapbox's flyTo returns before its animation ends and keeps running under the per-frame camera, flashing its view.)
    _camera = CameraFollower(bearingDeg: start.headingDeg, groundM: _ground);
    _flyIn = 0;
    await _render(map, _fraction);
    // Wait for the map to draw there, so nothing plays into a blank map; a slow network gets 5 s.
    final idle = _idle = Completer<void>();
    await idle.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    if (!mounted || _map != map) return;
    setState(() => _ready = true);
    _play();
  }

  void _onMapIdle(mb.MapIdleEventData _) {
    if (_idle case final c? when !c.isCompleted) c.complete();
  }

  void _play() {
    if (_fraction >= 1) _fraction = 0; // Play at the end plays it again
    _lastTick = null;
    if (!_ticker.isActive) _ticker.start();
    setState(() {});
  }

  void _pause() {
    _ticker.stop();
    setState(() {});
  }

  /// Every frame: moves the fly-in, or once it is down the replay, on by the real time since the last frame, eases the camera by the
  /// same time, and sends the frame.
  void _onTick(Duration elapsed) {
    final dt = (elapsed - (_lastTick ?? elapsed)).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (_flyIn case final s?) {
      _flyIn = s + dt >= flyInSec ? null : s + dt;
    } else {
      setState(() => _fraction = advanceReplay(_fraction, dt, speed: _speed));
      if (_fraction >= 1) _ticker.stop();
    }
    final map = _map;
    if (map != null) _render(map, _fraction, dt: dt);
  }

  /// Puts the marker, the end of the drawn line and the follow camera at [fraction] of the replay, [dt] seconds after the last frame;
  /// during the fly-in the camera is [flyInScale] times as far back and as high. It doesn't wait for the map: each frame is sent as soon
  /// as it is made, so none is dropped while the last is applied. Only when the map falls more than two frames behind is a frame left
  /// out, so calls can't pile up. Completes when the map has applied the frame.
  Future<void> _render(mb.MapboxMap map, double fraction, {double dt = 0}) {
    final f = _replay!.at(fraction), camera = _camera;
    if (camera == null) return Future.value();
    camera.step(f.headingDeg, _ground, dt);
    if (_inFlight >= 2) return Future.value();
    final runner = _point(LatLng(f.lat, f.lon)), ground = camera.groundM, scale = flyInScale(_flyIn ?? flyInSec);
    final (camLat, camLon) = offsetBy((f.lat, f.lon), camera.bearingDeg + 180, _cameraBackM * scale);
    final attempt = _attempt;
    _inFlight++;
    final frame = Future.wait([
      if (_marker case final m?) m.updateGeoJSON(jsonEncode(_pointGeoJson(f))) ?? Future.value(),
      map.setStyleLayerProperty(_routeLayer, 'line-trim-offset', [f.lineProgress, 1.0]),
      map.setFreeCameraOptions(
          const mb.FreeCameraOptions().withLocation(_point(LatLng(camLat, camLon)), altitude: ground + _cameraUpM * scale).lookingAt(runner, altitude: ground)),
      if (_frame++ % _elevationEvery == 0) map.getElevation(runner).then((e) => _ground = e ?? _ground), // null while the terrain there loads
    ]).then((_) {}, onError: (Object e) {
      // a PlatformException: the map went away mid-frame (Try again, or the screen closed)
      if (e is! PlatformException) debugPrint('Replay frame failed: $e');
    }).whenComplete(() => attempt == _attempt ? _inFlight-- : null); // Try again started the count over
    return frame;
  }

  /// A scrub jumps the camera to the new place instead of easing it there, and ends a fly-in.
  void _seek(double fraction) {
    setState(() => _fraction = fraction);
    final map = _map;
    if (map == null || _camera == null) return;
    _flyIn = null;
    _camera = CameraFollower(bearingDeg: _replay!.at(fraction).headingDeg, groundM: _ground);
    _render(map, fraction);
  }

  void _onLoadError(mb.MapLoadingErrorEventData e) {
    if (e.type == mb.MapLoadErrorType.SPRITE || e.type == mb.MapLoadErrorType.GLYPHS) return; // icons and labels; the map still shows
    if (mounted && _problem == null) setState(() => _problem = replayLoadProblem(e.message));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Replay')),
        body: mapboxPublicToken.isEmpty
            ? const _Problem("This build has no Mapbox token, so the replay map can't load.")
            : Column(children: [
                // The header and controls are there from the start, so the map isn't resized when the replay begins.
                if (_replay case final r? when _problem == null) _Header(r.at(_fraction)),
                Expanded(child: _mapStack()),
                if (_replay != null && _problem == null) _controls(),
              ]),
      );

  Widget _mapStack() => Stack(children: [
        mb.MapWidget(
          key: ValueKey(_attempt),
          styleUri: mb.MapboxStyles.STANDARD_SATELLITE,
          viewport: mb.CameraViewportState(center: _point(_route.first), zoom: 13, pitch: _pitch),
          onMapCreated: _onMapCreated,
          onStyleLoadedListener: _onStyleLoaded,
          onMapLoadErrorListener: _onLoadError,
          onMapIdleListener: _onMapIdle,
        ),
        // Covers the map while it loads and finds the start, so its blank and half-drawn frames don't show.
        if (_replay != null && !_ready && _problem == null)
          Positioned.fill(child: ColoredBox(color: Theme.of(context).colorScheme.surface, child: const Center(child: CircularProgressIndicator()))),
        if (_problem case final p?)
          _Problem(p, onRetry: () => setState(() {
                _ticker.stop();
                _problem = null;
                _map = null;
                _marker = null;
                _camera = null;
                _flyIn = null;
                _idle = null;
                _inFlight = 0;
                _ready = false;
                _attempt++;
              })),
      ]);

  /// Play/pause, the scrubber and the speed, under the map so the Mapbox logo and attribution stay uncovered. Off until the map is ready.
  Widget _controls() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            IconButton(
              icon: Icon(_ticker.isActive ? Icons.pause : Icons.play_arrow),
              tooltip: _ticker.isActive ? 'Pause' : 'Play',
              onPressed: !_ready ? null : _ticker.isActive ? _pause : _play,
            ),
            Expanded(child: Slider(value: _fraction, onChanged: _ready ? _seek : null)),
            TextButton(onPressed: _ready ? () => setState(() => _speed = _speed == 1 ? 2 : 1) : null, child: Text(_speed == 1 ? '1x' : '2x')),
          ]),
        ),
      );
}

/// The live numbers at the marker: pace over the last 100 m, elevation and distance.
class _Header extends StatelessWidget {
  const _Header(this.f);

  final ReplayFrame f;

  @override
  Widget build(BuildContext context) {
    Widget stat(String label, String value) => Expanded(
          child: Column(children: [
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        stat('Pace', f.paceSecPerKm == null ? '-' : '${formatPace(f.paceSecPerKm!)} /km'),
        stat('Elevation', f.altitudeM == null ? '-' : '${f.altitudeM!.round()} m'),
        stat('Distance', '${(f.distanceM / 1000).toStringAsFixed(2)} km'),
      ]),
    );
  }
}

/// What to tell Daniel when Mapbox reports [message] while loading: a refused token, or else no network.
String replayLoadProblem(String message) {
  final m = message.toLowerCase();
  return m.contains('401') || m.contains('403') || m.contains('token') || m.contains('unauthorized') || m.contains('forbidden')
      ? 'Mapbox refused the token, so the replay map can\'t load.'
      : 'Couldn\'t load the replay map. It needs a network connection for satellite imagery and terrain.';
}

/// [t]'s positions in order, leaving out points without one.
List<LatLng> trackPositions(Track t) {
  final lat = t.lat, lon = t.lon;
  if (lat == null || lon == null) return const [];
  return [for (var i = 0; i < lat.length && i < lon.length; i++) if (lat[i] != null && lon[i] != null) LatLng(lat[i]!, lon[i]!)];
}

mb.Point _point(LatLng p) => mb.Point(coordinates: mb.Position(p.longitude, p.latitude));

/// [lines] as one GeoJSON feature: a LineString for one line (so line-progress runs along the route), else a MultiLineString.
Map<String, Object> _lineGeoJson(List<List<LatLng>> lines) => {
      'type': 'Feature',
      'properties': <String, Object>{},
      'geometry': lines.length == 1
          ? {'type': 'LineString', 'coordinates': [for (final p in lines.single) [p.longitude, p.latitude]]}
          : {'type': 'MultiLineString', 'coordinates': [for (final l in lines) [for (final p in l) [p.longitude, p.latitude]]]},
    };

Map<String, Object> _pointGeoJson(ReplayFrame f) => {
      'type': 'Feature',
      'properties': <String, Object>{},
      'geometry': {'type': 'Point', 'coordinates': [f.lon, f.lat]},
    };

/// The message over (or instead of) the map, with Try again when there is a map to reload.
class _Problem extends StatelessWidget {
  const _Problem(this.message, {this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.map_outlined, size: 48),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              if (onRetry != null) ...[const SizedBox(height: 16), FilledButton.tonal(onPressed: onRetry, child: const Text('Try again'))],
            ]),
          ),
        ),
      );
}
