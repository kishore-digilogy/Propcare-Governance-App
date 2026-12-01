import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../activities/data/datasources/activities_remote_datasource.dart';
import '../../../attendance/data/datasources/attendance_remote_datasource.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/map_efficiency.dart';
import '../../core/widgets/geo_address_text.dart';
import '../../core/widgets/tracking_map_markers.dart';
import '../../data/models/live_tracking_item_model.dart';

bool get _supportsMaps =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Detail for a tracking session: metrics grid, route polyline map, timeline.
class LocationTrackingDetailPage extends StatefulWidget {
  final LiveTrackingItemModel item;

  const LocationTrackingDetailPage({super.key, required this.item});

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

  BitmapDescriptor? _iconStart;
  BitmapDescriptor? _iconStop;
  BitmapDescriptor? _iconHalt;
  BitmapDescriptor? _iconLive;

  LiveTrackingItemModel get item => widget.item;

  @override
  void initState() {
    super.initState();
    _loadTrail();
    _loadMarkerIcons();
  }

  Future<void> _loadMarkerIcons() async {
    final start = await TrackingMapMarkers.start();
    final stop = await TrackingMapMarkers.stop();
    final halt = await TrackingMapMarkers.halt();
    final live = item.isLive
        ? await TrackingMapMarkers.liveTravel(name: item.userName)
        : null;
    if (!mounted) return;
    setState(() {
      _iconStart = start;
      _iconStop = stop;
      _iconHalt = halt;
      _iconLive = live;
    });
  }

  Future<void> _loadTrail() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Map<String, dynamic> full;
      if (item.isDailyDuty) {
        final date = item.day ??
            item.visitDate ??
            item.scheduledDate ??
            item.checkInAt?.toIso8601String().split('T').first;
        final payload = await AttendanceRemoteDataSourceImpl().getMineTrail(
          date: date,
        );
        full = _resolveDailyTrail(payload);
      } else {
        full = await ActivitiesRemoteDataSourceImpl()
            .getLocationTrailFull(item.activityId);
      }

