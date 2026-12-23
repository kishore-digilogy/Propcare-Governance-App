import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/map_efficiency.dart';
import '../../core/widgets/geo_address_text.dart';
import '../../core/widgets/tracking_map_markers.dart';
import '../../data/attendance_trail_loader.dart';
import '../../data/models/live_tracking_item_model.dart';
import '../../services/roads_route_service.dart';

bool get _supportsMaps =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Detail for a tracking session: metrics grid, route polyline map, timeline.
class LocationTrackingDetailPage extends StatefulWidget {
  final LiveTrackingItemModel item;
  /// Preloaded trail from Attendance list (avoids re-fetch + keeps addresses in sync).
  final Map<String, dynamic>? initialTrail;
  final List<Map<String, dynamic>>? initialEvents;
  /// Test hook for GET /activities/tracking/live?active=true.
  final Future<Map<String, dynamic>> Function()? loadLiveSessions;

  /// Test hook for authenticated odometer photo bytes.
  @visibleForTesting
  static Future<Uint8List?> Function(String uploadId)? debugLoadUploadBytes;

  const LocationTrackingDetailPage({
    super.key,
    required this.item,
    this.initialTrail,
    this.initialEvents,
    this.loadLiveSessions,
  });

  /// Computes evenly spaced directional arrow positions & clockwise bearings
  /// (0–360°) along [pts], preserving opposite headings on two-way roads.
  static List<({LatLng position, double bearing})> buildDirectionArrows(
    List<LatLng> pts, {
    List<LatLng> avoidPositions = const [],
  }) {
    if (pts.length < 2) return const [];

    var totalDist = 0.0;
    final segLengths = List<double>.filled(pts.length - 1, 0);
    for (var i = 0; i < pts.length - 1; i++) {
      final d = Geolocator.distanceBetween(
        pts[i].latitude,
        pts[i].longitude,
        pts[i + 1].latitude,
        pts[i + 1].longitude,
      );
      segLengths[i] = d;
      totalDist += d;
    }
    if (totalDist < 20) return const [];

    final spacing = totalDist < 180
        ? totalDist * 0.5
        : (totalDist / 18).clamp(90.0, 320.0);
    final startMargin = (totalDist * 0.08).clamp(18.0, 65.0);
    final endMargin = totalDist - startMargin;
    if (endMargin <= startMargin) return const [];

    final arrows = <({LatLng position, double bearing})>[];
    var cumDist = 0.0;
    var nextTarget = startMargin;

    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final segLen = segLengths[i];
      if (segLen <= 0.5) {
        cumDist += segLen;
        continue;
      }

      while (nextTarget <= cumDist + segLen && nextTarget <= endMargin) {
        final t = ((nextTarget - cumDist) / segLen).clamp(0.0, 1.0);
        final pos = LatLng(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t,
        );

        final nearPin = avoidPositions.any(
          (p) =>
              Geolocator.distanceBetween(
                pos.latitude,
                pos.longitude,
                p.latitude,
                p.longitude,
              ) <
              28.0,
        );

        if (!nearPin) {
          // Look ahead at least 12m so tiny vertex jitter never twists an arrow.
          var target = b;
          for (var j = i + 1; j < pts.length; j++) {
            final cand = pts[j];
            target = cand;
            final ahead = Geolocator.distanceBetween(
              pos.latitude,
              pos.longitude,
              cand.latitude,
              cand.longitude,
            );
            if (ahead >= 12.0) break;
          }

          double rawBearing;
          final aheadDist = Geolocator.distanceBetween(
            pos.latitude,
            pos.longitude,
            target.latitude,
            target.longitude,
          );
          if (aheadDist >= 3.0) {
            rawBearing = Geolocator.bearingBetween(
              pos.latitude,
              pos.longitude,
              target.latitude,
              target.longitude,
            );
          } else {
            var origin = a;
            for (var k = i; k >= 0; k--) {
              origin = pts[k];
              if (Geolocator.distanceBetween(
                    origin.latitude,
                    origin.longitude,
                    pos.latitude,
                    pos.longitude,
                  ) >=
                  12.0) {
                break;
              }
            }
            rawBearing = Geolocator.bearingBetween(
              origin.latitude,
              origin.longitude,
              pos.latitude,
              pos.longitude,
            );
          }

          final bearing = (rawBearing + 360.0) % 360.0;
          final sameDirOverlap = arrows.any((prev) {
            final dist = Geolocator.distanceBetween(
              pos.latitude,
              pos.longitude,
              prev.position.latitude,
              prev.position.longitude,
            );
            if (dist >= 24.0) return false;
            var diff = (bearing - prev.bearing).abs();
            if (diff > 180) diff = 360 - diff;
            return diff < 45.0;
          });

          if (!sameDirOverlap) {
            arrows.add((position: pos, bearing: bearing));
          }
        }

        nextTarget += spacing;
      }

      cumDist += segLen;
    }

    return arrows;
  }

  /// Extracts backend-detected Halt events from `timeline.events` in the trail payload.
  static List<
      ({
        int index,
        String title,
        double latitude,
        double longitude,
        String? address,
        String? summaryText,
        bool insideGeofence,
        DateTime? capturedAt,
        DateTime? endAt,
        Duration? interval,
        int? batteryPercent,
      })> extractApiTimelineHalts(Map<String, dynamic>? trail) {
    final rawTimeline = trail?['timeline'] ??
        (trail?['session'] is Map ? (trail!['session'] as Map)['timeline'] : null);
    if (rawTimeline is! Map) return const [];
    final events = rawTimeline['events'];
    if (events is! List) return const [];

    DateTime? parseTs(dynamic raw) {
      if (raw is DateTime) return raw;
      if (raw == null) return null;
      final s = raw.toString().trim();
      return s.isEmpty ? null : DateTime.tryParse(s);
    }

    bool validCoord(double lat, double lng) =>
        lat.abs() > 1e-6 || lng.abs() > 1e-6;

    final out = <({
      int index,
      String title,
      double latitude,
      double longitude,
      String? address,
      String? summaryText,
      bool insideGeofence,
      DateTime? capturedAt,
      DateTime? endAt,
      Duration? interval,
      int? batteryPercent,
    })>[];

    for (var i = 0; i < events.length; i++) {
      final raw = events[i];
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final type = (m['type']?.toString() ?? '').toLowerCase().trim();
      final source = (m['source']?.toString() ?? '').toUpperCase().trim();
      if (type != 'halt' && source != 'HALT') continue;

      final lat = (m['latitude'] as num?)?.toDouble() ??
          (m['lat'] as num?)?.toDouble() ??
          0;
      final lng = (m['longitude'] as num?)?.toDouble() ??
          (m['lng'] as num?)?.toDouble() ??
          0;
      if (!validCoord(lat, lng)) continue;

      final at = parseTs(m['at'] ?? m['capturedAt'])?.toLocal();
      final endAt = parseTs(m['endAt'])?.toLocal();
      final durMs = (m['durationMs'] as num?)?.toInt();
      final interval = durMs != null && durMs > 0
          ? Duration(milliseconds: durMs)
          : (at != null && endAt != null && !endAt.isBefore(at)
              ? endAt.difference(at)
              : null);
      final durLabel = m['durationLabel']?.toString().trim();
      final durationText = (durLabel != null && durLabel.isNotEmpty)
          ? durLabel
          : (interval != null && interval.inMinutes > 0
              ? '${interval.inMinutes}m'
              : null);
      final timeSpan = (at != null && endAt != null)
          ? '${Fmt.time(at)} → ${Fmt.time(endAt)}'
          : null;
      final summary = [
        if (durationText != null) 'Halted $durationText',
        if (timeSpan != null) timeSpan,
      ].join(' · ');

      final explicitAddr = (m['address'] ??
              m['formattedAddress'] ??
              m['placeName'] ??
              m['locationName'])
          ?.toString()
          .trim();

      int? battery;
      final rawBattery = m['batteryPercent'];
      if (rawBattery is num) {
        battery = rawBattery.toInt().clamp(0, 100);
      } else if (rawBattery != null) {
        battery = int.tryParse(rawBattery.toString())?.clamp(0, 100);
      }

      out.add((
        index: 10000 + i,
        title: (m['title']?.toString().trim().isNotEmpty == true)
            ? m['title'].toString().trim()
            : 'Halt',
        latitude: lat,
        longitude: lng,
        address: (explicitAddr != null && explicitAddr.isNotEmpty)
            ? explicitAddr
            : null,
        summaryText: summary.isNotEmpty ? summary : null,
        insideGeofence: m['insideGeofence'] == true,
        capturedAt: at,
        endAt: endAt,
        interval: interval,
        batteryPercent: battery,
      ));
    }
    return out;
  }

  @override
  State<LocationTrackingDetailPage> createState() =>
      _LocationTrackingDetailPageState();
}

