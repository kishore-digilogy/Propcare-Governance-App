import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';

import '../core/utils/geo.dart';
import '../data/models/place.dart';

/// Service that translates GPS coordinates into readable addresses
/// using native geocoding with caching and known site/office landmarks.
class GeoAddressService {
  GeoAddressService._();
  static final GeoAddressService instance = GeoAddressService._();

  Geocoding? _geocoding;
  final Map<String, String> _cache = {};
  final Map<String, Future<String?>> _inFlight = {};

  /// Pre-known places (office, sites) for instant local resolution without network.
  final List<({String name, String address, GeoPoint point, double radiusMeters})>
      _knownPlaces = [];

  Geocoding? _getGeocoding() {
    if (_geocoding != null) return _geocoding;
    try {
      final geo = Geocoding();
      _geocoding = geo;
      // Best-effort presence check (Android). Failures shouldn't kill geocoding forever.
      unawaited(() async {
        try {
          final present = await geo.isPresent();
          if (!present) {
            debugPrint('GeoAddressService: no geocoder present on device');
          }
        } catch (_) {}
      }());
      return geo;
    } catch (e) {
      debugPrint('GeoAddressService: Geocoding() failed: $e');
      // Soft fail — allow a later retry instead of permanent disable.
      return null;
    }
  }

  void registerPlace({
    required String name,
    required String address,
    required double latitude,
    required double longitude,
    double radiusMeters = 300,
  }) {
    _knownPlaces.add((
      name: name,
      address: address,
      point: GeoPoint(latitude, longitude),
      radiusMeters: radiusMeters,
    ));
  }

  void registerSites(List<Site> sites) {
    for (final s in sites) {
      registerPlace(
        name: s.name,
        address: s.address,
        latitude: s.latitude,
        longitude: s.longitude,
        radiusMeters: s.radiusMeters > 0 ? s.radiusMeters : 250,
      );
    }
  }

  void registerOffice(OfficeConfig office) {
    registerPlace(
      name: office.name,
      address: office.address,
      latitude: office.latitude,
      longitude: office.longitude,
      radiusMeters: office.radiusMeters > 0 ? office.radiusMeters : 250,
    );
  }

  String _cacheKey(double lat, double lng) {
    // 3 decimal places is ~110m precision, ideal for street/neighborhood caching.
    return '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}';
  }

  /// True when [label] is bare lat/lng (not a street address).
  static bool looksLikeCoordinates(String? label) {
    if (label == null) return false;
    final s = label.trim();
    if (s.isEmpty) return false;
    // e.g. "12.98600, 80.25700" or with accuracy suffix
    return RegExp(
      r'^-?\d+\.\d+\s*,\s*-?\d+\.\d+',
    ).hasMatch(s);
  }

  /// Returns cached address synchronously if available, or null.
  /// [skipKnownPlaces] avoids returning static office/site labels for live GPS.
  String? getCached(
    double lat,
    double lng, {
    bool skipKnownPlaces = false,
  }) {
    final key = _cacheKey(lat, lng);
    if (_cache.containsKey(key)) {
      final cached = _cache[key];
      // Never treat cached coords as a resolved address for live GPS.
      if (skipKnownPlaces && looksLikeCoordinates(cached)) {
        _cache.remove(key);
        return null;
      }
      return cached;
    }
    if (skipKnownPlaces) return null;
    final pt = GeoPoint(lat, lng);
    for (final p in _knownPlaces) {
      if (distanceBetween(pt, p.point) <= p.radiusMeters) {
        final label = p.address.isNotEmpty ? '${p.name}, ${p.address}' : p.name;
        _cache[key] = label;
        return label;
      }
    }
    return null;
  }

  /// Asynchronously resolves coordinates to a readable street/neighborhood address.
  /// Pass [liveGps] true for the "You are here" marker so we always prefer
  /// reverse-geocoded street address over static office/site labels.
  Future<String?> resolve(
    double lat,
    double lng, {
    bool liveGps = false,
  }) async {
    final cached = getCached(lat, lng, skipKnownPlaces: liveGps);
    if (cached != null) return cached;

    final key = _cacheKey(lat, lng);
    final existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }

    final future = _resolveUncached(lat, lng, liveGps: liveGps, key: key);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<String?> _resolveUncached(
    double lat,
    double lng, {
    required bool liveGps,
    required String key,
  }) async {
    try {
      final geo = _getGeocoding();
      if (geo != null) {
        final placemarks = await geo
            .placemarkFromCoordinates(lat, lng)
            .timeout(const Duration(seconds: 8));

        for (final place in placemarks) {
          final formatted = formatPlacemark(place);
          if (formatted.isNotEmpty && !looksLikeCoordinates(formatted)) {
            _cache[key] = formatted;
            return formatted;
          }
        }
      }
    } catch (e) {
      debugPrint('GeoAddressService reverse geocode error: $e');
    }

    // Live GPS: do NOT cache coords — allow retries until a real address lands.
    if (liveGps) {
      return null;
    }

    // Fallback: check closest known place within 1 km
    final pt = GeoPoint(lat, lng);
    double minDistance = double.infinity;
    String? closestLabel;
    for (final p in _knownPlaces) {
      final d = distanceBetween(pt, p.point);
      if (d < minDistance && d <= 1200) {
        minDistance = d;
        closestLabel = 'Near ${p.name}';
      }
    }

    if (closestLabel != null) {
      _cache[key] = closestLabel;
      return closestLabel;
    }

    return null;
  }

  /// Formats a [Placemark] into a human-friendly address.
  static String formatPlacemark(Placemark p) {
    final parts = <String>[];

    void addPart(String? value) {
      final v = value?.trim();
      if (v == null || v.isEmpty) return;
      if (parts.any((e) => e.toLowerCase() == v.toLowerCase())) return;
      parts.add(v);
    }

    // Prefer thoroughfare / street over raw POI name when available.
    final streetish = (p.thoroughfare != null && p.thoroughfare!.trim().isNotEmpty)
        ? p.thoroughfare
        : p.street;
    if (streetish != null &&
        streetish.trim().isNotEmpty &&
        streetish.trim() != (p.name ?? '').trim()) {
      final sub = p.subThoroughfare?.trim();
      if (sub != null &&
          sub.isNotEmpty &&
          !streetish.contains(sub)) {
        addPart('$sub $streetish');
      } else {
        addPart(streetish);
      }
    } else if (p.name != null &&
        p.name!.trim().isNotEmpty &&
        !RegExp(r'^\d+$').hasMatch(p.name!.trim())) {
      addPart(p.name);
    }

    addPart(p.subLocality);
    addPart(p.locality);
    if (p.locality == null || p.locality!.trim().isEmpty) {
      addPart(p.subAdministrativeArea);
    }
    addPart(p.administrativeArea);

    if (p.postalCode != null && p.postalCode!.trim().isNotEmpty) {
      if (parts.isNotEmpty) {
        parts[parts.length - 1] = '${parts.last} ${p.postalCode!.trim()}';
      } else {
        addPart(p.postalCode);
      }
    }

    return parts.join(', ');
  }
}
