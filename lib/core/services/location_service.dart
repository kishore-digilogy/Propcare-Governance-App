import 'dart:async';
import 'dart:developer' as developer;

import 'package:battery_plus/battery_plus.dart';
import 'package:geolocator/geolocator.dart';

/// Holds the captured geolocation coordinates and metadata.
class LocationResult {
  final double latitude;
  final double longitude;
  final double accuracy;
  final String capturedAt;
  final int? batteryPercent;
  final bool isMock;

  const LocationResult({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.capturedAt,
    this.batteryPercent,
    this.isMock = false,
  });

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'capturedAt': capturedAt,
        if (batteryPercent != null) 'batteryPercent': batteryPercent,
        'mockLocation': isMock,
      };
}

/// Captures device location state for tracking pings, including GPS-off heartbeats.
class LocationSample {
  final bool gpsEnabled;
  final String locationPermission;
  final LocationResult? location;
  final String capturedAt;
  final int? batteryPercent;

  const LocationSample({
    required this.gpsEnabled,
    required this.locationPermission,
    this.location,
    required this.capturedAt,
    this.batteryPercent,
  });
}

/// Helper service for verifying permissions and obtaining GPS coordinates.
class LocationService {
  /// Test hook to mock geolocation in widget and unit tests.
  static Future<LocationResult> Function()? mockLocationProvider;

  /// Test hook to mock full GPS/permission sample (including GPS off).
  static Future<LocationSample> Function()? mockSampleProvider;

  static Future<int?> readBatteryPercent() => _readBatteryPercent();

  static Future<int?> _readBatteryPercent() async {
    try {
      final level = await Battery().batteryLevel;
      if (level < 0) return null;
      return level.clamp(0, 100);
    } catch (e) {
      developer.log('Battery read failed: $e', name: 'LocationService');
      return null;
    }
  }

  /// Returns true when [error] indicates device GPS / location services are disabled.
  static bool isGpsDisabledError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('location services are disabled') ||
        msg.contains('location services are switched off') ||
        msg.contains('turn on gps') ||
        msg.contains('gps is turned off') ||
        msg.contains('locationservicedisabled');
  }

  /// Returns true when [error] indicates location permission was denied.
  static bool isPermissionError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('location permission') ||
        msg.contains('permission_denied') ||
        msg.contains('permanently denied');
  }

  /// Requests permissions if needed and retrieves the current GPS coordinates.
  static Future<LocationResult> getCurrentLocation() async {
    if (mockLocationProvider != null) {
      return await mockLocationProvider!();
    }

    // 1. Check if device location service is enabled
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception(
        'Location services are disabled on your device. Please turn on GPS.',
      );
    }

    // 2. Check and request location permission
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception(
          'Location permission was denied. Please allow location access to record attendance.',
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        'Location permissions are permanently denied. Please enable them in your device settings.',
      );
    }

    // 3. Prefer a recent last-known fix (huge win on first open / cold GPS)
    Position? lastKnown;
    try {
      lastKnown = await Geolocator.getLastKnownPosition();
    } catch (_) {}
    if (lastKnown != null) {
      final age = DateTime.now().difference(lastKnown.timestamp);
      // Prefer recent cache — cold GPS often takes 3–8s indoors.
      if (age < const Duration(minutes: 5)) {
        final battery = await _readBatteryPercent();
        return LocationResult(
          latitude: lastKnown.latitude,
          longitude: lastKnown.longitude,
          accuracy: lastKnown.accuracy,
          capturedAt: DateTime.now().toUtc().toIso8601String(),
          batteryPercent: battery,
          isMock: lastKnown.isMocked,
        );
      }
    }

    // 4. Fresh fix — high accuracy with a hard Dart timeout (OEM timeLimit alone can hang)
    const timeout = Duration(seconds: 5);
    Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      ).timeout(timeout + const Duration(seconds: 1));
    } catch (e) {
      developer.log(
        'getCurrentPosition timed out or failed, falling back to last known position: $e',
        name: 'LocationService',
      );
      final stillEnabled = await Geolocator.isLocationServiceEnabled();
      if (!stillEnabled) {
        throw Exception(
          'Location services are disabled on your device. Please turn on GPS.',
        );
      }
      if (lastKnown != null) {
        position = lastKnown;
      } else {
        final fallback = await Geolocator.getLastKnownPosition();
        if (fallback != null) {
          position = fallback;
        } else {
          throw Exception(
            'Unable to acquire GPS coordinates. Please ensure you have a clear GPS signal and try again.',
          );
        }
      }
    }

    final battery = await _readBatteryPercent();

    return LocationResult(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      capturedAt: DateTime.now().toUtc().toIso8601String(),
      batteryPercent: battery,
      isMock: position.isMocked,
    );
  }

  /// Non-throwing capture used by background/periodic tracking: returns GPS-on
  /// coordinates when available, or a GPS-off heartbeat sample otherwise.
  static Future<LocationSample> captureSample() async {
    if (mockSampleProvider != null) {
      return await mockSampleProvider!();
    }
    if (mockLocationProvider != null) {
      try {
        final loc = await mockLocationProvider!();
        return LocationSample(
          gpsEnabled: true,
          locationPermission: 'granted',
          location: loc,
          capturedAt: loc.capturedAt,
          batteryPercent: loc.batteryPercent,
        );
      } catch (_) {
        return LocationSample(
          gpsEnabled: false,
          locationPermission: 'denied',
          capturedAt: DateTime.now().toUtc().toIso8601String(),
          batteryPercent: await _readBatteryPercent(),
        );
      }
    }

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final battery = await _readBatteryPercent();
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      final permissionLabel = (permission == LocationPermission.always ||
              permission == LocationPermission.whileInUse)
          ? 'granted'
          : 'denied';
      if (!serviceEnabled || permissionLabel != 'granted') {
        return LocationSample(
          gpsEnabled: false,
          locationPermission: serviceEnabled ? 'denied' : 'gps_off',
          capturedAt: nowIso,
          batteryPercent: battery,
        );
      }

      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }
      if (position == null) {
        return LocationSample(
          gpsEnabled: false,
          locationPermission: permissionLabel,
          capturedAt: nowIso,
          batteryPercent: battery,
        );
      }

      return LocationSample(
        gpsEnabled: true,
        locationPermission: permissionLabel,
        capturedAt: nowIso,
        batteryPercent: battery,
        location: LocationResult(
          latitude: position.latitude,
          longitude: position.longitude,
          accuracy: position.accuracy,
          capturedAt: nowIso,
          batteryPercent: battery,
          isMock: position.isMocked,
        ),
      );
    } catch (_) {
      return LocationSample(
        gpsEnabled: false,
        locationPermission: 'denied',
        capturedAt: nowIso,
        batteryPercent: battery,
      );
    }
  }

  /// Calculates the distance in meters between two coordinates.
  static double calculateDistance(
    double startLatitude,
    double startLongitude,
    double endLatitude,
    double endLongitude,
  ) {
    return Geolocator.distanceBetween(
      startLatitude,
      startLongitude,
      endLatitude,
      endLongitude,
    );
  }
}
