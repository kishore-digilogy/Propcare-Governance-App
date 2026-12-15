import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../data/models/place.dart';
import '../../data/models/tracking.dart';
import '../../services/geo_address_service.dart';
import '../../services/roads_route_service.dart';
import '../theme/tracking_colors.dart';
import '../utils/formatters.dart';
import '../utils/geo.dart';
import '../utils/map_efficiency.dart';

/// Google Maps is only available on Android and iOS. Desktop and widget tests
/// fall back to the hand-painted [RadarMap] in `maps.dart`.
bool get supportsGoogleMaps =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// A real Google Map that plots the office, assigned sites, the live fix and
/// the stored breadcrumb trail as a route polyline.
class GoogleRouteMap extends StatefulWidget {
  const GoogleRouteMap({
    super.key,
    required this.office,
    this.sites = const [],
    this.route = const [],
    this.stationaryEvents = const [],
    this.liveOfficers = const [],
    this.focusPosition,
    this.current,
    this.accuracy = 0,
    this.activeSiteId,
    this.height = 360,
    this.showTag = true,
    this.radius = 24,
    this.siteOnly = false,
    this.officeOnly = false,
    this.showGeofenceCircles = true,
    this.preferAddressForCurrent = false,
    this.showLayerControls = true,
    this.simplifiedLabels = false,
  });

  final OfficeConfig office;
  final List<Site> sites;
  final List<GeoPoint> route;
  final List<StationaryEvent> stationaryEvents;
  final List<Map<String, dynamic>> liveOfficers;
  final LatLng? focusPosition;
  final GeoPoint? current;
  final double accuracy;
  final String? activeSiteId;
  final double height;
  final bool showTag;
  final double radius;
  final bool siteOnly;
  final bool officeOnly;

  /// When false, skips office/site/accuracy radius rings (used on attendance map).
  final bool showGeofenceCircles;

  /// When true, marker snippet prefers a reverse-geocoded address over lat/lng.
  final bool preferAddressForCurrent;

  /// Terrain / fullscreen buttons (top-right). Disable on attendance map.
  final bool showLayerControls;

  /// Hide minor street names; keep highways + key landmarks (school, gov, transit).
  final bool simplifiedLabels;

  @override
  State<GoogleRouteMap> createState() => _GoogleRouteMapState();
}

class _GoogleRouteMapState extends State<GoogleRouteMap> {
  GoogleMapController? _controller;
  bool _expandedHeight = false;
  late MapType _mapType;
  bool _currentInfoShown = false;
  BitmapDescriptor? _youAreHereIcon;
  String? _resolvedCurrentAddress;
  int _addressResolveAttempts = 0;
  Offset? _youAreHereBubblePos;
  bool _bubbleVisible = false;
  /// Native GoogleMap is created after first frame (one map load when needed).
  bool _mapSurfaceReady = false;
  DateTime? _lastBubbleSync;
  final GlobalKey _mapStackKey = GlobalKey();
  final GlobalKey _bubbleKey = GlobalKey();
  Size _mapSize = Size.zero;
  double _bubbleWidth = 200;
  double _bubbleHeight = 72;
  List<LatLng>? _snappedRoute;
  bool _snapping = false;

  static const String _youAreHereAsset = 'assets/icons/you_are_here.png';
  static const double _bubbleMaxWidth = 220;
  static const double _bubbleMinWidth = 140;
  /// Custom marker is 56 logical px tall, anchored at bottom-center.
  static const double _markerVisualHeight = 56;
  static const double _bubbleGapAboveMarker = 6;

  String _coordLabel(GeoPoint cur) {
    final coords =
        '${cur.latitude.toStringAsFixed(5)}, ${cur.longitude.toStringAsFixed(5)}';
    if (widget.accuracy > 0) {
      return '$coords · ±${widget.accuracy.round()} m';
    }
    return coords;
  }

  String _currentLocationLabel() {
    final cur = widget.current;
    if (cur == null) return '';

    if (widget.preferAddressForCurrent) {
      final address = _resolvedCurrentAddress?.trim();
      if (address != null &&
          address.isNotEmpty &&
          !GeoAddressService.looksLikeCoordinates(address)) {
        return address;
      }
      // Always show address (or locating) — never bare lat/lng in this bubble.
      return 'Locating address…';
    }

    return _coordLabel(cur);
  }

