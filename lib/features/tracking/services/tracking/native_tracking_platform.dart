import 'dart:async';

import 'package:flutter/services.dart';

import 'tracking_platform.dart';

/// Bridges Flutter to the Kotlin `TrackingService` and the Swift
/// `LocationTrackingManager`.
class NativeTrackingPlatform implements TrackingPlatform {
  NativeTrackingPlatform() {
    _subscription = _eventChannel.receiveBroadcastStream().listen(
      (event) {
        if (event is Map) {
          _events.add(Map<String, dynamic>.from(event));
        }
      },
      onError: (Object error) {
        _events.add({'type': 'error', 'message': error.toString()});
      },
      cancelOnError: false,
    );
  }

  static const MethodChannel _channel = MethodChannel('propcare/tracking');
  static const EventChannel _eventChannel = EventChannel('propcare/tracking_events');

  /// Notifies native background service whether the app is in foreground.
  static Future<bool> setAppForeground(bool isForeground) async {
    try {
      final result = await _channel.invokeMethod<bool>('setAppInForeground', {
        'isForeground': isForeground,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Drains pending background API pings buffered natively while the app was
  /// backgrounded/offline so Flutter can merge and flush them before checkout.
  static Future<List<Map<String, dynamic>>> drainBackgroundPings() async {
    try {
      final result = await _channel.invokeListMethod<dynamic>('getPendingBackgroundPings');
      if (result == null) return [];
      return result
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Removes natively buffered background pings after Flutter durably saved/synced them.
  static Future<void> ackBackgroundPings(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('ackPendingBackgroundPings', {'ids': ids});
    } catch (_) {}
  }

  /// Clears stale or already-acknowledged native background pings (optionally
  /// only those captured at or before [cutoffMs] or belonging to another session).
  static Future<void> clearPendingBackgroundPings({
    int? cutoffMs,
    String? activeSessionId,
  }) async {
    try {
      await _channel.invokeMethod<bool>('clearPendingBackgroundPings', {
        if (cutoffMs != null) 'cutoffMs': cutoffMs,
        if (activeSessionId != null) 'sessionId': activeSessionId,
      });
    } catch (_) {}
  }

  /// Starts the native Android/iOS foreground location service (static; no event leak).
  static Future<bool> startForegroundTracking(TrackingConfig config) async {
    try {
      final result =
          await _channel.invokeMethod<bool>('startTracking', config.toMap());
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Stops the native foreground location service.
  static Future<bool> stopForegroundTracking() async {
    try {
      final result = await _channel.invokeMethod<bool>('stopTracking');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Updates native configuration (e.g. activity ID, auth tokens, base URL, lastPingAt)
  /// so that the native foreground service can send location pings directly in background.
  static Future<bool> syncNativeConfig({
    String? activityId,
    String? siteId,
    String? baseUrl,
    String? sessionCookie,
    String? csrfToken,
    String? authToken,
    String? origin,
    int? lastPingAtMs,
    bool? isAppInForeground,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('updateConfig', {
        if (activityId != null) 'activityId': activityId,
        if (siteId != null) 'siteId': siteId,
        if (baseUrl != null) 'baseUrl': baseUrl,
        if (sessionCookie != null) 'sessionCookie': sessionCookie,
        if (csrfToken != null) 'csrfToken': csrfToken,
        if (authToken != null) 'authToken': authToken,
        if (origin != null) 'origin': origin,
        if (lastPingAtMs != null) 'lastPingAt': lastPingAtMs,
        if (isAppInForeground != null) 'isAppInForeground': isAppInForeground,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  final StreamController<Map<String, dynamic>> _events = StreamController.broadcast();
  StreamSubscription<dynamic>? _subscription;

  @override
  String get name => 'native';

  @override
  bool get supportsNativeStationary => true;

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  @override
  Future<bool> start(TrackingConfig config) async {
    try {
      final result = await _channel.invokeMethod<bool>('startTracking', config.toMap());
      return result ?? false;
    } on PlatformException catch (error) {
      _events.add({'type': 'error', 'message': error.message ?? 'Unable to start background tracking'});
      return false;
    }
  }

  @override
  Future<bool> stop() async {
    try {
      final result = await _channel.invokeMethod<bool>('stopTracking');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> isTracking() async {
    try {
      return await _channel.invokeMethod<bool>('isTracking') ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>> status() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('getStatus');
      return result ?? {};
    } on PlatformException {
      return {};
    }
  }

  @override
  Future<List<Map<String, dynamic>>> drainQueue() async {
    try {
      final result = await _channel.invokeListMethod<dynamic>('getPendingRecords');
      if (result == null) return [];
      return result.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } on PlatformException {
      return [];
    }
  }

  @override
  Future<void> ackQueue(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('ackPendingRecords', {'ids': ids});
    } on PlatformException {
      // Records stay queued; the unique ids make the retry idempotent.
    }
  }

  @override
  Future<void> dispose() async {
    await _subscription?.cancel();
    await _events.close();
  }
}