class _LocationTrackingDetailPageState
    extends State<LocationTrackingDetailPage> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _trail;
  List<Map<String, dynamic>> _events = [];
  GoogleMapController? _mapController;
  int? _focusedIndex;
  List<LatLng>? _snappedRoadPoints;
  List<LatLng>? _selectedTravelRoadPoints;
  bool _isRoadSnapped = false;
  List<LatLng>? _selectedTravelPoints;
  DateTime? _selectedTravelStartAt;
  DateTime? _selectedTravelEndAt;

  BitmapDescriptor? _iconStart;
  BitmapDescriptor? _iconStop;
  BitmapDescriptor? _iconHalt;
  BitmapDescriptor? _iconLive;
  BitmapDescriptor? _iconArrowOrange;
  BitmapDescriptor? _iconArrowBlue;
  Timer? _liveRefresh;
  late LiveTrackingItemModel _item;

  LiveTrackingItemModel get item => _item;
  bool get _isLiveSession => item.isLive;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    if (_isLiveSession) {
      // Live: current point only from /activities/tracking/live?active=true
      _loading = false;
      unawaited(_loadLiveCurrentPoint());
      _liveRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted && _isLiveSession) unawaited(_loadLiveCurrentPoint());
      });
    } else {
      final preTrail = widget.initialTrail;
      final preEvents = widget.initialEvents;
      if (preTrail != null && preEvents != null && preEvents.isNotEmpty) {
        _trail = AttendanceTrailLoader.flattenSessionTrail(preTrail);
        _events = AttendanceTrailLoader.clipAtCheckout(preEvents);
        _loading = false;
        unawaited(_snapTrailToRoads());
      } else {
        _loadTrail();
      }
    }
    _loadMarkerIcons();
  }

  @override
  void dispose() {
    _liveRefresh?.cancel();
    super.dispose();
  }

  Future<void> _loadLiveCurrentPoint() async {
    try {
      final loader = widget.loadLiveSessions;
      final full = loader != null
          ? await loader()
          : await ActivitiesRemoteDataSourceImpl().getLiveTrackingFull(
              activeOnly: true,
              limit: 100,
              offset: 0,
            );
      final raw = full['items'];
      if (raw is! List) return;
      LiveTrackingItemModel? match;
      for (final row in raw.whereType<Map>()) {
        final parsed = LiveTrackingItemModel.fromJson(
          Map<String, dynamic>.from(row),
        );
        final sameSession = item.sessionId.isNotEmpty &&
            parsed.sessionId == item.sessionId;
        final sameUser = item.userId.isNotEmpty && parsed.userId == item.userId;
        if (sameSession || (match == null && sameUser)) {
          match = parsed;
          if (sameSession) break;
        }
      }
      if (!mounted || match == null) return;
      setState(() {
        _item = item.copyWith(
          lastLatitude: match!.currentLatitude,
          lastLongitude: match.currentLongitude,
          lastPingAt: match.lastPingAt,
          trackingActive: match.trackingActive,
          status: match.status,
        );
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      // Keep the last known current point from the list payload.
      if (item.currentLatitude == null) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _loadMarkerIcons() async {
    final start = await TrackingMapMarkers.start();
    final stop = await TrackingMapMarkers.stop();
    final halt = await TrackingMapMarkers.halt();
    final arrowOrange = await TrackingMapMarkers.directionArrow(
      color: const Color(0xFFEA580C),
    );
    final arrowBlue = await TrackingMapMarkers.directionArrow(
      color: const Color(0xFF2563EB),
    );
    final live = item.isLive
        ? await TrackingMapMarkers.liveTravel(name: item.userName)
        : null;
    if (!mounted) return;
    setState(() {
      _iconStart = start;
      _iconStop = stop;
      _iconHalt = halt;
      _iconArrowOrange = arrowOrange;
      _iconArrowBlue = arrowBlue;
      _iconLive = live;
    });
  }

  Future<void> _loadTrail() async {
    if (_isLiveSession) {
      await _loadLiveCurrentPoint();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await AttendanceTrailLoader.load(item);
      if (!mounted) return;
      setState(() {
        _trail = result.trail;
        _events = AttendanceTrailLoader.clipAtCheckout(result.events);
        _focusedIndex = null;
        _snappedRoadPoints = null;
        _isRoadSnapped = false;
        _selectedTravelPoints = null;
        _selectedTravelRoadPoints = null;
        _selectedTravelStartAt = null;
        _selectedTravelEndAt = null;
        _loading = false;
      });
      unawaited(_snapTrailToRoads());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _snapTrailToRoads() async {
    if (_isLiveSession) return;
    final raw = _rawRoutePoints;
    if (raw.length < 2) return;
    // Snap each API lat/lng to the nearest road, then connect those points.
    // Do not invent a driving route between trail coordinates.
    final result = await RoadsRouteService.instance.snapOnlyToRoads(raw);
    if (!mounted) return;
    if (result.isRoadSnapped && result.points.length >= 2) {
      setState(() {
        _snappedRoadPoints = result.points;
        _isRoadSnapped = true;
      });
    }
  }

  /// Trail API lat/lng coordinates with good GPS accuracy (preferring
  /// <= 35m fixes when available so jumpy points do not distort the line).
  List<LatLng> get _rawRoutePoints {
    if (_isLiveSession) return const [];

    const maxGoodAccuracyMeters = 35.0;
    final accuratePts = <LatLng>[];
    final allPts = <LatLng>[];
    for (final e in _events) {
      final lat = (e['latitude'] as num?)?.toDouble() ??
          (e['lat'] as num?)?.toDouble();
      final lng = (e['longitude'] as num?)?.toDouble() ??
          (e['lng'] as num?)?.toDouble();
      if (!_isValidCoord(lat, lng)) continue;
      final pt = LatLng(lat!, lng!);
      allPts.add(pt);

      final source = (e['source']?.toString() ?? '').toUpperCase();
      final acc = (e['accuracy'] as num?)?.toDouble();
      final isAnchor = source == 'CHECKIN' ||
          source == 'AUTO_CHECKIN' ||
          source.contains('CHECKOUT') ||
          _isExplicitApiHalt(e, source);
      if (isAnchor || acc == null || acc <= 0 || acc <= maxGoodAccuracyMeters) {
        accuratePts.add(pt);
      }
    }
    final pts = accuratePts.length >= 2 ? accuratePts : allPts;
    if (pts.length >= 2) return pts;

    final seeded = <LatLng>[];
    if (_isValidCoord(item.checkInLatitude, item.checkInLongitude)) {
      seeded.add(LatLng(item.checkInLatitude!, item.checkInLongitude!));
    } else if (pts.isNotEmpty) {
      seeded.add(pts.first);
    }
    if (_isValidCoord(item.checkOutLatitude, item.checkOutLongitude)) {
      final outPt = LatLng(item.checkOutLatitude!, item.checkOutLongitude!);
      if (seeded.isEmpty ||
          (seeded.last.latitude - outPt.latitude).abs() > 1e-5 ||
          (seeded.last.longitude - outPt.longitude).abs() > 1e-5) {
        seeded.add(outPt);
      }
    } else if (_isValidCoord(item.lastLatitude, item.lastLongitude)) {
      final last = LatLng(item.lastLatitude!, item.lastLongitude!);
      if (seeded.isEmpty ||
          (seeded.last.latitude - last.latitude).abs() > 1e-5 ||
          (seeded.last.longitude - last.longitude).abs() > 1e-5) {
        seeded.add(last);
      }
    }
    return seeded.length >= 2 ? seeded : pts;
  }

  List<LatLng> get _routePoints {
    final snapped = _snappedRoadPoints;
    if (_isRoadSnapped && snapped != null && snapped.length >= 2) {
      return snapped;
    }
    return _rawRoutePoints;
  }

  bool _isExplicitApiHalt(Map<String, dynamic> rawItem, String source) {
    if (source == 'HALT') return true;
    if (rawItem['isHalt'] == true) return true;
    final status = (rawItem['status']?.toString() ?? '').toUpperCase();
    final eventType = (rawItem['eventType']?.toString() ?? '').toUpperCase();
    final type = (rawItem['type']?.toString() ?? '').toUpperCase();
    return status == 'HALT' || eventType == 'HALT' || type == 'HALT';
  }

  List<_TrailEvent> get _classifiedEvents {
    final out = <_TrailEvent>[];
    for (var i = 0; i < _events.length; i++) {
      final rawItem = _events[i];
      final prev = i > 0 ? _events[i - 1] : null;
      final lat = (rawItem['latitude'] as num?)?.toDouble() ?? 0;
      final lng = (rawItem['longitude'] as num?)?.toDouble() ?? 0;
      final source = (rawItem['source']?.toString() ?? 'PING').toUpperCase();
      final inside = rawItem['insideGeofence'] == true;
      final capturedAtStr = rawItem['capturedAt']?.toString() ??
          rawItem['createdAt']?.toString() ??
          '';
      final capturedAt = capturedAtStr.isNotEmpty
          ? DateTime.tryParse(capturedAtStr)?.toLocal()
          : null;

      Duration? interval;
      double dist = 0;
      if (prev != null) {
        final prevStr = prev['capturedAt'] ?? prev['createdAt'];
        final prevTime = prevStr != null
            ? DateTime.tryParse(prevStr.toString())?.toLocal()
            : null;
        if (capturedAt != null && prevTime != null) {
          interval = capturedAt.difference(prevTime);
        }
        final pLat = (prev['latitude'] as num?)?.toDouble() ?? 0;
        final pLng = (prev['longitude'] as num?)?.toDouble() ?? 0;
        if (pLat != 0 && pLng != 0 && lat != 0 && lng != 0) {
          dist = Geolocator.distanceBetween(pLat, pLng, lat, lng);
        }
      }

      // Check-in / Check-out / explicit API Halt only; intermediate PINGs are Travel (never fake Halt).
      String title = 'Travel';
      String badge = 'TRAVEL';
      Color color = const Color(0xFF2563EB);
      if (source == 'CHECKIN' || source == 'AUTO_CHECKIN') {
        title = 'Punch In';
        badge = 'CHECKIN';
        color = const Color(0xFF16A34A);
      } else if (source.contains('CHECKOUT')) {
        title = source == 'AUTO_CHECKOUT' ? 'Auto Check Out' : 'Punch Out';
        badge = 'CHECKOUT';
        color = const Color(0xFFDC2626);
      } else if (_isExplicitApiHalt(rawItem, source)) {
        title = 'Halt';
        badge = 'HALT';
        color = const Color(0xFFF97316);
      }

      final address = (rawItem['address'] ??
              rawItem['formattedAddress'] ??
              rawItem['placeName'] ??
              rawItem['locationName'])
          ?.toString()
          .trim();

      int? battery;
      final rawBattery = rawItem['batteryPercent'];
      if (rawBattery is num) {
        battery = rawBattery.toInt().clamp(0, 100);
      } else if (rawBattery != null) {
        battery = int.tryParse(rawBattery.toString())?.clamp(0, 100);
      }

      // Session-level remarks / odometer for punch in/out cards.
      String? remarks;
      double? odometerReading;
      String? odometerUploadId;
      String? odometerFileName;
      bool? odometerSkipped;
      if (badge == 'CHECKIN') {
        remarks = _trailString('remarks') ??
            _trailString('checkInRemarks') ??
            _stringOf(rawItem['remarks']);
        odometerReading = _trailOdometerReading(checkOut: false);
        odometerUploadId = _trailOdometerUploadId(checkOut: false);
        odometerFileName = _trailString('odometerFileName');
        odometerSkipped =
            odometerReading == null && odometerUploadId == null && remarks != null;
      } else if (badge == 'CHECKOUT') {
        remarks = _trailString('checkOutRemarks') ??
            _trailString('remarks') ??
            _stringOf(rawItem['remarks']);
        odometerReading = _trailOdometerReading(checkOut: true);
        odometerUploadId = _trailOdometerUploadId(checkOut: true);
        odometerFileName = _trailString('checkOutOdometerFileName');
        odometerSkipped =
            odometerReading == null && odometerUploadId == null && remarks != null;
      }

      out.add(
        _TrailEvent(
          index: i,
          title: title,
          badge: badge,
          color: color,
          latitude: lat,
          longitude: lng,
          address: (address != null && address.isNotEmpty) ? address : null,
          insideGeofence: inside,
          capturedAt: capturedAt,
          interval: interval,
          distanceMoved: dist,
          batteryPercent: battery,
          remarks: remarks,
          odometerReading: odometerReading,
          odometerUploadId: odometerUploadId,
          odometerFileName: odometerFileName,
          odometerSkipped: odometerSkipped,
        ),
      );
    }
    return out;
  }

  String? _stringOf(dynamic value) {
    final raw = value?.toString().trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  String? _trailString(String key) {
    final fromRoot = _stringOf(_trail?[key]);
    if (fromRoot != null) return fromRoot;
    final session = _trail?['session'];
    if (session is Map) return _stringOf(session[key]);
    return null;
  }

  double? _trailOdometerReading({required bool checkOut}) {
    final key = checkOut ? 'checkOutOdometerReading' : 'odometerReading';
    dynamic raw = _trail?[key];
    if (raw == null) {
      final session = _trail?['session'];
      if (session is Map) raw = session[key];
    }
    if (raw is num) return raw.toDouble();
    if (raw == null) return null;
    return double.tryParse(raw.toString().trim());
  }

  String? _trailOdometerUploadId({required bool checkOut}) {
    final key = checkOut ? 'checkOutOdometerUploadId' : 'odometerUploadId';
    return _trailString(key);
  }

  /// Halts extracted from the backend `timeline.events` object (used for map markers).
  List<_TrailEvent> get _apiTimelineHalts {
    return [
      for (final h in LocationTrackingDetailPage.extractApiTimelineHalts(_trail))
        _TrailEvent(
          index: h.index,
          title: h.title,
          badge: 'HALT',
          color: const Color(0xFFF97316),
          latitude: h.latitude,
          longitude: h.longitude,
          address: h.address,
          summaryText: h.summaryText,
          insideGeofence: h.insideGeofence,
          capturedAt: h.capturedAt,
          endAt: h.endAt,
          interval: h.interval,
          distanceMoved: 0,
          batteryPercent: h.batteryPercent,
        ),
    ];
  }

  /// Map markers: Check-in, Halt(s) from `timeline.events` (or explicit trail items), and Check-out.
  List<_TrailEvent> get _markerEvents {
    if (_isLiveSession) return const [];
    final base = _classifiedEvents
        .where((e) =>
            e.badge == 'CHECKIN' ||
            e.badge == 'HALT' ||
            e.badge == 'CHECKOUT')
        .toList();
    final apiHalts = _apiTimelineHalts;
    if (apiHalts.isEmpty) return base;

    final merged = base.where((e) => e.badge != 'HALT').toList();
    final explicitHalts = base.where((e) => e.badge == 'HALT').toList();
    merged.addAll(apiHalts);
    for (final h in explicitHalts) {
      final covered = apiHalts.any((ah) =>
          Geolocator.distanceBetween(
            ah.latitude,
            ah.longitude,
            h.latitude,
            h.longitude,
          ) <
          35);
      if (!covered) merged.add(h);
    }
    return merged;
  }

  String _formatTravelSummary(double meters, Duration duration) {
    final km = (meters / 1000).toStringAsFixed(2);
    final totalSec = duration.inSeconds.abs();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final timeStr = h > 0
        ? (m > 0 ? '$h hr $m min' : '$h hr')
        : (m > 0 ? '$m min' : '$s sec');
    return '$km km · $timeStr';
  }

  bool _isZeroKmTravel(double meters) =>
      (meters / 1000).toStringAsFixed(2) == '0.00';

  /// Timeline entries: Punch In → Travel (only if km > 0) → Halt → Punch Out.
  /// Tracking after punch-out is ignored and never shown.
  List<_TrailEvent> get _timelineEvents {
    if (_isLiveSession) return const [];
    final base = _classifiedEvents;
    if (base.isEmpty) return const [];

    final hasExplicitHalt = base.any((e) => e.badge == 'HALT');
    final apiHalts = _apiTimelineHalts;
    final List<_TrailEvent> all;
    if (!hasExplicitHalt && apiHalts.isNotEmpty) {
      int orderFor(_TrailEvent e) => e.badge == 'CHECKIN'
          ? 0
          : (e.badge == 'CHECKOUT' ? 3 : (e.badge == 'HALT' ? 2 : 1));
      all = <_TrailEvent>[...base, ...apiHalts]
        ..sort((a, b) {
          final ta = a.capturedAt;
          final tb = b.capturedAt;
          if (ta != null && tb != null) {
            final cmp = ta.compareTo(tb);
            if (cmp != 0) return cmp;
          } else if (ta != null || tb != null) {
            return ta == null ? 1 : -1;
          }
          return orderFor(a).compareTo(orderFor(b));
        });
    } else {
      all = base;
    }

    final timeline = <_TrailEvent>[];
    var segDistance = 0.0;
    DateTime? segStartAt;
    DateTime? segLastAt;
    var segHasTravelPings = false;
    _TrailEvent? segMidSample;
    var segMidCount = 0;
    var segPoints = <LatLng>[];
    var punchedOut = false;

    void resetTravelSegment() {
      segDistance = 0.0;
      segHasTravelPings = false;
      segMidSample = null;
      segMidCount = 0;
      segLastAt = null;
      segPoints = <LatLng>[];
    }

    void addSegPoint(double lat, double lng) {
      if (!_isValidCoord(lat, lng)) return;
      final pt = LatLng(lat, lng);
      if (segPoints.isEmpty ||
          (segPoints.last.latitude - pt.latitude).abs() > 1e-6 ||
          (segPoints.last.longitude - pt.longitude).abs() > 1e-6) {
        segPoints.add(pt);
      }
    }

    void flushTravelSegment({DateTime? endAt, LatLng? endPoint}) {
      if (_isZeroKmTravel(segDistance)) {
        resetTravelSegment();
        return;
      }
      if (endPoint != null) {
        addSegPoint(endPoint.latitude, endPoint.longitude);
      }
      final start = segStartAt;
      final end = endAt ?? segLastAt ?? segMidSample?.capturedAt;
      final dur = (start != null && end != null && !end.isBefore(start))
          ? end.difference(start)
          : Duration.zero;
      final fallbackPt = segPoints.isNotEmpty ? segPoints.first : null;
      timeline.add(
        _TrailEvent(
          index: -(timeline.length + 1),
          title: 'Travel',
          badge: 'TRAVEL',
          color: const Color(0xFF2563EB),
          latitude: segMidSample?.latitude ?? fallbackPt?.latitude ?? 0,
          longitude: segMidSample?.longitude ?? fallbackPt?.longitude ?? 0,
          summaryText: _formatTravelSummary(segDistance, dur),
          insideGeofence: true,
          capturedAt: segStartAt,
          endAt: end,
          interval: dur,
          distanceMoved: segDistance,
          segmentPoints: List<LatLng>.unmodifiable(segPoints),
        ),
      );
      resetTravelSegment();
    }

    for (final e in all) {
      if (punchedOut) break;
      if (e.badge == 'CHECKIN') {
        timeline.add(e);
        segStartAt = e.capturedAt;
        resetTravelSegment();
        segLastAt = e.capturedAt;
        addSegPoint(e.latitude, e.longitude);
      } else if (e.badge == 'HALT' || e.badge == 'CHECKOUT') {
        segDistance += e.distanceMoved;
        final endPt = _isValidCoord(e.latitude, e.longitude)
            ? LatLng(e.latitude, e.longitude)
            : null;
        flushTravelSegment(endAt: e.capturedAt, endPoint: endPt);
        timeline.add(e);
        if (e.badge == 'CHECKOUT') {
          punchedOut = true;
          break;
        }
        final nextStart = e.endAt ?? e.capturedAt;
        segStartAt = nextStart;
        segLastAt = nextStart;
        if (endPt != null) segPoints.add(endPt);
      } else {
        // Intermediate PING / Travel point
        segHasTravelPings = true;
        segStartAt ??= e.capturedAt;
        if (e.capturedAt != null) segLastAt = e.capturedAt;
        segDistance += e.distanceMoved;
        segMidCount++;
        if (segMidSample == null || segMidCount % 2 == 0) {
          segMidSample = e;
        }
        addSegPoint(e.latitude, e.longitude);
      }
    }

    // Open sessions without punch-out can still show an in-progress travel leg.
    if (!punchedOut) {
      flushTravelSegment(endAt: segLastAt);
    }
    return timeline;
  }

  void _focusEvent(_TrailEvent e) {
    if (e.badge == 'TRAVEL') {
      // Tap again on selected Travel row to return to the full route.
      if (_focusedIndex == e.index) {
        setState(() {
          _focusedIndex = null;
          _selectedTravelPoints = null;
          _selectedTravelRoadPoints = null;
          _selectedTravelStartAt = null;
          _selectedTravelEndAt = null;
        });
        final c = _mapController;
        if (c != null && _focusPoints.length >= 2) {
          unawaited(_fitCameraBounds(c, _focusPoints, padding: 56));
        }
        return;
      }

      final segPts = e.segmentPoints.length >= 2
          ? e.segmentPoints
          : _rawRoutePoints;
      setState(() {
        _focusedIndex = e.index;
        _selectedTravelPoints = segPts;
        _selectedTravelRoadPoints = null;
        _selectedTravelStartAt = e.capturedAt;
        _selectedTravelEndAt = e.endAt;
      });
      final c = _mapController;
      if (c != null && segPts.length >= 2) {
        unawaited(_fitCameraBounds(c, segPts, padding: 64));
      } else if (c != null && segPts.length == 1) {
        c.animateCamera(CameraUpdate.newLatLngZoom(segPts.first, 16.5));
      }

      if (segPts.length >= 2) {
        final tappedIndex = e.index;
        unawaited(
          RoadsRouteService.instance.snapOnlyToRoads(segPts).then((result) {
            if (!mounted || _focusedIndex != tappedIndex) return;
            if (result.isRoadSnapped && result.points.length >= 2) {
              setState(() => _selectedTravelRoadPoints = result.points);
            }
          }),
        );
      }
      return;
    }

    setState(() {
      _focusedIndex = e.index;
      _selectedTravelPoints = null;
      _selectedTravelRoadPoints = null;
      _selectedTravelStartAt = null;
      _selectedTravelEndAt = null;
    });
    if (e.latitude != 0 && e.longitude != 0) {
      _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(e.latitude, e.longitude), 16.5),
      );
    }
  }

  void _openFullscreenMap() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullscreenRouteMapPage(
          title: item.userName,
          subtitle: item.userRole.isNotEmpty ? item.userRole : item.role,
          initialCamera: _initialCamera,
          markers: _markers(),
          polylines: _polylines(),
        ),
      ),
    );
  }

  Set<Marker> _markers() {
    final selectedTravel = _selectedTravelPoints;
    if (selectedTravel != null && selectedTravel.isNotEmpty) {
      final travelMarkers = <Marker>{
        Marker(
          markerId: const MarkerId('travel_start'),
          position: selectedTravel.first,
          infoWindow: InfoWindow(
            title: 'Travel Start · ${item.userName}',
            snippet: _selectedTravelStartAt != null
                ? Fmt.time(_selectedTravelStartAt)
                : 'Start of travel',
          ),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueAzure,
          ),
          anchor: const Offset(0.5, 0.92),
          zIndexInt: 6,
          onTap: () {
            _mapController?.animateCamera(
              CameraUpdate.newLatLngZoom(selectedTravel.first, 16.5),
            );
          },
        ),
      };
      if (selectedTravel.length >= 2) {
        travelMarkers.add(
          Marker(
            markerId: const MarkerId('travel_end'),
            position: selectedTravel.last,
            infoWindow: InfoWindow(
              title: 'Travel End · ${item.userName}',
              snippet: _selectedTravelEndAt != null
                  ? Fmt.time(_selectedTravelEndAt)
                  : 'End of travel',
            ),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueBlue,
            ),
            anchor: const Offset(0.5, 0.92),
            zIndexInt: 6,
            onTap: () {
              _mapController?.animateCamera(
                CameraUpdate.newLatLngZoom(selectedTravel.last, 16.5),
              );
            },
          ),
        );
        final arrowIcon = _iconArrowBlue;
        final travelRoad = _selectedTravelRoadPoints;
        if (arrowIcon != null &&
            travelRoad != null &&
            travelRoad.length >= 2) {
          final arrows = LocationTrackingDetailPage.buildDirectionArrows(
            travelRoad,
            avoidPositions: [travelRoad.first, travelRoad.last],
          );
          for (var i = 0; i < arrows.length; i++) {
            final a = arrows[i];
            travelMarkers.add(
              Marker(
                markerId: MarkerId('travel_dir_$i'),
                position: a.position,
                icon: arrowIcon,
                rotation: a.bearing,
                flat: true,
                anchor: const Offset(0.5, 0.5),
                zIndexInt: 1,
              ),
            );
          }
        }
      }
      return travelMarkers;
    }

    // Check-In, explicit API Halt (when present), and Check-Out. Live marker when on duty.
    final markers = <Marker>{};
    final events = _markerEvents;
    final fallbackStart = BitmapDescriptor.defaultMarkerWithHue(
      BitmapDescriptor.hueGreen,
    );
    final fallbackStop = BitmapDescriptor.defaultMarkerWithHue(
      BitmapDescriptor.hueRed,
    );
    final fallbackHalt = BitmapDescriptor.defaultMarkerWithHue(
      BitmapDescriptor.hueOrange,
    );

    // Collapse near-duplicate halt pings so labels/pins don't stack.
    final placedHalts = <LatLng>[];
    bool tooCloseToExistingHalt(LatLng pos) {
      for (final h in placedHalts) {
        final d = Geolocator.distanceBetween(
          h.latitude,
          h.longitude,
          pos.latitude,
          pos.longitude,
        );
        if (d < 35) return true;
      }
      return false;
    }

    for (final e in events) {
      if (e.latitude == 0 && e.longitude == 0) continue;
      final pos = LatLng(e.latitude, e.longitude);

      late final BitmapDescriptor icon;
      late final String title;
      late final double z;

      if (e.badge == 'CHECKIN') {
        icon = _iconStart ?? fallbackStart;
        title = '${e.title} · ${item.userName}';
        z = 3;
      } else if (e.badge == 'CHECKOUT') {
        icon = _iconStop ?? fallbackStop;
        title = '${e.title} · ${item.userName}';
        z = 3;
      } else {
        // source PING → Halt (dedupe nearby)
        if (tooCloseToExistingHalt(pos)) continue;
        placedHalts.add(pos);
        icon = _iconHalt ?? fallbackHalt;
        title = '${e.title} · ${item.userName}';
        z = 2;
      }

      markers.add(
        Marker(
          markerId: MarkerId('evt_${e.index}_${e.badge}'),
          position: pos,
          infoWindow: InfoWindow(
            title: title,
            snippet: e.badge == 'HALT'
                ? (e.summaryText ??
                    e.address ??
                    (e.capturedAt != null ? Fmt.time(e.capturedAt) : null))
                : (e.address ??
                    (e.capturedAt != null ? Fmt.time(e.capturedAt) : null)),
          ),
          icon: icon,
          anchor: const Offset(0.5, 0.92),
          zIndexInt: z.round(),
          alpha: 1,
          onTap: () => _focusEvent(e),
        ),
      );
    }

    // Live / during travel — avatar + name marker at latest point.
    if (item.isLive) {
      LatLng? livePos;
      if (_isValidCoord(item.currentLatitude, item.currentLongitude)) {
        livePos = LatLng(item.currentLatitude!, item.currentLongitude!);
      } else if (_routePoints.isNotEmpty) {
        livePos = _routePoints.last;
      }
      if (livePos != null) {
        markers.add(
          Marker(
            markerId: const MarkerId('live_travel'),
            position: livePos,
            infoWindow: InfoWindow(
              title: item.userName,
              snippet: 'On duty · live tracking',
            ),
            icon: _iconLive ??
                BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueGreen,
                ),
            anchor: const Offset(0.5, 0.52),
            zIndexInt: 5,
            onTap: () {
              _mapController?.animateCamera(
                CameraUpdate.newLatLngZoom(livePos!, 16.5),
              );
            },
          ),
        );
      }
    }

    final arrowIcon = _iconArrowOrange;
    final routePts = _snappedRoadPoints ?? const <LatLng>[];
    if (!_isLiveSession &&
        _isRoadSnapped &&
        arrowIcon != null &&
        routePts.length >= 2) {
      final avoid = markers.map((m) => m.position).toList(growable: false);
      final arrows = LocationTrackingDetailPage.buildDirectionArrows(
        routePts,
        avoidPositions: avoid,
      );
      for (var i = 0; i < arrows.length; i++) {
        final a = arrows[i];
        markers.add(
          Marker(
            markerId: MarkerId('route_dir_$i'),
            position: a.position,
            icon: arrowIcon,
            rotation: a.bearing,
            flat: true,
            anchor: const Offset(0.5, 0.5),
            zIndexInt: 1,
          ),
        );
      }
    }

    return markers;
  }

  Set<Polyline> _polylines() {
    if (_isLiveSession) return {};
    final selectedTravel = _selectedTravelPoints;
    if (selectedTravel != null && selectedTravel.isNotEmpty) {
      final travelRoad = _selectedTravelRoadPoints;
      if (travelRoad == null || travelRoad.length < 2) return {};
      final pts = travelRoad.length > 400
          ? MapEfficiency.downsampleLatLng(travelRoad, maxPoints: 400)
          : travelRoad;
      return {
        Polyline(
          polylineId: const PolylineId('selected_travel'),
          points: pts,
          color: const Color(0xFF2563EB),
          width: 6,
          geodesic: false,
          jointType: JointType.round,
          endCap: Cap.roundCap,
          startCap: Cap.roundCap,
        ),
      };
    }

    // Draw only nearest-road snapped points from the trail API coordinates.
    final snapped = _snappedRoadPoints;
    if (!_isRoadSnapped || snapped == null || snapped.length < 2) return {};
    final pts = snapped.length > 400
        ? MapEfficiency.downsampleLatLng(snapped, maxPoints: 400)
        : snapped;
    return {
      Polyline(
        polylineId: const PolylineId('route'),
        points: pts,
        color: const Color(0xFFEA580C),
        width: 5,
        geodesic: false,
        jointType: JointType.round,
        endCap: Cap.roundCap,
        startCap: Cap.roundCap,
      ),
    };
  }

  bool _isValidCoord(double? lat, double? lng) =>
      lat != null && lng != null && (lat.abs() > 1e-6 || lng.abs() > 1e-6);

  List<LatLng> get _focusPoints {
    if (_isLiveSession) {
      if (_isValidCoord(item.currentLatitude, item.currentLongitude)) {
        return [LatLng(item.currentLatitude!, item.currentLongitude!)];
      }
      return const [];
    }
    final pts = _routePoints;
    if (pts.isNotEmpty) return pts;
    final raw = _rawRoutePoints
        .where((p) => _isValidCoord(p.latitude, p.longitude))
        .toList(growable: false);
    if (raw.isNotEmpty) return raw;
    final eventPts = [
      for (final e in _markerEvents)
        if (_isValidCoord(e.latitude, e.longitude))
          LatLng(e.latitude, e.longitude),
    ];
    if (eventPts.isNotEmpty) return eventPts;
    return <LatLng>[
      if (_isValidCoord(item.checkInLatitude, item.checkInLongitude))
        LatLng(item.checkInLatitude!, item.checkInLongitude!),
      if (_isValidCoord(item.lastLatitude, item.lastLongitude))
        LatLng(item.lastLatitude!, item.lastLongitude!),
      if (_isValidCoord(item.siteLatitude, item.siteLongitude))
        LatLng(item.siteLatitude!, item.siteLongitude!),
    ];
  }

  CameraPosition get _initialCamera {
    final pts = _focusPoints;
    if (pts.isEmpty) {
      return const CameraPosition(target: LatLng(13.0827, 80.2707), zoom: 12);
    }
    if (pts.length == 1) {
      return CameraPosition(target: pts.first, zoom: 15);
    }
    var minLat = pts.first.latitude;
    var maxLat = pts.first.latitude;
    var minLng = pts.first.longitude;
    var maxLng = pts.first.longitude;
    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    return CameraPosition(
      target: LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2),
      zoom: 12.5,
    );
  }

  DateTime? _parseTimestamp(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : DateTime.tryParse(s);
  }

  String get _checkInLabel =>
      Fmt.time(item.checkInAt ?? _parseTimestamp(_trail?['checkInAt']));
  String get _checkOutLabel =>
      Fmt.time(item.checkOutAt ?? _parseTimestamp(_trail?['checkOutAt']));

  String get _statusLabel {
    if (item.isLive) return 'Tracking';
    if (item.checkOutAt != null) return 'Completed';
    return item.status.isNotEmpty ? item.status : 'Open';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 48,
        iconTheme: const IconThemeData(color: AppColors.secondary),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
            color: AppColors.secondary,
          ),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.userName,
              style: GoogleFonts.outfit(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
            Text(
              item.userRole.isNotEmpty ? item.userRole : item.role,
              style: GoogleFonts.outfit(
                fontSize: 11.5,
                color: AppColors.grey,
              ),
            ),
          ],
        ),
        actions: [
          if (item.isLive)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Live',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF059669),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? AppErrorView(error: _error!, onRetry: _loadTrail)
              : RefreshIndicator(
                  onRefresh: _loadTrail,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      _MetricsGrid(
                        checkIn: _checkInLabel,
                        checkOut: _checkOutLabel,
                        visit: item.displayTitle,
                        status: _statusLabel,
                        isLive: item.isLive,
                      ),
                      const SizedBox(height: 12),
                      _MapCard(
                        supportsMaps: _supportsMaps,
                        initialCamera: _initialCamera,
                        markers: _markers(),
                        polylines: _polylines(),
                        liveLabel: _selectedTravelPoints != null
                            ? 'Travel · ${_selectedTravelStartAt != null ? Fmt.time(_selectedTravelStartAt) : 'Start'} → ${_selectedTravelEndAt != null ? Fmt.time(_selectedTravelEndAt) : 'End'}'
                            : item.isLive
                                ? 'Live · current location'
                                : 'Route',
                        onMapCreated: (c) => _mapController = c,
                        onFullscreen: _openFullscreenMap,
                        pointCount: item.isLive
                            ? (_isValidCoord(
                                    item.currentLatitude, item.currentLongitude)
                                ? 1
                                : 0)
                            : (_selectedTravelPoints != null
                                ? _selectedTravelPoints!.length
                                : _routePoints.length),
                        rawPointCount:
                            item.isLive ? 1 : _rawRoutePoints.length,
                        isRoadSnapped: item.isLive ? false : _isRoadSnapped,
                        hasFocusedEvent: _focusedIndex != null,
                      ),
                      const SizedBox(height: 12),
                      if (item.isLive)
                        _LiveCurrentPointCard(item: item)
                      else
                        _TimelineCard(
                          events: _timelineEvents,
                          focusedIndex: _focusedIndex,
                          onTap: _focusEvent,
                        ),
                    ],
                  ),
                ),
    );
  }
}

