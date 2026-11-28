import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
// Prefixed: Mapbox exports turf's Point and Position, which clash with the app's names.
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;

import '../../config.dart';
import '../../data/track.dart';

/// The Replay: a Run's route on Mapbox satellite imagery over 3D terrain, seen from a tilted camera.
/// The only Mapbox map in the app; every other map stays on OpenStreetMap. Without a token, offline,
/// or with the token refused, it says the map can't load instead of showing a blank screen.
class ReplayScreen extends StatefulWidget {
  const ReplayScreen({super.key, required this.track, required this.route});

  final Track track; // for the replay timeline (#103)
  final List<LatLng> route; // the track's positions, at least two

  @override
  State<ReplayScreen> createState() => _ReplayScreenState();
}

const _routeSource = 'route', _routeLayer = 'route-line', _terrainSource = 'terrain';
const _routeColor = Color(0xFFFC5200); // Strava-style orange, readable on satellite imagery
const _pitch = 60.0;

class _ReplayScreenState extends State<ReplayScreen> {
  mb.MapboxMap? _map;
  String? _problem; // why the map can't load, shown over it
  int _attempt = 0; // bumped by Try again to build a fresh map

  void _onMapCreated(mb.MapboxMap map) => _map = map; // the SDK shows the Mapbox logo and attribution itself; left at their defaults

  Future<void> _onStyleLoaded(mb.StyleLoadedEventData _) async {
    final map = _map;
    if (map == null) return;
    await map.addStyleSource(_terrainSource, jsonEncode({'type': 'raster-dem', 'url': 'mapbox://mapbox.mapbox-terrain-dem-v1', 'tileSize': 514}));
    await map.setStyleTerrain(jsonEncode({'source': _terrainSource, 'exaggeration': 1.5}));
    await map.addSource(mb.GeoJsonSource(id: _routeSource, data: jsonEncode(_routeGeoJson(widget.route)), lineMetrics: true));
    await map.addLayer(mb.LineLayer(
        id: _routeLayer, sourceId: _routeSource, lineColor: _routeColor.toARGB32(), lineWidth: 4, lineCap: mb.LineCap.ROUND, lineJoin: mb.LineJoin.ROUND));
    final camera = await map.cameraForCoordinatesPadding(
        [for (final p in widget.route) _point(p)], mb.CameraOptions(pitch: _pitch, bearing: 0), mb.MbxEdgeInsets(top: 80, left: 40, bottom: 80, right: 40), null, null);
    await map.setCamera(camera);
  }

  void _onLoadError(mb.MapLoadingErrorEventData e) {
    if (e.type == mb.MapLoadErrorType.SPRITE || e.type == mb.MapLoadErrorType.GLYPHS) return; // icons and labels; the map still shows
    if (mounted && _problem == null) setState(() => _problem = _loadProblem(e.message));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Replay')),
        body: mapboxPublicToken.isEmpty
            ? const _Problem("This build has no Mapbox token, so the replay map can't load.")
            : Stack(children: [
                mb.MapWidget(
                  key: ValueKey(_attempt),
                  styleUri: mb.MapboxStyles.STANDARD_SATELLITE,
                  viewport: mb.CameraViewportState(center: _point(widget.route.first), zoom: 13, pitch: _pitch),
                  onMapCreated: _onMapCreated,
                  onStyleLoadedListener: _onStyleLoaded,
                  onMapLoadErrorListener: _onLoadError,
                ),
                if (_problem case final p?)
                  _Problem(p, onRetry: () => setState(() {
                        _problem = null;
                        _map = null;
                        _attempt++;
                      })),
              ]),
      );
}

/// What to tell Daniel when Mapbox reports [message] while loading: a refused token, or else no network.
String _loadProblem(String message) {
  final m = message.toLowerCase();
  return m.contains('401') || m.contains('403') || m.contains('token') || m.contains('unauthorized') || m.contains('forbidden')
      ? 'Mapbox refused the token, so the replay map can\'t load.'
      : 'Couldn\'t load the replay map. It needs a network connection for satellite imagery and terrain.';
}

mb.Point _point(LatLng p) => mb.Point(coordinates: mb.Position(p.longitude, p.latitude));

Map<String, Object> _routeGeoJson(List<LatLng> route) => {
      'type': 'Feature',
      'properties': <String, Object>{},
      'geometry': {
        'type': 'LineString',
        'coordinates': [for (final p in route) [p.longitude, p.latitude]],
      },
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
