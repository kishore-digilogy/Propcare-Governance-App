import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/config/app_config.dart';
import '../core/utils/map_efficiency.dart';

/// Builds road-following polylines from GPS breadcrumbs.
///
/// Strategy (combination):
/// 1. **Dense clusters** (pings close together) → Google **Roads**
///    `snapToRoads` + `interpolate=true` so the line sits on the carriageway.
/// 2. **Long gaps** (e.g. check-in → check-out far apart) → Google **Routes**
///    `computeRoutes` (v2), **Directions**, and **OSRM** fallback, so the line
///    follows driving roads instead of cutting across buildings/water.
class RoadsRouteService {
  RoadsRouteService._({Dio? dio, String Function()? apiKeyProvider})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 25),
            ),
          ),
      _apiKeyProvider = apiKeyProvider;

  @visibleForTesting
  factory RoadsRouteService.forTesting(
    Dio dio, {
    String Function()? apiKeyProvider,
  }) => RoadsRouteService._(dio: dio, apiKeyProvider: apiKeyProvider);

  static final RoadsRouteService instance = RoadsRouteService._();

  /// SnapToRoads accepts at most 100 path points per request.
  static const int _maxPointsPerRequest = 100;

  /// Gaps at/above this use Routes/Directions instead of Roads interpolate.
  static const double _longGapMeters = 180;

  final Dio _dio;
  final String Function()? _apiKeyProvider;

  String _resolveApiKey() =>
      (_apiKeyProvider?.call() ?? AppConfig.googleMapsApiKey).trim();

  Map<String, String> _googleHeaders({String? apiKeyHeader}) => {
    if (apiKeyHeader != null && apiKeyHeader.isNotEmpty)
      'X-Goog-Api-Key': apiKeyHeader,
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
      'X-Ios-Bundle-Identifier': 'com.casagrandepropcare.governance',
  };

  final Map<String, List<LatLng>> _cache = {};

  /// Returns a road-following polyline for [raw] GPS points.
  /// Falls back to the original trail if the API key is missing or all calls fail.
  Future<List<LatLng>> snapRoute(List<LatLng> raw) async {
    final result = await snapRouteWithStatus(raw);
    return result.points;
  }

  /// Resolves a road-following route and reports whether an actual routing or
  /// road-snapping service succeeded (versus falling back to raw coordinates).
  Future<({List<LatLng> points, bool isRoadSnapped})> snapRouteWithStatus(
    List<LatLng> raw,
  ) async {
    if (raw.length < 2) return (points: raw, isRoadSnapped: false);

    final cleaned = _dedupe(raw);
    if (cleaned.length < 2) return (points: raw, isRoadSnapped: false);

    final cacheKey = _cacheKey(cleaned);
    final cached = _cache[cacheKey];
    if (cached != null && cached.length >= 2) {
      return (points: cached, isRoadSnapped: true);
    }

    final key = _resolveApiKey();
    if (key.isEmpty) {
      developer.log(
        'GOOGLE_MAPS_API_KEY is empty; trying OSRM road route fallback',
        name: 'RoadsRoute',
      );
    }

    try {
      final hybrid = await _hybridRoadRoute(cleaned, key);
      if (hybrid != null && hybrid.length >= 2) {
        _cache[cacheKey] = hybrid;
        developer.log(
          'Hybrid route ready: ${cleaned.length} GPS → ${hybrid.length} road pts',
          name: 'RoadsRoute',
        );
        return (points: hybrid, isRoadSnapped: true);
      }
    } catch (e, st) {
      developer.log('Hybrid road route failed: $e', name: 'RoadsRoute', stackTrace: st);
    }

    return (points: cleaned, isRoadSnapped: false);
  }

  /// Snaps GPS points strictly via Google Roads `snapToRoads` (`interpolate=true`)
  /// without calling Directions/Routes/OSRM so it never invents unvisited detours.
  /// Falls back cleanly to the cleaned GPS points if Roads API is unavailable.
  Future<({List<LatLng> points, bool isRoadSnapped})> snapOnlyToRoads(
    List<LatLng> raw,
  ) async {
    if (raw.length < 2) return (points: raw, isRoadSnapped: false);

    final cleaned = _dedupe(raw);
    if (cleaned.length < 2) return (points: raw, isRoadSnapped: false);

    final cacheKey = 'snap_only:${_cacheKey(cleaned)}';
    final cached = _cache[cacheKey];
    if (cached != null && cached.length >= 2) {
      return (points: cached, isRoadSnapped: true);
    }

    final key = _resolveApiKey();
    if (key.isEmpty) {
      return (points: cleaned, isRoadSnapped: false);
    }

    try {
      // Snap chunks where consecutive points are within reasonable road-snap spacing;
      // if an offline/large gap (> 300m) occurs between two points, connect directly
      // rather than guessing a multi-km detour route.
      final out = <LatLng>[];
      var cluster = <LatLng>[cleaned.first];
      var anySnapped = false;

      Future<void> snapCluster(List<LatLng> c) async {
        if (c.isEmpty) return;
        if (c.length == 1) {
          _append(out, c);
          return;
        }
        final snapped = await _snapAll(c, key);
        if (snapped.length >= 2) {
          anySnapped = true;
          _append(out, snapped);
        } else {
          _append(out, c);
        }
      }

      for (var i = 1; i < cleaned.length; i++) {
        final prev = cleaned[i - 1];
        final curr = cleaned[i];
        if (_distanceMeters(prev, curr) > 300) {
          await snapCluster(cluster);
          _append(out, [prev, curr]);
          cluster = [curr];
        } else {
          cluster.add(curr);
        }
      }
      await snapCluster(cluster);

      if (anySnapped && out.length >= 2) {
        _cache[cacheKey] = out;
        return (points: out, isRoadSnapped: true);
      }
    } catch (e, st) {
      developer.log('Roads snap-only failed: $e', name: 'RoadsRoute', stackTrace: st);
    }

    return (points: cleaned, isRoadSnapped: false);
  }

  /// Stitch Roads (dense) + Routes/Directions/OSRM (long hops).
  /// Returns null if every routing/snapping backend fails so callers can avoid
  /// caching raw straight-line points as a snapped road route.
  Future<List<LatLng>?> _hybridRoadRoute(List<LatLng> pts, String apiKey) async {
    // Few points / any long hop → prefer full driving route polyline between anchors.
    if (pts.length <= 3 || _hasLongGap(pts)) {
      final routed = await _drivingRoute(pts, apiKey);
      if (routed.length >= 2) return routed;
    }

    final out = <LatLng>[];
    var cluster = <LatLng>[pts.first];
    var anyRouted = false;

    for (var i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final dist = _distanceMeters(prev, curr);

      if (dist >= _longGapMeters) {
        if (await _flushCluster(out, cluster, apiKey)) {
          anyRouted = true;
        }
        final hop = await _drivingRoute([prev, curr], apiKey);
        if (hop.length >= 2) {
          anyRouted = true;
          _append(out, hop);
        } else {
          _append(out, [prev, curr]);
        }
        cluster = [curr];
      } else {
        cluster.add(curr);
      }
    }

    if (await _flushCluster(out, cluster, apiKey)) {
      anyRouted = true;
    }

    if (anyRouted && out.length >= 2) return out;

    // Absolute fallback: one driving call over whole trail.
    final routed = await _drivingRoute(pts, apiKey);
    return routed.length >= 2 ? routed : null;
  }

  Future<bool> _flushCluster(
    List<LatLng> out,
    List<LatLng> cluster,
    String apiKey,
  ) async {
    if (cluster.isEmpty) return false;
    if (cluster.length == 1) {
      _append(out, cluster);
      return false;
    }

    final snapped = await _snapAll(cluster, apiKey);
    if (snapped.length >= 2) {
      _append(out, snapped);
      return true;
    }

    // Roads failed on dense cluster → still try Routes/OSRM between ends.
    final routed = await _drivingRoute(cluster, apiKey);
    if (routed.length >= 2) {
      _append(out, routed);
      return true;
    }
    _append(out, cluster);
    return false;
  }

  bool _hasLongGap(List<LatLng> pts) {
    for (var i = 1; i < pts.length; i++) {
      if (_distanceMeters(pts[i - 1], pts[i]) >= _longGapMeters) return true;
    }
    return false;
  }

  /// Routes API v2 first, then classic Directions API, then OSRM fallback.
  Future<List<LatLng>> _drivingRoute(List<LatLng> pts, String apiKey) async {
    final sampled = MapEfficiency.downsampleLatLng(pts, maxPoints: 12);
    if (sampled.length < 2) return const [];

    if (apiKey.isNotEmpty) {
      final viaRoutes = await _routesApiCompute(sampled, apiKey);
      if (viaRoutes.length >= 2) return viaRoutes;

      final viaDirections = await _directionsApiRoute(sampled, apiKey);
      if (viaDirections.length >= 2) return viaDirections;
    }

    return _osrmRoute(pts);
  }

  /// OpenStreetMap OSRM driving route fallback when Google Routes/Directions
  /// are unavailable or denied for the current API key.
  Future<List<LatLng>> _osrmRoute(List<LatLng> pts) async {
    final sampled = MapEfficiency.downsampleLatLng(pts, maxPoints: 25);
    if (sampled.length < 2) return const [];

    final coords = sampled
        .map(
          (p) =>
              '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}',
        )
        .join(';');

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        'https://router.project-osrm.org/route/v1/driving/$coords',
        queryParameters: const {
          'overview': 'full',
          'geometries': 'polyline',
          'steps': 'false',
        },
        options: Options(
          receiveTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 10),
        ),
      );
      final data = response.data;
      if (data == null || data['code'] != 'Ok') return const [];
      final routes = data['routes'];
      if (routes is! List || routes.isEmpty) return const [];
      final first = routes.first;
      if (first is! Map) return const [];
      final encoded = first['geometry'] as String?;
      if (encoded == null || encoded.isEmpty) return const [];
      final decoded = _decodePolyline(encoded);
      developer.log(
        'OSRM route ready: ${sampled.length} waypoints → ${decoded.length} road pts',
        name: 'RoadsRoute',
      );
      return decoded;
    } catch (e) {
      developer.log('OSRM route failed: $e', name: 'RoadsRoute');
      return const [];
    }
  }

  /// POST https://routes.googleapis.com/directions/v2:computeRoutes
  Future<List<LatLng>> _routesApiCompute(
    List<LatLng> pts,
    String apiKey,
  ) async {
    try {
      final origin = pts.first;
      final destination = pts.last;
      final intermediates = pts.length > 2
          ? pts.sublist(1, pts.length - 1).map((p) {
              return {
                'location': {
                  'latLng': {
                    'latitude': p.latitude,
                    'longitude': p.longitude,
                  },
                },
              };
            }).toList()
          : null;

      final response = await _dio.post<Map<String, dynamic>>(
        'https://routes.googleapis.com/directions/v2:computeRoutes',
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            ..._googleHeaders(apiKeyHeader: apiKey),
            'X-Goog-FieldMask':
                'routes.polyline.encodedPolyline,routes.distanceMeters',
          },
        ),
        data: {
          'origin': {
            'location': {
              'latLng': {
                'latitude': origin.latitude,
                'longitude': origin.longitude,
              },
            },
          },
          'destination': {
            'location': {
              'latLng': {
                'latitude': destination.latitude,
                'longitude': destination.longitude,
              },
            },
          },
          if (intermediates != null && intermediates.isNotEmpty)
            'intermediates': intermediates,
          'travelMode': 'DRIVE',
          'routingPreference': 'TRAFFIC_UNAWARE',
          'polylineQuality': 'HIGH_QUALITY',
          'polylineEncoding': 'ENCODED_POLYLINE',
          'computeAlternativeRoutes': false,
          'languageCode': 'en-US',
          'units': 'METRIC',
        },
      );

      final data = response.data;
      final routes = data?['routes'];
      if (routes is! List || routes.isEmpty) {
        developer.log('Routes API: empty routes', name: 'RoadsRoute');
        return const [];
      }
      final poly = routes.first is Map
          ? (routes.first as Map)['polyline']
          : null;
      final encoded =
          poly is Map ? poly['encodedPolyline']?.toString() : null;
      if (encoded == null || encoded.isEmpty) return const [];
      developer.log(
        'Routes API OK (${encoded.length} chars)',
        name: 'RoadsRoute',
      );
      return _decodePolyline(encoded);
    } on DioException catch (e) {
      developer.log(
        'Routes API failed: ${e.response?.statusCode} ${e.response?.data ?? e.message}',
        name: 'RoadsRoute',
      );
      return const [];
    } catch (e) {
      developer.log('Routes API error: $e', name: 'RoadsRoute');
      return const [];
    }
  }

  /// Classic Directions API fallback.
  Future<List<LatLng>> _directionsApiRoute(
    List<LatLng> pts,
    String apiKey,
  ) async {
    if (pts.length < 2) return const [];

    final origin = '${pts.first.latitude},${pts.first.longitude}';
    final destination = '${pts.last.latitude},${pts.last.longitude}';
    String? waypoints;
    if (pts.length > 2) {
      waypoints = pts
          .sublist(1, pts.length - 1)
          .map((p) => '${p.latitude},${p.longitude}')
          .join('|');
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        'https://maps.googleapis.com/maps/api/directions/json',
        queryParameters: {
          'origin': origin,
          'destination': destination,
          if (waypoints != null && waypoints.isNotEmpty) 'waypoints': waypoints,
          'mode': 'driving',
          'key': apiKey,
        },
        options: Options(headers: _googleHeaders()),
      );

      final data = response.data;
      if (data == null || data['status']?.toString() != 'OK') {
        developer.log(
          'Directions status=${data?['status']} error=${data?['error_message']}',
          name: 'RoadsRoute',
        );
        return const [];
      }

      final routes = data['routes'];
      if (routes is! List || routes.isEmpty) return const [];
      final overview = routes.first is Map
          ? (routes.first as Map)['overview_polyline']
          : null;
      final encoded = overview is Map ? overview['points']?.toString() : null;
      if (encoded == null || encoded.isEmpty) return const [];
      developer.log('Directions API OK', name: 'RoadsRoute');
      return _decodePolyline(encoded);
    } on DioException catch (e) {
      developer.log(
        'Directions failed: ${e.response?.statusCode} ${e.message}',
        name: 'RoadsRoute',
      );
      return const [];
    }
  }

  Future<List<LatLng>> _snapAll(List<LatLng> pts, String apiKey) async {
    if (apiKey.isEmpty) return const [];
    final input = MapEfficiency.downsampleLatLng(pts, maxPoints: 96);
    if (input.length < 2) return const [];

    final snapped = <LatLng>[];
    for (var i = 0; i < input.length; i += _maxPointsPerRequest - 1) {
      final end = (i + _maxPointsPerRequest).clamp(0, input.length);
      final chunk = input.sublist(i, end);
      if (chunk.length < 2) {
        if (chunk.isNotEmpty) snapped.add(chunk.first);
        continue;
      }
      final part = await _snapChunk(chunk, apiKey);
      if (part.isEmpty) continue;
      if (snapped.isNotEmpty && _samePoint(snapped.last, part.first)) {
        snapped.addAll(part.skip(1));
      } else {
        snapped.addAll(part);
      }
    }
    return snapped;
  }

  Future<List<LatLng>> _snapChunk(List<LatLng> chunk, String apiKey) async {
    final path = chunk
        .map((p) =>
            '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}')
        .join('|');

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        'https://roads.googleapis.com/v1/snapToRoads',
        queryParameters: {
          'path': path,
          'interpolate': 'true',
          'key': apiKey,
        },
        options: Options(headers: _googleHeaders()),
      );

      final data = response.data;
      if (data == null) return const [];

      final points = data['snappedPoints'];
      if (points is! List || points.isEmpty) {
        developer.log(
          'Roads API empty: ${data['error']}',
          name: 'RoadsRoute',
        );
        return const [];
      }

      final out = <LatLng>[];
      for (final row in points.whereType<Map>()) {
        final loc = row['location'];
        if (loc is! Map) continue;
        final lat = (loc['latitude'] as num?)?.toDouble();
        final lng = (loc['longitude'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;
        final next = LatLng(lat, lng);
        if (out.isEmpty || !_samePoint(out.last, next)) {
          out.add(next);
        }
      }
      return out;
    } on DioException catch (e) {
      developer.log(
        'Roads snap failed: ${e.response?.statusCode} ${e.response?.data ?? e.message}',
        name: 'RoadsRoute',
      );
      return const [];
    }
  }

  void _append(List<LatLng> out, List<LatLng> next) {
    for (final p in next) {
      if (out.isEmpty || !_samePoint(out.last, p)) {
        out.add(p);
      }
    }
  }

  /// Decodes an encoded polyline (Routes / Directions).
  List<LatLng> _decodePolyline(String encoded) {
    final points = <LatLng>[];
    var index = 0;
    var lat = 0;
    var lng = 0;

    while (index < encoded.length) {
      var shift = 0;
      var result = 0;
      int b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlat = ((result & 1) != 0) ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlng = ((result & 1) != 0) ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return points;
  }

  double _distanceMeters(LatLng a, LatLng b) {
    const r = 6371000.0;
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }

  List<LatLng> _dedupe(List<LatLng> pts) {
    final out = <LatLng>[];
    for (final p in pts) {
      if (out.isEmpty || !_near(out.last, p, 3)) {
        out.add(p);
      }
    }
    return out;
  }

  bool _samePoint(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() < 1e-6 &&
      (a.longitude - b.longitude).abs() < 1e-6;

  bool _near(LatLng a, LatLng b, double metersApprox) {
    final thresh = metersApprox * 1e-5;
    return (a.latitude - b.latitude).abs() < thresh &&
        (a.longitude - b.longitude).abs() < thresh;
  }

  String _cacheKey(List<LatLng> pts) {
    if (pts.isEmpty) return 'empty';
    final first = pts.first;
    final last = pts.last;
    return 'v2:${pts.length}:'
        '${first.latitude.toStringAsFixed(4)},${first.longitude.toStringAsFixed(4)}>'
        '${last.latitude.toStringAsFixed(4)},${last.longitude.toStringAsFixed(4)}';
  }
}