class _MetricsGrid extends StatelessWidget {
  final String checkIn;
  final String checkOut;
  final String visit;
  final String status;
  final bool isLive;

  const _MetricsGrid({
    required this.checkIn,
    required this.checkOut,
    required this.visit,
    required this.status,
    this.isLive = false,
  });

  @override
  Widget build(BuildContext context) {
    final badgeBg = isLive
        ? const Color(0xFFECFDF5)
        : const Color(0xFFEFF6FF);
    final badgeFg = isLive
        ? const Color(0xFF059669)
        : AppColors.primary;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.assignment_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'VISIT',
                      style: GoogleFonts.outfit(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      visit,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: badgeFg,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      status,
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MetricCell(
                  label: 'CHECK-IN',
                  value: checkIn,
                  icon: Icons.login_rounded,
                  accentColor: const Color(0xFF16A34A),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricCell(
                  label: 'CHECK-OUT',
                  value: checkOut,
                  icon: Icons.logout_rounded,
                  accentColor: const Color(0xFFDC2626),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;

  const _MetricCell({
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: accentColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.secondary,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

List<LatLng> _collectBoundsPoints(
  Set<Marker> markers,
  Set<Polyline> polylines,
) {
  return <LatLng>[
    for (final m in markers)
      if (m.position.latitude.abs() > 1e-6 ||
          m.position.longitude.abs() > 1e-6)
        m.position,
    for (final line in polylines)
      for (final p in line.points)
        if (p.latitude.abs() > 1e-6 || p.longitude.abs() > 1e-6) p,
  ];
}

Future<void> _fitCameraBounds(
  GoogleMapController controller,
  Iterable<LatLng> points, {
  double padding = 64,
}) async {
  final pts = points.toList(growable: false);
  if (pts.isEmpty) return;

  if (pts.length == 1) {
    try {
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(pts.first, 15),
      );
    } catch (_) {}
    return;
  }

  var minLat = pts.first.latitude;
  var maxLat = pts.first.latitude;
  var minLng = pts.first.longitude;
  var maxLng = pts.first.longitude;
  for (final p in pts) {
    if (p.latitude < minLat) minLat = p.latitude;
    if (p.latitude > maxLat) maxLat = p.latitude;
    if (p.longitude < minLng) minLng = p.longitude;
    if (p.longitude > maxLng) maxLng = p.longitude;
  }

  // Identical / tiny bounds crash or black-out the iOS map.
  const minDelta = 0.0008;
  if ((maxLat - minLat).abs() < minDelta) {
    minLat -= minDelta;
    maxLat += minDelta;
  }
  if ((maxLng - minLng).abs() < minDelta) {
    minLng -= minDelta;
    maxLng += minDelta;
  }

  try {
    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        padding,
      ),
    );
  } catch (_) {
    try {
      final mid = LatLng(
        (minLat + maxLat) / 2,
        (minLng + maxLng) / 2,
      );
      await controller.animateCamera(CameraUpdate.newLatLngZoom(mid, 13.5));
    } catch (_) {}
  }
}

class _MapCard extends StatefulWidget {
  final bool supportsMaps;
  final CameraPosition initialCamera;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final String liveLabel;
  final void Function(GoogleMapController) onMapCreated;
  final VoidCallback onFullscreen;
  final int pointCount;
  final int rawPointCount;
  final bool isRoadSnapped;
  final bool hasFocusedEvent;

  const _MapCard({
    required this.supportsMaps,
    required this.initialCamera,
    required this.markers,
    required this.polylines,
    required this.liveLabel,
    required this.onMapCreated,
    required this.onFullscreen,
    required this.pointCount,
    this.rawPointCount = 0,
    this.isRoadSnapped = false,
    this.hasFocusedEvent = false,
  });

  @override
  State<_MapCard> createState() => _MapCardState();
}

class _MapCardState extends State<_MapCard> {
  GoogleMapController? _localController;
  bool _mapReady = false;
  bool _mapSurfaceReady = false;
  String? _lastBoundsSig;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _mapSurfaceReady = true);
    });
  }