      final raw = full['trailItems'] ?? full['items'];
      final events = (raw is List)
          ? raw
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .where((m) {
                // Keep GPS ping rows; drop nested session cards if present.
                return m.containsKey('latitude') ||
                    m.containsKey('lat') ||
                    m.containsKey('capturedAt');
              })
              .toList()
          : <Map<String, dynamic>>[];
      events.sort((a, b) {
        final ta = a['capturedAt'] ?? a['createdAt'] ?? '';
        final tb = b['capturedAt'] ?? b['createdAt'] ?? '';
        return ta.toString().compareTo(tb.toString());
      });
      if (!mounted) return;
      setState(() {
        _trail = full;
        _events = events;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  /// Prefer matching session by id; fall back to first session / payload.
  Map<String, dynamic> _resolveDailyTrail(Map<String, dynamic> payload) {
    if (payload['trailItems'] is List) {
      if (payload['session'] is Map) {
        final session = Map<String, dynamic>.from(payload['session'] as Map);
        session['trailItems'] = payload['trailItems'];
        return session;
      }
      return payload;
    }

    final items = payload['items'];
    if (items is List) {
      Map<String, dynamic>? match;
      for (final row in items.whereType<Map>()) {
        final map = Map<String, dynamic>.from(row);
        final sid = map['sessionId']?.toString() ?? '';
        final uid = map['userId']?.toString() ?? '';
        if ((item.sessionId.isNotEmpty && sid == item.sessionId) ||
            (item.userId.isNotEmpty &&
                uid == item.userId &&
                match == null)) {
          match = map;
          if (item.sessionId.isNotEmpty && sid == item.sessionId) break;
        }
      }
      if (match != null) {
        final nested = match['items'];
        if (nested is List) {
          return <String, dynamic>{...match, 'trailItems': nested};
        }
        return match;
      }
    }

    if (payload['session'] is Map) {
      return Map<String, dynamic>.from(payload['session'] as Map);
    }
    return payload;
  }

  List<LatLng> get _routePoints {
    // Prefer explicit route / roads polyline if API provides it.
    final route = _trail?['route'] ?? _trail?['roads'] ?? _trail?['polyline'];
    if (route is List) {
      final pts = <LatLng>[];
      for (final p in route) {
        if (p is! Map) continue;
        final lat = (p['latitude'] as num?)?.toDouble() ??
            (p['lat'] as num?)?.toDouble();
        final lng = (p['longitude'] as num?)?.toDouble() ??
            (p['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) pts.add(LatLng(lat, lng));
      }
      if (pts.length >= 2) return pts;
    }

    final pts = <LatLng>[];
    for (final e in _events) {
      final lat = (e['latitude'] as num?)?.toDouble();
      final lng = (e['longitude'] as num?)?.toDouble();
      if (lat != null && lng != null) pts.add(LatLng(lat, lng));
    }
    if (pts.isEmpty &&
        item.lastLatitude != null &&
        item.lastLongitude != null) {
      pts.add(LatLng(item.lastLatitude!, item.lastLongitude!));
    }
    return pts;
  }

  List<_TrailEvent> get _classifiedEvents {
    final out = <_TrailEvent>[];
    for (var i = 0; i < _events.length; i++) {
      final item = _events[i];
      final prev = i > 0 ? _events[i - 1] : null;
      final lat = (item['latitude'] as num?)?.toDouble() ?? 0;
      final lng = (item['longitude'] as num?)?.toDouble() ?? 0;
      final source = (item['source']?.toString() ?? 'PING').toUpperCase();
      final inside = item['insideGeofence'] == true;
      final capturedAtStr =
          item['capturedAt']?.toString() ?? item['createdAt']?.toString() ?? '';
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

      // Source drives the label: PING=halt, CHECKOUT/AUTO_CHECKOUT=punch out.
      String title = 'Travel';
      String badge = 'TRAVEL';
      Color color = const Color(0xFF2563EB);
      if (source == 'CHECKIN' || source == 'AUTO_CHECKIN') {
        title = 'Punch In';
        badge = 'CHECKIN';
        color = const Color(0xFF16A34A);
      } else if (source.contains('CHECKOUT')) {
        title = source == 'AUTO_CHECKOUT' ? 'Auto Punch Out' : 'Punch Out';
        badge = 'CHECKOUT';
        color = const Color(0xFFDC2626);
      } else if (source == 'PING' || source == 'HALT') {
        title = 'Halt';
        badge = 'HALT';
        color = const Color(0xFFF97316);
      } else if (dist < 20) {
        title = 'Halt';
        badge = 'HALT';
        color = const Color(0xFFF97316);
      }

      final address = (item['address'] ??
              item['formattedAddress'] ??
              item['placeName'] ??
              item['locationName'])
          ?.toString()
          .trim();

      int? battery;
      final rawBattery = item['batteryPercent'];
      if (rawBattery is num) {
        battery = rawBattery.toInt().clamp(0, 100);
      } else if (rawBattery != null) {
        battery = int.tryParse(rawBattery.toString())?.clamp(0, 100);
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
        ),
      );
    }
    return out;
  }

  /// Timeline + markers: check-in / halt / out only (travel is polyline).
  List<_TrailEvent> get _keyEvents {
    return _classifiedEvents
        .where((e) =>
            e.badge == 'CHECKIN' ||
            e.badge == 'HALT' ||
            e.badge == 'CHECKOUT')
        .toList();
  }

  void _focusEvent(_TrailEvent e) {
    setState(() => _focusedIndex = e.index);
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
          subtitle: item.siteName,
          initialCamera: _initialCamera,
          markers: _markers(),
          polylines: _polylines(),
        ),
      ),
    );
  }

