import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:propcare_governance/features/tracking/services/roads_route_service.dart';

typedef _StubHandler = ResponseBody Function(RequestOptions options);

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.onRequest);

  final _StubHandler onRequest;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return onRequest(options);
  }
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

String _encodePolyline(List<LatLng> points) {
  final buf = StringBuffer();
  var prevLat = 0;
  var prevLng = 0;
  for (final p in points) {
    final lat = (p.latitude * 1e5).round();
    final lng = (p.longitude * 1e5).round();
    _writeSigned(lat - prevLat, buf);
    _writeSigned(lng - prevLng, buf);
    prevLat = lat;
    prevLng = lng;
  }
  return buf.toString();
}

void _writeSigned(int value, StringBuffer buf) {
  var v = value < 0 ? ~(value << 1) : (value << 1);
  while (v >= 0x20) {
    buf.writeCharCode((0x20 | (v & 0x1f)) + 63);
    v >>= 5;
  }
  buf.writeCharCode(v + 63);
}

void main() {
  const start = LatLng(12.9760, 80.2592); // Thiruvanmiyur
  const end = LatLng(12.8640, 80.2260); // Semmancheri
  final expectedRoadPolyline = <LatLng>[
    start,
    const LatLng(12.9500, 80.2490),
    const LatLng(12.9200, 80.2410),
    const LatLng(12.8900, 80.2330),
    const LatLng(12.8750, 80.2290),
    const LatLng(12.8700, 80.2275),
    const LatLng(12.8665, 80.2268),
    end,
  ];
  final encodedRoad = _encodePolyline(expectedRoadPolyline);

  test(
    'falls back to OSRM driving route when Google Routes and Directions return 403/denied',
    () async {
      final calls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        calls.add(options.uri.toString());
        if (options.uri.host == 'routes.googleapis.com') {
          return _jsonResponse(
            {'error': {'code': 403, 'status': 'PERMISSION_DENIED'}},
            statusCode: 403,
          );
        }
        if (options.uri.host == 'maps.googleapis.com') {
          return _jsonResponse({
            'status': 'REQUEST_DENIED',
            'error_message': 'Legacy API disabled',
          });
        }
        if (options.uri.host == 'router.project-osrm.org') {
          return _jsonResponse({
            'code': 'Ok',
            'routes': [
              {'geometry': encodedRoad, 'distance': 16314.5},
            ],
          });
        }
        return _jsonResponse({}, statusCode: 404);
      });

      final service = RoadsRouteService.forTesting(
        dio,
        apiKeyProvider: () => 'test-key',
      );
      final result = await service.snapRouteWithStatus([start, end]);

      expect(result.isRoadSnapped, isTrue);
      expect(result.points.length, expectedRoadPolyline.length);
      expect(
        calls.any((u) => u.contains('router.project-osrm.org/route/v1/driving/')),
        isTrue,
      );
    },
  );

  test(
    'uses OSRM fallback even when Google API key is empty',
    () async {
      final calls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        calls.add(options.uri.toString());
        if (options.uri.host == 'router.project-osrm.org') {
          return _jsonResponse({
            'code': 'Ok',
            'routes': [
              {'geometry': encodedRoad},
            ],
          });
        }
        return _jsonResponse({}, statusCode: 500);
      });

      final service = RoadsRouteService.forTesting(
        dio,
        apiKeyProvider: () => '',
      );
      final result = await service.snapRouteWithStatus([start, end]);

      expect(result.isRoadSnapped, isTrue);
      expect(result.points.length, expectedRoadPolyline.length);
      expect(
        calls.where((u) => u.contains('googleapis.com')),
        isEmpty,
      );
    },
  );

  test(
    'uses Google Routes API directly without degrading via Roads snapToRoads',
    () async {
      final calls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        calls.add(options.uri.toString());
        if (options.uri.host == 'routes.googleapis.com') {
          return _jsonResponse({
            'routes': [
              {
                'polyline': {'encodedPolyline': encodedRoad},
                'distanceMeters': 16315,
              },
            ],
          });
        }
        return _jsonResponse({}, statusCode: 403);
      });

      final service = RoadsRouteService.forTesting(
        dio,
        apiKeyProvider: () => 'test-key',
      );
      final result = await service.snapRouteWithStatus([start, end]);

      expect(result.isRoadSnapped, isTrue);
      expect(result.points.length, expectedRoadPolyline.length);
      expect(calls.where((u) => u.contains('roads.googleapis.com')), isEmpty);
      expect(calls.where((u) => u.contains('project-osrm.org')), isEmpty);
    },
  );

  test(
    'does not cache failed straight-line fallback when all routing APIs fail',
    () async {
      var osrmEnabled = false;
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        if (options.uri.host == 'router.project-osrm.org' && osrmEnabled) {
          return _jsonResponse({
            'code': 'Ok',
            'routes': [
              {'geometry': encodedRoad},
            ],
          });
        }
        return _jsonResponse({}, statusCode: 503);
      });

      final service = RoadsRouteService.forTesting(
        dio,
        apiKeyProvider: () => '',
      );

      final first = await service.snapRouteWithStatus([start, end]);
      expect(first.isRoadSnapped, isFalse);
      expect(first.points.length, 2);

      // Recovery on next attempt must not be poisoned by a cached 2-point failure.
      osrmEnabled = true;
      final second = await service.snapRouteWithStatus([start, end]);
      expect(second.isRoadSnapped, isTrue);
      expect(second.points.length, expectedRoadPolyline.length);
    },
  );

  test(
    'snapOnlyToRoads uses Google Roads snapToRoads only and never calls Directions/Routes/OSRM',
    () async {
      final calls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        calls.add(options.uri.toString());
        if (options.uri.host == 'roads.googleapis.com') {
          return _jsonResponse({
            'snappedPoints': [
              {
                'location': {'latitude': 12.97600, 'longitude': 80.25920},
              },
              {
                'location': {'latitude': 12.97650, 'longitude': 80.25922},
              },
              {
                'location': {'latitude': 12.97700, 'longitude': 80.25925},
              },
            ],
          });
        }
        return _jsonResponse({}, statusCode: 500);
      });

      final service = RoadsRouteService.forTesting(
        dio,
        apiKeyProvider: () => 'test-key',
      );
      final pts = <LatLng>[
        const LatLng(12.97603, 80.25921),
        const LatLng(12.97652, 80.25924),
        const LatLng(12.97701, 80.25926),
      ];
      final result = await service.snapOnlyToRoads(pts);

      expect(result.isRoadSnapped, isTrue);
      expect(result.points.length, 3);
      expect(calls.every((u) => u.contains('roads.googleapis.com/v1/snapToRoads')), isTrue);
      expect(calls.any((u) => u.contains('routes.googleapis.com')), isFalse);
      expect(calls.any((u) => u.contains('directions/json')), isFalse);
      expect(calls.any((u) => u.contains('project-osrm.org')), isFalse);
    },
  );

  test(
    'snapOnlyToRoads snaps trail GPS to nearest roads even across longer hops and never invents a driving route',
    () async {
      final calls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        calls.add(options.uri.toString());
        if (options.uri.host == 'roads.googleapis.com') {
          return _jsonResponse({
            'snappedPoints': [
              {
                'location': {'latitude': 12.97600, 'longitude': 80.25920},
              },
              {
                'location': {'latitude': 12.97840, 'longitude': 80.25810},
              },
              {
                'location': {'latitude': 12.98080, 'longitude': 80.25700},
              },
            ],
          });
        }
        return _jsonResponse({}, statusCode: 500);
      });

      final service = RoadsRouteService.forTesting(
        dio,
        apiKeyProvider: () => 'test-key',
      );
      // ~450m hops: previously connected directly instead of snapping.
      final pts = <LatLng>[
        const LatLng(12.97603, 80.25921),
        const LatLng(12.97843, 80.25812),
        const LatLng(12.98082, 80.25704),
      ];
      final result = await service.snapOnlyToRoads(pts);

      expect(result.isRoadSnapped, isTrue);
      expect(result.points.length, 3);
      expect(
        calls.every((u) => u.contains('roads.googleapis.com/v1/snapToRoads')),
        isTrue,
      );
      expect(calls.any((u) => u.contains('routes.googleapis.com')), isFalse);
      expect(calls.any((u) => u.contains('directions/json')), isFalse);
      expect(calls.any((u) => u.contains('project-osrm.org')), isFalse);
    },
  );
}