  Future<void> _loadYouAreHereIcon() async {
    if (!widget.preferAddressForCurrent || _youAreHereIcon != null) return;
    try {
      // Decode & resize so Android/iOS get a crisp custom marker bitmap.
      final data = await rootBundle.load(_youAreHereAsset);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 140,
        targetHeight: 140,
      );
      final frame = await codec.getNextFrame();
      final bytes = await frame.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      frame.image.dispose();
      if (bytes == null) return;

      final icon = BitmapDescriptor.bytes(
        bytes.buffer.asUint8List(),
        width: 56,
        height: 56,
      );
      if (mounted) setState(() => _youAreHereIcon = icon);
    } catch (e) {
      debugPrint('Failed to load you-are-here marker: $e');
      if (!mounted) return;
      try {
        final fallback = await BitmapDescriptor.asset(
          createLocalImageConfiguration(context),
          _youAreHereAsset,
          width: 56,
          height: 56,
        );
        if (mounted) setState(() => _youAreHereIcon = fallback);
      } catch (e2) {
        debugPrint('Fallback marker load failed: $e2');
      }
    }
  }

  Future<void> _resolveCurrentAddress() async {
    final cur = widget.current;
    if (!widget.preferAddressForCurrent || cur == null) return;

    // Live GPS: reverse-geocode only — never reuse static office/site labels.
    final cached = GeoAddressService.instance.getCached(
      cur.latitude,
      cur.longitude,
      skipKnownPlaces: true,
    );
    if (cached != null &&
        cached.trim().isNotEmpty &&
        !GeoAddressService.looksLikeCoordinates(cached)) {
      if (_resolvedCurrentAddress != cached) {
        setState(() => _resolvedCurrentAddress = cached.trim());
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _measureBubbleSize();
          _updateYouAreHereBubblePosition();
        });
      }
      return;
    }

    final resolveFor = cur;
    final resolved = await GeoAddressService.instance.resolve(
      resolveFor.latitude,
      resolveFor.longitude,
      liveGps: true,
    );
    if (!mounted) return;
    // Ignore stale responses if the marker moved while geocoding.
    final latest = widget.current;
    if (latest == null) return;
    if (distanceBetween(resolveFor, latest) > 80) {
      // Position moved a lot — resolve again for the latest fix.
      unawaited(_resolveCurrentAddress());
      return;
    }
    final label = (resolved != null &&
            resolved.trim().isNotEmpty &&
            !GeoAddressService.looksLikeCoordinates(resolved))
        ? resolved.trim()
        : null;
    if (label != null && _resolvedCurrentAddress != label) {
      setState(() => _resolvedCurrentAddress = label);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureBubbleSize();
        _updateYouAreHereBubblePosition();
      });
      return;
    }
    // Retry shortly if geocoder hasn't returned a street address yet.
    if (label == null && _addressResolveAttempts < 6) {
      _addressResolveAttempts++;
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        if (_resolvedCurrentAddress == null ||
            GeoAddressService.looksLikeCoordinates(_resolvedCurrentAddress)) {
          unawaited(_resolveCurrentAddress());
        }
      });
    }
  }

  void _measureBubbleSize() {
    final box = _bubbleKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final size = box.size;
    if ((size.width - _bubbleWidth).abs() > 1 ||
        (size.height - _bubbleHeight).abs() > 1) {
      _bubbleWidth = size.width.clamp(_bubbleMinWidth, _bubbleMaxWidth);
      _bubbleHeight = size.height;
    }
  }

  void _captureMapSize(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if ((size.width - _mapSize.width).abs() > 0.5 ||
        (size.height - _mapSize.height).abs() > 0.5) {
      _mapSize = size;
    }
  }

  /// Converts plugin screen coords → logical px inside the map stack.
  Offset _markerLogicalPoint(ScreenCoordinate screen, Size mapSize) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    var dx = screen.x.toDouble();
    var dy = screen.y.toDouble();
    // Physical pixels are typically larger than the logical map size.
    final looksPhysical =
        dx > mapSize.width * 1.2 || dy > mapSize.height * 1.2;
    if (looksPhysical && dpr > 0) {
      dx /= dpr;
      dy /= dpr;
    }
    return Offset(dx, dy);
  }

  Future<void> _updateYouAreHereBubblePosition() async {
    if (!widget.preferAddressForCurrent ||
        widget.current == null ||
        _controller == null ||
        !mounted) {
      return;
    }
    try {
      final screen = await _controller!.getScreenCoordinate(
        _latLng(widget.current!),
      );
      if (!mounted || !context.mounted) return;

      final stackBox =
          _mapStackKey.currentContext?.findRenderObject() as RenderBox?;
      final mapSize = (stackBox != null && stackBox.hasSize)
          ? stackBox.size
          : (_mapSize != Size.zero
              ? _mapSize
              : Size(
                  MediaQuery.sizeOf(context).width,
                  _expandedHeight
                      ? (widget.height + 220).clamp(480.0, 720.0)
                      : widget.height,
                ));

      _measureBubbleSize();

      final marker = _markerLogicalPoint(screen, mapSize);
      // Marker anchor is bottom-center; tip sits at (dx, dy).
      final tipX = marker.dx;
      final tipY = marker.dy;

      final bubbleW = _bubbleWidth.clamp(_bubbleMinWidth, _bubbleMaxWidth);
      final bubbleH = _bubbleHeight > 0 ? _bubbleHeight : 72.0;

      // Center bubble on marker, then clamp inside the map so it never clips.
      var left = tipX - (bubbleW / 2);
      var top = tipY - _markerVisualHeight - bubbleH - _bubbleGapAboveMarker;
      const pad = 8.0;
      left = left.clamp(pad, math.max(pad, mapSize.width - bubbleW - pad));
      top = top.clamp(pad, math.max(pad, mapSize.height - bubbleH - pad));

      final visible = tipX > pad &&
          tipX < mapSize.width - pad &&
          tipY > pad &&
          tipY < mapSize.height - pad;

      if (!mounted) return;
      setState(() {
        _youAreHereBubblePos = Offset(left, top);
        _bubbleVisible = visible;
      });
    } catch (_) {
      // Map may not be ready yet.
    }
  }

  void _showCurrentMarker() {
    // Custom Poppins bubble replaces native InfoWindow for attendance maps.
    if (widget.preferAddressForCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateYouAreHereBubblePosition();
      });
      return;
    }
    if (!widget.officeOnly || widget.current == null || _currentInfoShown) {
      return;
    }
    _currentInfoShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (!mounted) return;
        _controller?.showMarkerInfoWindow(const MarkerId('current'));
      });
    });
  }

  void _cycleMapType() {
    setState(() {
      switch (_mapType) {
        case MapType.normal:
          _mapType = MapType.terrain;
          break;
        case MapType.terrain:
          _mapType = MapType.hybrid;
          break;
        default:
          _mapType = MapType.normal;
          break;
      }
    });
  }

  void _syncBubbleThrottled() {
    if (!widget.preferAddressForCurrent) return;
    final now = DateTime.now();
    final last = _lastBubbleSync;
    if (last != null && now.difference(last).inMilliseconds < 80) return;
    _lastBubbleSync = now;
    _updateYouAreHereBubblePosition();
  }

  LatLng _latLng(GeoPoint point) => LatLng(point.latitude, point.longitude);

  List<GeoPoint> get _boundsPoints {
    if (widget.officeOnly) {
      return [widget.office.point, if (widget.current != null) widget.current!];
    }
    final points = <GeoPoint>[
      widget.office.point,
      if (widget.current != null) widget.current!,
      ...widget.route,
      ...widget.stationaryEvents.map((e) => e.point),
    ];
    if (widget.liveOfficers.isNotEmpty) {
      for (final it in widget.liveOfficers) {
        final lat = (it['lastLatitude'] as num?)?.toDouble();
        final lng = (it['lastLongitude'] as num?)?.toDouble();
        if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
          points.add(GeoPoint(lat, lng));
        }
        final sLat = (it['siteLatitude'] as num?)?.toDouble();
        final sLng = (it['siteLongitude'] as num?)?.toDouble();
        if (sLat != null && sLng != null && sLat != 0.0 && sLng != 0.0) {
          points.add(GeoPoint(sLat, sLng));
        }
      }
    }
    // Before a session starts, include the sites so the map is useful.
    if (widget.route.length < 2 && widget.liveOfficers.isEmpty) {
      points.addAll(widget.sites.map((site) => site.point));
    }
    return points;
  }

  void _fitBounds() {
    final controller = _controller;
    if (controller == null) return;

    if (widget.officeOnly) {
      final officePoint = widget.office.point;
      final cur = widget.current;
      if (cur != null) {
        final dist = distanceBetween(officePoint, cur);
        // Keep both pins in frame when the employee is close to the office.
        if (dist > 25 && dist <= 1500) {
          final minLat = math.min(officePoint.latitude, cur.latitude);
          final maxLat = math.max(officePoint.latitude, cur.latitude);
          final minLng = math.min(officePoint.longitude, cur.longitude);
          final maxLng = math.max(officePoint.longitude, cur.longitude);
          controller.animateCamera(
            CameraUpdate.newLatLngBounds(
              LatLngBounds(
                southwest: LatLng(minLat, minLng),
                northeast: LatLng(maxLat, maxLng),
              ),
              64,
            ),
          );
          return;
        }
        // Follow the employee's actual fix, not the office pin.
        controller.animateCamera(CameraUpdate.newLatLngZoom(_latLng(cur), 17));
        return;
      }
      controller.animateCamera(
        CameraUpdate.newLatLngZoom(_latLng(officePoint), 16),
      );
      return;
    }

    if (widget.siteOnly && widget.sites.isNotEmpty) {
      final sitePoint = widget.sites.first.point;
      final cur = widget.current;
      if (cur != null) {
        final dist = distanceBetween(sitePoint, cur);
        if (dist <= 1500) {
          final minLat = math.min(sitePoint.latitude, cur.latitude);
          final maxLat = math.max(sitePoint.latitude, cur.latitude);
          final minLng = math.min(sitePoint.longitude, cur.longitude);
          final maxLng = math.max(sitePoint.longitude, cur.longitude);
          controller.animateCamera(
            CameraUpdate.newLatLngBounds(
              LatLngBounds(
                southwest: LatLng(minLat, minLng),
                northeast: LatLng(maxLat, maxLng),
              ),
              64,
            ),
          );
          return;
        }
      }
      controller.animateCamera(
        CameraUpdate.newLatLngZoom(_latLng(sitePoint), 16),
      );
      return;
    }

    final points = _boundsPoints;
    if (points.isEmpty) return;

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    // A single point or a stationary fix cannot form a valid bounds rectangle.
    if ((maxLat - minLat).abs() < 0.00005 &&
        (maxLng - minLng).abs() < 0.00005) {
      controller.animateCamera(
        CameraUpdate.newLatLngZoom(_latLng(points.first), 16),
      );
      return;
    }

    controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        48,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Attendance / single-pin maps start on roadmap; field maps keep terrain.
    _mapType = (widget.officeOnly || widget.preferAddressForCurrent)
        ? MapType.normal
        : MapType.terrain;
    _preResolveAddresses();
    unawaited(_snapRouteIfNeeded());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Defer native map creation one frame so off-screen / transitioning
      // routes don't pay a map load before the UI settles.
      setState(() => _mapSurfaceReady = true);
      _loadYouAreHereIcon();
      _resolveCurrentAddress();
      _updateYouAreHereBubblePosition();
    });
  }

  void _preResolveAddresses() {
    for (final stop in widget.stationaryEvents) {
      GeoAddressService.instance.resolve(stop.latitude, stop.longitude).then((
        _,
      ) {
        if (mounted) setState(() {});
      });
    }
    if (widget.route.isNotEmpty) {
      GeoAddressService.instance
          .resolve(widget.route.first.latitude, widget.route.first.longitude)
          .then((_) {
            if (mounted) setState(() {});
          });
      GeoAddressService.instance
          .resolve(widget.route.last.latitude, widget.route.last.longitude)
          .then((_) {
            if (mounted) setState(() {});
          });
    }
  }

  Set<Marker> _markers() {
    if (widget.officeOnly) {
      // Attendance-style maps only need the live pin (no office marker).
      if (widget.preferAddressForCurrent) {
        return {
          if (widget.current != null)
            Marker(
              markerId: const MarkerId('current'),
              position: _latLng(widget.current!),
              icon: _youAreHereIcon ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueAzure,
                  ),
              // Native InfoWindow fonts can't be customized; Flutter bubble is used instead.
              infoWindow: InfoWindow.noText,
              anchor: const Offset(0.5, 1.0),
            ),
        };
      }
      return {
        Marker(
          markerId: const MarkerId('office'),
          position: _latLng(widget.office.point),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueOrange,
          ),
          infoWindow: InfoWindow(
            title: 'Office',
            snippet: '${widget.office.radiusMeters.round()} m radius',
          ),
        ),
        if (widget.current != null)
          Marker(
            markerId: const MarkerId('current'),
            position: _latLng(widget.current!),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueAzure,
            ),
            infoWindow: InfoWindow(
              title: 'You are here',
              snippet: _currentLocationLabel(),
            ),
          ),
      };
    }

    if (widget.siteOnly) {
      final targetSite = widget.sites.isNotEmpty ? widget.sites.first : null;
      return {
        if (targetSite != null)
          Marker(
            markerId: MarkerId('site-${targetSite.id}'),
            position: _latLng(targetSite.point),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              targetSite.id == widget.activeSiteId
                  ? BitmapDescriptor.hueViolet
                  : BitmapDescriptor.hueGreen,
            ),
            infoWindow: InfoWindow(
              title: targetSite.name,
              snippet: '${targetSite.code} · ${targetSite.address}',
            ),
          ),
        if (widget.current != null)
          Marker(
            markerId: const MarkerId('current'),
            position: _latLng(widget.current!),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueAzure,
            ),
            infoWindow: InfoWindow(
              title: 'Your Location',
              snippet: GeoAddressService.instance.getCached(
                widget.current!.latitude,
                widget.current!.longitude,
              ),
            ),
          ),
      };
    }

    return {
      Marker(
        markerId: const MarkerId('office'),
        position: _latLng(widget.office.point),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: InfoWindow(
          title: widget.office.name,
          snippet: 'Office · ${widget.office.radiusMeters.round()} m radius',
        ),
      ),
      for (final site in widget.sites)
        Marker(
          markerId: MarkerId('site-${site.id}'),
          position: _latLng(site.point),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            site.id == widget.activeSiteId
                ? BitmapDescriptor.hueViolet
                : BitmapDescriptor.hueGreen,
          ),
          infoWindow: InfoWindow(
            title: site.name,
            snippet: '${site.code} · ${site.address}',
          ),
        ),
      for (var i = 0; i < widget.stationaryEvents.length; i++) ...[
        Marker(
          markerId: MarkerId('stationary-${widget.stationaryEvents[i].id}'),
          position: LatLng(
            widget.stationaryEvents[i].latitude,
            widget.stationaryEvents[i].longitude,
          ),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueYellow,
          ),
          infoWindow: InfoWindow(
            title:
                'Hold #${i + 1} (${Fmt.duration(widget.stationaryEvents[i].duration)})',
            snippet:
                GeoAddressService.instance.getCached(
                  widget.stationaryEvents[i].latitude,
                  widget.stationaryEvents[i].longitude,
                ) ??
                'Hold at ${Fmt.time(widget.stationaryEvents[i].startAt)}',
          ),
        ),
      ],
      if (widget.route.length >= 2) ...[
        Marker(
          markerId: const MarkerId('route-start-checkin'),
          position: _latLng(widget.route.first),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueGreen,
          ),
          infoWindow: InfoWindow(
            title: 'Office Check-in',
            snippet:
                GeoAddressService.instance.getCached(
                  widget.route.first.latitude,
                  widget.route.first.longitude,
                ) ??
                'Session started here',
          ),
        ),
        Marker(
          markerId: const MarkerId('route-end-checkout'),
          position: _latLng(widget.route.last),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: InfoWindow(
            title: 'Check-out / Latest',
            snippet:
                GeoAddressService.instance.getCached(
                  widget.route.last.latitude,
                  widget.route.last.longitude,
                ) ??
                'Session ended here',
          ),
        ),
      ],
      if (widget.liveOfficers.isNotEmpty) ...[
        for (final item in widget.liveOfficers) ...[
          if ((item['lastLatitude'] as num?) != null && (item['lastLongitude'] as num?) != null)
            Marker(
              markerId: MarkerId('officer-${item['activityId'] ?? item['userId'] ?? item['userName']}'),
              position: LatLng(
                (item['lastLatitude'] as num).toDouble(),
                (item['lastLongitude'] as num).toDouble(),
              ),
              icon: BitmapDescriptor.defaultMarkerWithHue(
                item['trackingActive'] == true
                    ? BitmapDescriptor.hueGreen
                    : BitmapDescriptor.hueAzure,
              ),
              infoWindow: InfoWindow(
                title: '${item['userName'] ?? 'Officer'} (${item['userRole'] ?? item['role'] ?? item['title'] ?? 'Staff'})',
                snippet: '${item['siteName'] ?? ''} · ${item['trackingActive'] == true ? 'Active On Duty' : 'Checked Out'}${item['lastInsideGeofence'] == true ? ' · In Site' : ' · Outside'}',
              ),
            ),
          if ((item['siteLatitude'] as num?) != null && (item['siteLongitude'] as num?) != null)
            Marker(
              markerId: MarkerId('site-${item['siteId'] ?? item['siteName'] ?? UniqueKey().toString()}'),
              position: LatLng(
                (item['siteLatitude'] as num).toDouble(),
                (item['siteLongitude'] as num).toDouble(),
              ),
              icon: BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueViolet,
              ),
              infoWindow: InfoWindow(
                title: '${item['siteName'] ?? 'Site'}',
                snippet: '${item['siteCode'] ?? ''} · Geofence: ${item['geoRadiusMeters'] ?? 150}m',
              ),
            ),
        ],
      ],
      if (widget.current != null)
        Marker(
          markerId: const MarkerId('current'),
          position: _latLng(widget.current!),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueAzure,
          ),
          infoWindow: InfoWindow(
            title: 'You are here',
            snippet: GeoAddressService.instance.getCached(
              widget.current!.latitude,
              widget.current!.longitude,
            ),
          ),
        ),
    };
  }

  Future<void> _snapRouteIfNeeded() async {
    if (widget.siteOnly || widget.officeOnly) return;
    if (widget.route.length < 2 || _snapping) return;
    _snapping = true;
    try {
      final raw = widget.route.map(_latLng).toList(growable: false);
      final snapped = await RoadsRouteService.instance.snapRoute(raw);
      if (!mounted) return;
      setState(() => _snappedRoute = snapped);
    } finally {
      _snapping = false;
    }
  }

  Set<Polyline> _polylines() {
    if (widget.siteOnly || widget.officeOnly) return {};
    final snapped = _snappedRoute;
    final points = (snapped != null && snapped.length >= 2)
        ? (snapped.length > 400
            ? MapEfficiency.downsampleLatLng(snapped, maxPoints: 400)
            : snapped)
        : MapEfficiency.downsampleLatLng(
            widget.route.map(_latLng).toList(growable: false),
          );
    if (points.length < 2) return {};
    return {
      Polyline(
        polylineId: const PolylineId('route-glow'),
        points: points,
        color: AppColors.cyan.withValues(alpha: 0.18),
        width: 11,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
      Polyline(
        polylineId: const PolylineId('route'),
        points: points,
        color: AppColors.cyan,
        width: 5,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
    };
  }

  Set<Circle> _circles() {
    if (widget.officeOnly) {
      if (!widget.showGeofenceCircles) return {};
      return {
        Circle(
          circleId: const CircleId('office-radius'),
          center: _latLng(widget.office.point),
          radius: widget.office.radiusMeters,
          fillColor: AppColors.mint.withValues(alpha: 0.12),
          strokeColor: AppColors.mint,
          strokeWidth: 2,
        ),
        if (widget.current != null && widget.accuracy > 0)
          Circle(
            circleId: const CircleId('accuracy'),
            center: _latLng(widget.current!),
            radius: widget.accuracy,
            fillColor: AppColors.cyan.withValues(alpha: 0.10),
            strokeColor: AppColors.cyan.withValues(alpha: 0.30),
            strokeWidth: 1,
          ),
      };
    }

    if (widget.siteOnly) {
      final targetSite = widget.sites.isNotEmpty ? widget.sites.first : null;
      return {
        if (targetSite != null)
          Circle(
            circleId: CircleId('site-radius-${targetSite.id}'),
            center: _latLng(targetSite.point),
            radius: targetSite.radiusMeters,
            fillColor: AppColors.mint.withValues(alpha: 0.12),
            strokeColor: AppColors.mint,
            strokeWidth: 2,
          ),
        if (widget.current != null && widget.accuracy > 0)
          Circle(
            circleId: const CircleId('accuracy'),
            center: _latLng(widget.current!),
            radius: widget.accuracy,
            fillColor: AppColors.cyan.withValues(alpha: 0.10),
            strokeColor: AppColors.cyan.withValues(alpha: 0.30),
            strokeWidth: 1,
          ),
      };
    }

    final circles = <Circle>{
      Circle(
        circleId: const CircleId('office-radius'),
        center: _latLng(widget.office.point),
        radius: widget.office.radiusMeters,
        fillColor: AppColors.mint.withValues(alpha: 0.07),
        strokeColor: AppColors.mint.withValues(alpha: 0.45),
        strokeWidth: 1,
      ),
      for (final site in widget.sites)
        Circle(
          circleId: CircleId('site-radius-${site.id}'),
          center: _latLng(site.point),
          radius: site.radiusMeters,
          fillColor:
              (site.id == widget.activeSiteId
                      ? AppColors.violet
                      : AppColors.mint)
                  .withValues(alpha: 0.05),
          strokeColor:
              (site.id == widget.activeSiteId
                      ? AppColors.violet
                      : AppColors.mint)
                  .withValues(alpha: 0.25),
          strokeWidth: 1,
        ),
      for (final stop in widget.stationaryEvents)
        Circle(
          circleId: CircleId('stationary-circle-${stop.id}'),
          center: LatLng(stop.latitude, stop.longitude),
          radius: stop.radiusMeters,
          fillColor: AppColors.amber.withValues(alpha: 0.12),
          strokeColor: AppColors.amber.withValues(alpha: 0.55),
          strokeWidth: 1,
        ),
      if (widget.current != null && widget.accuracy > 0)
        Circle(
          circleId: const CircleId('accuracy'),
          center: _latLng(widget.current!),
          radius: widget.accuracy,
          fillColor: AppColors.cyan.withValues(alpha: 0.10),
          strokeColor: AppColors.cyan.withValues(alpha: 0.30),
          strokeWidth: 1,
        ),
    };

    if (widget.liveOfficers.isNotEmpty) {
      final seenSiteIds = <String>{};
      for (final item in widget.liveOfficers) {
        final siteId = item['siteId']?.toString() ?? item['siteName']?.toString();
        final sLat = (item['siteLatitude'] as num?)?.toDouble();
        final sLng = (item['siteLongitude'] as num?)?.toDouble();
        final radius = (item['geoRadiusMeters'] as num?)?.toDouble() ?? 150.0;
        if (siteId != null && sLat != null && sLng != null && !seenSiteIds.contains(siteId)) {
          seenSiteIds.add(siteId);
          circles.add(
            Circle(
              circleId: CircleId('site-geo-$siteId'),
              center: LatLng(sLat, sLng),
              radius: radius,
              fillColor: AppColors.violet.withValues(alpha: 0.10),
              strokeColor: AppColors.violet.withValues(alpha: 0.45),
              strokeWidth: 2,
            ),
          );
        }
      }
    }
    return circles;
  }

  @override
  void didUpdateWidget(covariant GoogleRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusPosition != null &&
        widget.focusPosition != oldWidget.focusPosition) {
      _controller?.animateCamera(
        CameraUpdate.newLatLngZoom(widget.focusPosition!, 16.5),
      );
    }
    if (oldWidget.stationaryEvents != widget.stationaryEvents ||
        oldWidget.route != widget.route) {
      _preResolveAddresses();
    }
    if ((oldWidget.route.isEmpty && widget.route.isNotEmpty) ||
        (oldWidget.route != widget.route)) {
      _snappedRoute = null;
      unawaited(_snapRouteIfNeeded());
      _fitBounds();
    }
    if (oldWidget.liveOfficers != widget.liveOfficers && widget.liveOfficers.isNotEmpty) {
      _fitBounds();
    }
    // The office/check-in map follows the live fix as it changes.
    if (widget.officeOnly || widget.preferAddressForCurrent) {
      if (widget.current == null) {
        _currentInfoShown = false;
        _resolvedCurrentAddress = null;
      }
      final moved = oldWidget.current == null
          ? widget.current != null
          : widget.current == null ||
                  // Ignore tiny GPS jitter so we don't thrash reverse-geocode / camera.
                  distanceBetween(oldWidget.current!, widget.current!) > 18;
      if (moved) {
        // Keep previous label until the new reverse-geocode finishes to avoid
        // flickering "Locating address…" on every GPS update.
        if (oldWidget.current != null &&
            widget.current != null &&
            distanceBetween(oldWidget.current!, widget.current!) > 80) {
          _addressResolveAttempts = 0;
        }
        _fitBounds();
        unawaited(_resolveCurrentAddress());
        unawaited(_updateYouAreHereBubblePosition());
      }
      _showCurrentMarker();
    }
    if (widget.preferAddressForCurrent && !oldWidget.preferAddressForCurrent) {
      _loadYouAreHereIcon();
      _resolveCurrentAddress();
      _updateYouAreHereBubblePosition();
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = (widget.siteOnly && widget.sites.isNotEmpty)
        ? widget.sites.first.point
        : (widget.current ?? widget.office.point);
    final fixes = widget.route.length;
    final effectiveHeight = _expandedHeight
        ? (widget.height + 220).clamp(480.0, 720.0)
        : widget.height;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
      height: effectiveHeight,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(color: AppColors.lineStrong),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 20,
            spreadRadius: -6,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius - 1),
        child: LayoutBuilder(
          builder: (context, constraints) {
            _captureMapSize(
              Size(constraints.maxWidth, constraints.maxHeight),
            );
            return Stack(
              key: _mapStackKey,
              clipBehavior: Clip.none,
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
                style: widget.simplifiedLabels
                    ? _attendanceMapStyle
                    : _lightMapStyle,
                initialCameraPosition: CameraPosition(
                  target: _latLng(target),
                  zoom: (widget.siteOnly || widget.officeOnly) ? 16 : 15,
                ),
                onMapCreated: (controller) {
                  _controller = controller;
                  _fitBounds();
                  _showCurrentMarker();
                  Future<void>.delayed(const Duration(milliseconds: 350), () {
                    if (!mounted) return;
                    _measureBubbleSize();
                    _updateYouAreHereBubblePosition();
                  });
                },
                onCameraMove: (_) => _syncBubbleThrottled(),
                onCameraIdle: () {
                  if (widget.preferAddressForCurrent) {
                    _measureBubbleSize();
                    _updateYouAreHereBubblePosition();
                  }
                },
                markers: _markers(),
                polylines: _polylines(),
                circles: _circles(),
                mapType: _mapType,
                gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                  Factory<OneSequenceGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                },
                compassEnabled: true,
                mapToolbarEnabled: false,
                myLocationButtonEnabled: false,
                myLocationEnabled: false,
                zoomControlsEnabled: false,
                rotateGesturesEnabled: true,
                tiltGesturesEnabled: false,
                scrollGesturesEnabled: true,
                zoomGesturesEnabled: true,
                buildingsEnabled: false,
                indoorViewEnabled: false,
                trafficEnabled: false,
                liteModeEnabled: false,
              ),
            if (widget.preferAddressForCurrent &&
                widget.current != null &&
                _bubbleVisible &&
                _youAreHereBubblePos != null)
              Positioned(
                left: _youAreHereBubblePos!.dx,
                top: _youAreHereBubblePos!.dy,
                child: IgnorePointer(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _bubbleMaxWidth,
                      minWidth: _bubbleMinWidth,
                    ),
                    child: Column(
                      key: _bubbleKey,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: Colors.white,
                          elevation: 5,
                          shadowColor: Colors.black26,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'You are here',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.poppins(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _currentLocationLabel(),
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF64748B),
                                    height: 1.25,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Pointer toward the marker tip.
                        CustomPaint(
                          size: const Size(14, 8),
                          painter: _BubbleCaretPainter(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (widget.showTag)
              Positioned(
                left: 12,
                top: 12,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.liveOfficers.isNotEmpty)
                      _MapTag(
                        icon: Icons.radar_rounded,
                        label:
                            '${widget.liveOfficers.where((e) => e['trackingActive'] == true).length} LIVE / ${widget.liveOfficers.length} OFFICERS',
                        color: AppColors.mint,
                      )
                    else if (widget.siteOnly && widget.sites.isNotEmpty)
                      _MapTag(
                        icon: Icons.apartment_rounded,
                        label:
                            '${widget.sites.first.code} · ${widget.sites.first.radiusMeters.round()}M',
                        color: AppColors.mint,
                      )
                    else if (widget.officeOnly)
                      _MapTag(
                        icon: Icons.my_location_rounded,
                        label: widget.current == null
                            ? 'LOCATING'
                            : 'YOU ARE HERE',
                        color: widget.current == null
                            ? AppColors.amber
                            : AppColors.mint,
                      )
                    else
                      _MapTag(
                        icon: Icons.route_rounded,
                        label: fixes < 2 ? 'ROUTE READY' : '$fixes FIXES',
                        color: AppColors.cyan,
                      ),
                    const SizedBox(width: 6),
                    _MapTag(
                      icon: _mapType == MapType.terrain
                          ? Icons.park_rounded
                          : _mapType == MapType.hybrid
                          ? Icons.satellite_alt_rounded
                          : Icons.map_rounded,
                      label: _mapType == MapType.terrain
                          ? 'TERRAIN'
                          : _mapType == MapType.hybrid
                          ? 'SATELLITE'
                          : 'NORMAL',
                      color: _mapType == MapType.terrain
                          ? AppColors.mint
                          : AppColors.cyan,
                    ),
                  ],
                ),
              ),
            // Top-right controls: Layer switch & expand toggle
            if (widget.showLayerControls)
              Positioned(
                right: 12,
                top: 12,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MapActionButton(
                      icon: _mapType == MapType.terrain
                          ? Icons.terrain_rounded
                          : _mapType == MapType.hybrid
                          ? Icons.satellite_alt_rounded
                          : Icons.map_rounded,
                      tooltip: 'Map layer: ${_mapType.name.toUpperCase()}',
                      onTap: _cycleMapType,
                    ),
                    const SizedBox(width: 6),
                    _MapActionButton(
                      icon: _expandedHeight
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      tooltip:
                          _expandedHeight ? 'Collapse map' : 'Expand map',
                      onTap: () {
                        setState(() => _expandedHeight = !_expandedHeight);
                        Future.delayed(
                          const Duration(milliseconds: 280),
                          _fitBounds,
                        );
                      },
                    ),
                  ],
                ),
              ),
            // Bottom-right on-map controls: Zoom In, Zoom Out, Fit Route
            Positioned(
              right: 12,
              bottom: 12,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MapActionButton(
                    icon: Icons.add_rounded,
                    tooltip: 'Zoom in',
                    onTap: () =>
                        _controller?.animateCamera(CameraUpdate.zoomIn()),
                  ),
                  const SizedBox(height: 6),
                  _MapActionButton(
                    icon: Icons.remove_rounded,
                    tooltip: 'Zoom out',
                    onTap: () =>
                        _controller?.animateCamera(CameraUpdate.zoomOut()),
                  ),
                  const SizedBox(height: 6),
                  _MapActionButton(
                    icon: Icons.my_location_rounded,
                    tooltip: widget.officeOnly
                        ? 'Center on my location'
                        : 'Fit route',
                    accent: true,
                    onTap: _fitBounds,
                  ),
                ],
              ),
            ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Small downward caret so the address bubble visually points at the marker.
class _BubbleCaretPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();
    final fill = Paint()..color = Colors.white;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    canvas.drawPath(path.shift(const Offset(0, 0.5)), shadow);
    canvas.drawPath(path, fill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MapActionButton extends StatelessWidget {
  const _MapActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        elevation: 3,
        shadowColor: const Color(0x330F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              icon,
              size: 20,
              color: accent ? const Color(0xFF0284C7) : const Color(0xFF334155),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapTag extends StatelessWidget {
  const _MapTag({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.lineStrong),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

const String _lightMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#f5f7fa"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#667085"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#ffffff"}]},
  {"featureType":"administrative.land_parcel","elementType":"labels.text.fill","stylers":[{"color":"#b8c0cc"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#eef2f7"}]},
  {"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#8a94a6"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#e6f4ea"}]},
  {"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#7a9a85"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road.arterial","elementType":"labels.text.fill","stylers":[{"color":"#8a94a6"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#e3e8ef"}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#667085"}]},
  {"featureType":"road.local","elementType":"labels.text.fill","stylers":[{"color":"#a2abba"}]},
  {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"#e3e8ef"}]},
  {"featureType":"transit.station","elementType":"geometry","stylers":[{"color":"#eef2f7"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#cfe8f5"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#8a94a6"}]}
]
''';

/// Cleaner attendance map: no minor street names; keep key landmarks.
const String _attendanceMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#f5f7fa"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#667085"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#ffffff"}]},

  {"featureType":"administrative","elementType":"labels","stylers":[{"visibility":"simplified"}]},
  {"featureType":"administrative.land_parcel","elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"administrative.neighborhood","elementType":"labels","stylers":[{"visibility":"off"}]},

  {"featureType":"poi","elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.business","stylers":[{"visibility":"off"}]},

  {"featureType":"poi.school","elementType":"labels","stylers":[{"visibility":"on"}]},
  {"featureType":"poi.school","elementType":"labels.icon","stylers":[{"visibility":"on"}]},
  {"featureType":"poi.school","elementType":"labels.text.fill","stylers":[{"color":"#1A73E8"}]},

  {"featureType":"poi.government","elementType":"labels","stylers":[{"visibility":"on"}]},
  {"featureType":"poi.government","elementType":"labels.icon","stylers":[{"visibility":"on"}]},
  {"featureType":"poi.government","elementType":"labels.text.fill","stylers":[{"color":"#0A1931"}]},

  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#e6f4ea"}]},
  {"featureType":"poi.park","elementType":"labels","stylers":[{"visibility":"simplified"}]},
  {"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#7a9a85"}]},

  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"road.local","elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"road.arterial","elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#e3e8ef"}]},
  {"featureType":"road.highway","elementType":"labels","stylers":[{"visibility":"simplified"}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#667085"}]},

  {"featureType":"transit","elementType":"labels","stylers":[{"visibility":"off"}]},
  {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"#e3e8ef"}]},
  {"featureType":"transit.station","elementType":"labels","stylers":[{"visibility":"on"}]},
  {"featureType":"transit.station","elementType":"labels.icon","stylers":[{"visibility":"on"}]},
  {"featureType":"transit.station","elementType":"geometry","stylers":[{"color":"#eef2f7"}]},
  {"featureType":"transit.station.bus","elementType":"labels","stylers":[{"visibility":"on"}]},
  {"featureType":"transit.station.bus","elementType":"labels.icon","stylers":[{"visibility":"on"}]},
  {"featureType":"transit.station.rail","elementType":"labels","stylers":[{"visibility":"on"}]},
  {"featureType":"transit.station.rail","elementType":"labels.icon","stylers":[{"visibility":"on"}]},

  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#cfe8f5"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#8a94a6"}]}
]
''';