  String _boundsSig(List<LatLng> pts) {
    if (pts.isEmpty) return 'empty';
    return '${pts.length}:${pts.first.latitude.toStringAsFixed(5)},'
        '${pts.first.longitude.toStringAsFixed(5)}:'
        '${pts.last.latitude.toStringAsFixed(5)},'
        '${pts.last.longitude.toStringAsFixed(5)}';
  }

  Future<void> _fitBounds({bool force = false}) async {
    final c = _localController;
    if (c == null || !_mapReady) return;
    final pts = _collectBoundsPoints(widget.markers, widget.polylines);
    if (pts.isEmpty) return;
    final sig = _boundsSig(pts);
    if (!force && sig == _lastBoundsSig) return;
    _lastBoundsSig = sig;
    await _fitCameraBounds(c, pts, padding: 56);
  }

  @override
  void didUpdateWidget(covariant _MapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.hasFocusedEvent) {
      unawaited(_fitBounds());
    }
  }

  Future<void> _zoomBy(double delta) async {
    final c = _localController;
    if (c == null) return;
    final z = await c.getZoomLevel();
    await c.animateCamera(CameraUpdate.zoomTo((z + delta).clamp(3.0, 20.0)));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Route Map',
                        style: GoogleFonts.outfit(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.secondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.liveLabel,
                        style: GoogleFonts.outfit(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Full screen',
                  onPressed: widget.supportsMaps ? widget.onFullscreen : null,
                  icon: const Icon(
                    Icons.fullscreen_rounded,
                    color: Color(0xFF334155),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 380,
            child: widget.supportsMaps
                ? Stack(
                    children: [
                      if (!_mapSurfaceReady)
                        const ColoredBox(
                          color: Color(0xFFE8EEF5),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      else
                        GoogleMap(
                          initialCameraPosition: widget.initialCamera,
                          markers: widget.markers,
                          polylines: widget.polylines,
                          myLocationButtonEnabled: false,
                          myLocationEnabled: false,
                          zoomControlsEnabled: false,
                          compassEnabled: false,
                          mapToolbarEnabled: false,
                          buildingsEnabled: false,
                          indoorViewEnabled: false,
                          trafficEnabled: false,
                          tiltGesturesEnabled: false,
                          onMapCreated: (c) async {
                            _localController = c;
                            widget.onMapCreated(c);
                            await Future<void>.delayed(
                              const Duration(milliseconds: 350),
                            );
                            if (!mounted) return;
                            _mapReady = true;
                            if (!widget.hasFocusedEvent) {
                              await _fitBounds(force: true);
                            }
                          },
                        ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: _MapZoomControls(
                          onZoomIn: () => _zoomBy(1),
                          onZoomOut: () => _zoomBy(-1),
                          onFitBounds: () => _fitBounds(force: true),
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: Text(
                      '${widget.pointCount} route points · maps unavailable on this platform',
                      style: GoogleFonts.outfit(color: AppColors.grey),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.isRoadSnapped && widget.pointCount >= 2
                        ? '${widget.pointCount} points · road snapped'
                        : widget.rawPointCount >= 2
                            ? '${widget.rawPointCount} GPS points'
                            : widget.rawPointCount == 1
                                ? '1 GPS point recorded'
                                : 'No route points yet',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      color: AppColors.grey,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed:
                      widget.supportsMaps ? widget.onFullscreen : null,
                  icon: const Icon(Icons.open_in_full_rounded, size: 16),
                  label: Text(
                    'Full screen',
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MapZoomControls extends StatelessWidget {
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback? onFitBounds;

  const _MapZoomControls({
    required this.onZoomIn,
    required this.onZoomOut,
    this.onFitBounds,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onFitBounds != null) ...[
            InkWell(
              onTap: onFitBounds,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
              child: const SizedBox(
                width: 42,
                height: 42,
                child: Icon(
                  Icons.my_location_rounded,
                  size: 19,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
            const SizedBox(
              width: 28,
              child: Divider(height: 1, color: Color(0xFFE2E8F0)),
            ),
          ],
          InkWell(
            onTap: onZoomIn,
            borderRadius: onFitBounds == null
                ? const BorderRadius.vertical(top: Radius.circular(12))
                : BorderRadius.zero,
            child: const SizedBox(
              width: 42,
              height: 42,
              child: Icon(Icons.add_rounded, color: Color(0xFF0F172A)),
            ),
          ),
          const SizedBox(
            width: 28,
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),
          InkWell(
            onTap: onZoomOut,
            borderRadius:
                const BorderRadius.vertical(bottom: Radius.circular(12)),
            child: const SizedBox(
              width: 42,
              height: 42,
              child: Icon(Icons.remove_rounded, color: Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullscreenRouteMapPage extends StatefulWidget {
  final String title;
  final String subtitle;
  final CameraPosition initialCamera;
  final Set<Marker> markers;
  final Set<Polyline> polylines;

  const _FullscreenRouteMapPage({
    required this.title,
    required this.subtitle,
    required this.initialCamera,
    required this.markers,
    required this.polylines,
  });

  @override
  State<_FullscreenRouteMapPage> createState() =>
      _FullscreenRouteMapPageState();
}

class _FullscreenRouteMapPageState extends State<_FullscreenRouteMapPage> {
  GoogleMapController? _controller;
  bool _mapReady = false;
  bool _mapSurfaceReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _mapSurfaceReady = true);
    });
  }

  Future<void> _zoomBy(double delta) async {
    final c = _controller;
    if (c == null) return;
    final z = await c.getZoomLevel();
    await c.animateCamera(CameraUpdate.zoomTo((z + delta).clamp(3.0, 20.0)));
  }

  Future<void> _fitBounds() async {
    final controller = _controller;
    if (controller == null || !_mapReady) return;
    final pts = _collectBoundsPoints(widget.markers, widget.polylines);
    await _fitCameraBounds(controller, pts, padding: 110);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_supportsMaps && !_mapSurfaceReady)
            const ColoredBox(
              color: Color(0xFFE8EEF5),
              child: Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
              ),
            )
          else if (_supportsMaps)
            GoogleMap(
              initialCameraPosition: widget.initialCamera,
              markers: widget.markers,
              polylines: widget.polylines,
              myLocationButtonEnabled: false,
              myLocationEnabled: false,
              zoomControlsEnabled: false,
              compassEnabled: true,
              mapToolbarEnabled: false,
              buildingsEnabled: false,
              indoorViewEnabled: false,
              trafficEnabled: false,
              tiltGesturesEnabled: false,
              padding: const EdgeInsets.only(top: 88, bottom: 16),
              onMapCreated: (c) async {
                _controller = c;
                await Future<void>.delayed(const Duration(milliseconds: 450));
                if (!mounted) return;
                _mapReady = true;
                await _fitBounds();
              },
            )
          else
            const Center(
              child: Text('Maps unavailable on this platform'),
            ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 16, 24),
                child: _MapZoomControls(
                  onZoomIn: () => _zoomBy(1),
                  onZoomOut: () => _zoomBy(-1),
                  onFitBounds: _fitBounds,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Material(
                  color: Colors.white,
                  elevation: 3,
                  shadowColor: Colors.black26,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Fit route',
                          onPressed: _fitBounds,
                          icon: const Icon(Icons.fit_screen_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveCurrentPointCard extends StatelessWidget {
  final LiveTrackingItemModel item;

  const _LiveCurrentPointCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final lat = item.currentLatitude;
    final lng = item.currentLongitude;
    final hasPoint = lat != null && lng != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Current location',
            style: GoogleFonts.outfit(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasPoint
                ? 'Live session — showing the latest point only. Full path appears after check-out.'
                : 'Waiting for the current live GPS point…',
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF94A3B8),
              height: 1.4,
            ),
          ),
          if (hasPoint) ...[
            const SizedBox(height: 12),
            GeoAddressText(latitude: lat, longitude: lng),
          ],
          if (item.lastPingAt != null) ...[
            const SizedBox(height: 8),
            Text(
              'Last update · ${Fmt.time(item.lastPingAt)}',
              style: GoogleFonts.outfit(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF059669),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TimelineCard extends StatelessWidget {
  final List<_TrailEvent> events;
  final int? focusedIndex;
  final ValueChanged<_TrailEvent> onTap;

  const _TimelineCard({
    required this.events,
    required this.focusedIndex,
    required this.onTap,
  });

  IconData _iconFor(String badge) {
    switch (badge) {
      case 'CHECKIN':
        return Icons.play_arrow_rounded;
      case 'CHECKOUT':
        return Icons.flag_rounded;
      case 'HALT':
        return Icons.pause_rounded;
      case 'TRAVEL':
        return Icons.route_rounded;
      default:
        return Icons.circle;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Status',
            style: GoogleFonts.outfit(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            events.isEmpty
                ? 'No timeline events yet'
                : '${events.length} events on this visit',
            style: GoogleFonts.outfit(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 18),
          if (events.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'Waiting for GPS trail…',
                  style: GoogleFonts.outfit(color: AppColors.grey),
                ),
              ),
            )
          else
            ...List.generate(events.length, (i) {
              final e = events[i];
              final isLast = i == events.length - 1;
              final focused = focusedIndex == e.index;
              final isSelectedTravel = focused && e.badge == 'TRAVEL';
              return InkWell(
                onTap: () => onTap(e),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: isSelectedTravel
                      ? BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF93C5FD),
                          ),
                        )
                      : null,
                  padding: isSelectedTravel
                      ? const EdgeInsets.fromLTRB(8, 8, 8, 4)
                      : const EdgeInsets.only(bottom: 4),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 58,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.capturedAt != null
                                    ? Fmt.time(e.capturedAt)
                                    : '—',
                                style: GoogleFonts.outfit(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF0F172A),
                                ),
                              ),
                              if (e.badge == 'TRAVEL' && e.endAt != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'to ${Fmt.time(e.endAt)}',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 28,
                          child: Column(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: e.color.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: focused
                                        ? e.color
                                        : e.color.withValues(alpha: 0.45),
                                    width: focused ? 2 : 1.2,
                                  ),
                                ),
                                child: Icon(
                                  _iconFor(e.badge),
                                  size: 15,
                                  color: e.color,
                                ),
                              ),
                              if (!isLast)
                                Expanded(
                                  child: Container(
                                    width: 2,
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    color: e.badge == 'CHECKIN'
                                        ? const Color(0xFF86EFAC)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: isLast ? 10 : 22,
                              top: 2,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.title,
                                  style: GoogleFonts.outfit(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF0F172A),
                                    height: 1.25,
                                  ),
                                ),
                                if (e.summaryText != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    e.summaryText!,
                                    style: GoogleFonts.outfit(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: e.color,
                                    ),
                                  ),
                                  if (isSelectedTravel) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      'Blue route shown · tap again for full route',
                                      style: GoogleFonts.outfit(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF1D4ED8),
                                      ),
                                    ),
                                  ],
                                ],
                                if (e.batteryPercent != null) ...[
                                  const SizedBox(height: 6),
                                  Builder(
                                    builder: (context) {
                                      final pct = e.batteryPercent!;
                                      final c = pct >= 50
                                          ? const Color(0xFF059669)
                                          : pct >= 20
                                              ? const Color(0xFFD97706)
                                              : const Color(0xFFDC2626);
                                      return Row(
                                        children: [
                                          Icon(
                                            Icons.battery_std_rounded,
                                            size: 15,
                                            color: c,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '$pct%',
                                            style: GoogleFonts.outfit(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: c,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                                const SizedBox(height: 6),
                                if (e.badge != 'TRAVEL') ...[
                                  if (e.address != null)
                                    Text(
                                      e.address!,
                                      softWrap: true,
                                      style: GoogleFonts.outfit(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF64748B),
                                        height: 1.4,
                                      ),
                                    )
                                  else
                                    GeoAddressText(
                                      latitude: e.latitude,
                                      longitude: e.longitude,
                                      showCoordinatesFallback: false,
                                      fallbackText: 'Resolving address…',
                                      maxLines: 8,
                                      overflow: TextOverflow.visible,
                                      style: GoogleFonts.outfit(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF64748B),
                                        height: 1.4,
                                      ),
                                    ),
                                ],
                                if (e.badge == 'CHECKIN' ||
                                    e.badge == 'CHECKOUT') ...[
                                  const SizedBox(height: 10),
                                  _PunchDetailCard(event: e),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _PunchDetailCard extends StatelessWidget {
  final _TrailEvent event;
  const _PunchDetailCard({required this.event});

  @override
  Widget build(BuildContext context) {
    final isIn = event.badge == 'CHECKIN';
    final timeLabel =
        event.capturedAt != null ? Fmt.time(event.capturedAt) : '—';
    final hasReading = event.odometerReading != null;
    final uploadId = event.odometerUploadId?.trim() ?? '';
    final hasPhoto = uploadId.isNotEmpty;
    final remarks = event.remarks?.trim() ?? '';
    final showOdometer =
        hasReading || hasPhoto || event.odometerSkipped == true;
    final showRemarks = remarks.isNotEmpty;
    if (!showOdometer && !showRemarks) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isIn ? 'User Punched In Manual' : 'User Punched Out Manual',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
              Text(
                timeLabel,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          if (showOdometer) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasReading || hasPhoto ? 'Odometer' : 'Odometer Skipped',
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: hasReading || hasPhoto
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFEA580C),
                    ),
                  ),
                ),
                Text(
                  hasReading
                      ? '${event.odometerReading} km'
                      : (hasPhoto ? 'Photo attached' : 'Not provided'),
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: hasReading || hasPhoto
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFEA580C),
                  ),
                ),
              ],
            ),
            if (hasPhoto) ...[
              const SizedBox(height: 10),
              _OdometerPhotoPreview(
                uploadId: uploadId,
                fileName: event.odometerFileName,
              ),
            ],
          ],
          if (showRemarks) ...[
            const SizedBox(height: 10),
            Text(
              'REMARKS',
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF94A3B8),
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              remarks,
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF0F172A),
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TrailEvent {
  final int index;
  final String title;
  final String badge;
  final Color color;
  final double latitude;
  final double longitude;
  final String? address;
  final String? summaryText;
  final bool insideGeofence;
  final DateTime? capturedAt;
  final DateTime? endAt;
  final Duration? interval;
  final double distanceMoved;
  final int? batteryPercent;
  final List<LatLng> segmentPoints;
  final String? remarks;
  final double? odometerReading;
  final String? odometerUploadId;
  final String? odometerFileName;
  final bool? odometerSkipped;

  const _TrailEvent({
    required this.index,
    required this.title,
    required this.badge,
    required this.color,
    required this.latitude,
    required this.longitude,
    this.address,
    this.summaryText,
    required this.insideGeofence,
    required this.capturedAt,
    this.endAt,
    required this.interval,
    required this.distanceMoved,
    this.batteryPercent,
    this.segmentPoints = const [],
    this.remarks,
    this.odometerReading,
    this.odometerUploadId,
    this.odometerFileName,
    this.odometerSkipped,
  });
}

class _OdometerPhotoPreview extends StatefulWidget {
  final String uploadId;
  final String? fileName;

  const _OdometerPhotoPreview({
    required this.uploadId,
    this.fileName,
  });

  @override
  State<_OdometerPhotoPreview> createState() => _OdometerPhotoPreviewState();
}

class _OdometerPhotoPreviewState extends State<_OdometerPhotoPreview> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _OdometerPhotoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uploadId != widget.uploadId) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
      _bytes = null;
    });
    try {
      final loader = LocationTrackingDetailPage.debugLoadUploadBytes;
      final bytes = loader != null
          ? await loader(widget.uploadId)
          : await _fetchUploadBytes(widget.uploadId);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _loading = false;
        _failed = bytes == null || bytes.isEmpty;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<Uint8List?> _fetchUploadBytes(String uploadId) async {
    final response = await DioClient.instance.get<List<int>>(
      '/uploads/$uploadId',
      queryParameters: const {'view': '1'},
      options: Options(
        responseType: ResponseType.bytes,
        headers: const {'Accept': 'image/*,*/*'},
      ),
    );
    final raw = response.data;
    if (raw == null || raw.isEmpty) return null;
    return Uint8List.fromList(raw);
  }

  void _openPreview() {
    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            InteractiveViewer(
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = AppConfig.uploadViewUrl(widget.uploadId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ODOMETER PHOTO',
          style: GoogleFonts.outfit(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF94A3B8),
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: _failed || _loading ? null : _openPreview,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: double.infinity,
              height: 148,
              color: const Color(0xFFF8FAFC),
              alignment: Alignment.center,
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _failed || _bytes == null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'Odometer photo unavailable',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        )
                      : Image.memory(
                          _bytes!,
                          width: double.infinity,
                          height: 148,
                          fit: BoxFit.cover,
                          semanticLabel: widget.fileName ?? url,
                        ),
            ),
          ),
        ),
      ],
    );
  }
}