  Set<Marker> _markers() {
    // Start / Halt(PING) / Punch-out(CHECKOUT). Live travel marker when on duty.
    final markers = <Marker>{};
    final events = _keyEvents;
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
            snippet: e.address ??
                (e.capturedAt != null ? Fmt.time(e.capturedAt) : null),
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
      if (item.lastLatitude != null && item.lastLongitude != null) {
        livePos = LatLng(item.lastLatitude!, item.lastLongitude!);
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

    return markers;
  }

  Set<Polyline> _polylines() {
    // Client GPS trail only — no Directions / Roads API spend.
    final pts = MapEfficiency.downsampleLatLng(_routePoints);
    if (pts.length < 2) return {};
    return {
      Polyline(
        polylineId: const PolylineId('route'),
        points: pts,
        color: const Color(0xFFEA580C),
        width: 4,
        geodesic: true,
        jointType: JointType.round,
        endCap: Cap.roundCap,
        startCap: Cap.roundCap,
      ),
    };
  }

  CameraPosition get _initialCamera {
    final pts = _routePoints;
    if (pts.isNotEmpty) {
      return CameraPosition(target: pts.last, zoom: 14.5);
    }
    if (item.siteLatitude != null && item.siteLongitude != null) {
      return CameraPosition(
        target: LatLng(item.siteLatitude!, item.siteLongitude!),
        zoom: 14,
      );
    }
    return const CameraPosition(target: LatLng(13.0827, 80.2707), zoom: 12);
  }

  String get _checkInLabel => Fmt.time(item.checkInAt);
  String get _lastPingLabel => Fmt.time(item.lastPingAt ?? item.checkInAt);
  String get _distanceLabel {
    final d = item.lastDistanceMeters;
    if (d == null) return '—';
    return Fmt.distance(d);
  }

  String get _geofenceLabel {
    if (item.lastInsideGeofence == null) return '—';
    return item.lastInsideGeofence! ? 'Inside' : 'Outside';
  }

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
              '${item.userRole.isNotEmpty ? item.userRole : item.role} · ${item.siteName}',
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
                        lastPing: _lastPingLabel,
                        pings: '${item.pingCount}',
                        distance: _distanceLabel,
                        geofence: _geofenceLabel,
                        visit: item.title,
                        status: _statusLabel,
                      ),
                      const SizedBox(height: 12),
                      _MapCard(
                        supportsMaps: _supportsMaps,
                        initialCamera: _initialCamera,
                        markers: _markers(),
                        polylines: _polylines(),
                        liveLabel: item.isLive
                            ? 'Live · ${item.userName}'
                            : 'Route · ${item.siteName}',
                        onMapCreated: (c) => _mapController = c,
                        onFullscreen: _openFullscreenMap,
                        pointCount: _routePoints.length,
                      ),
                      const SizedBox(height: 12),
                      _TimelineCard(
                        events: _keyEvents,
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
  final String lastPing;
  final String pings;
  final String distance;
  final String geofence;
  final String visit;
  final String status;

  const _MetricsGrid({
    required this.checkIn,
    required this.lastPing,
    required this.pings,
    required this.distance,
    required this.geofence,
    required this.visit,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final cells = [
      ('CHECK-IN', checkIn),
      ('LAST PING', lastPing),
      ('PINGS', pings),
      ('DISTANCE TO SITE', distance),
      ('GEOFENCE', geofence),
      ('VISIT', visit),
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _MetricCell(label: cells[0].$1, value: cells[0].$2)),
              const SizedBox(width: 8),
              Expanded(child: _MetricCell(label: cells[1].$1, value: cells[1].$2)),
              const SizedBox(width: 8),
              Expanded(child: _MetricCell(label: cells[2].$1, value: cells[2].$2)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _MetricCell(label: cells[3].$1, value: cells[3].$2)),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricCell(
                  label: cells[4].$1,
                  value: cells[4].$2,
                  valueColor: cells[4].$2 == 'Outside'
                      ? const Color(0xFFDC2626)
                      : cells[4].$2 == 'Inside'
                          ? const Color(0xFF059669)
                          : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _MetricCell(label: cells[5].$1, value: cells[5].$2)),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Status · $status',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _MetricCell({
    required this.label,
    required this.value,
    this.valueColor,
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
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: AppColors.grey,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: valueColor ?? AppColors.secondary,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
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

  const _MapCard({
    required this.supportsMaps,
    required this.initialCamera,
    required this.markers,
    required this.polylines,
    required this.liveLabel,
    required this.onMapCreated,
    required this.onFullscreen,
    required this.pointCount,
  });

  @override
  State<_MapCard> createState() => _MapCardState();
}

class _MapCardState extends State<_MapCard> {
  GoogleMapController? _localController;
  bool _mapSurfaceReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _mapSurfaceReady = true);
    });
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
                          onMapCreated: (c) {
                            _localController = c;
                            widget.onMapCreated(c);
                          },
                        ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: _MapZoomControls(
                          onZoomIn: () => _zoomBy(1),
                          onZoomOut: () => _zoomBy(-1),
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
                    widget.pointCount >= 2
                        ? '${widget.pointCount} GPS points · tracking polyline'
                        : widget.pointCount == 1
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

  const _MapZoomControls({
    required this.onZoomIn,
    required this.onZoomOut,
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
          InkWell(
            onTap: onZoomIn,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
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

    final pts = <LatLng>[
      ...widget.markers.map((m) => m.position),
      for (final line in widget.polylines) ...line.points,
    ];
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
          110,
        ),
      );
    } catch (_) {
      try {
        final mid = LatLng(
          (minLat + maxLat) / 2,
          (minLng + maxLng) / 2,
        );
        await controller.animateCamera(CameraUpdate.newLatLngZoom(mid, 14));
      } catch (_) {}
    }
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
              return InkWell(
                onTap: () => onTap(e),
                borderRadius: BorderRadius.circular(12),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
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
                                if (!e.insideGeofence) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Outside fence',
                                    style: GoogleFonts.outfit(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFFDC2626),
                                    ),
                                  ),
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

class _TrailEvent {
  final int index;
  final String title;
  final String badge;
  final Color color;
  final double latitude;
  final double longitude;
  final String? address;
  final bool insideGeofence;
  final DateTime? capturedAt;
  final Duration? interval;
  final double distanceMoved;
  final int? batteryPercent;

  const _TrailEvent({
    required this.index,
    required this.title,
    required this.badge,
    required this.color,
    required this.latitude,
    required this.longitude,
    this.address,
    required this.insideGeofence,
    required this.capturedAt,
    required this.interval,
    required this.distanceMoved,
    this.batteryPercent,
  });
}
