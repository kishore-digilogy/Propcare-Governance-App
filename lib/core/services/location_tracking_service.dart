import 'dart:async';
import 'dart:developer' as developer;
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../../features/attendance/data/datasources/attendance_remote_datasource.dart';
import '../../features/tracking/data/db/app_database.dart';
import '../../features/tracking/data/models/tracking.dart';
import '../../features/tracking/data/repositories/tracking_repository.dart';
import '../../features/tracking/services/tracking/native_tracking_platform.dart';
import '../config/app_config.dart';
import '../network/dio_client.dart';
import '../storage/hive_storage.dart';
import '../storage/storage_keys.dart';
import 'location_service.dart';

/// Status model representing the live state of location tracking for an activity.
class LocationTrackingStatus {
  final bool isTracking;
  final String? activityId;
  final String? siteId;
  final String? sessionId;
  final String? siteName;
  final bool isOnHold;
  final LocationResult? lastPingLocation;
  final DateTime? lastPingTime;
  final int pingsSent;
  final double? distanceFromLastPing;
  final String message;

  const LocationTrackingStatus({
    this.isTracking = false,
    this.activityId,
    this.siteId,
    this.sessionId,
    this.siteName,
    this.isOnHold = false,
    this.lastPingLocation,
    this.lastPingTime,
    this.pingsSent = 0,
    this.distanceFromLastPing,
    this.message = 'Tracking idle',
  });

  LocationTrackingStatus copyWith({
    bool? isTracking,
    String? activityId,
    String? siteId,
    String? sessionId,
    String? siteName,
    bool? isOnHold,
    LocationResult? lastPingLocation,
    DateTime? lastPingTime,
    int? pingsSent,
    double? distanceFromLastPing,
    String? message,
  }) {
    return LocationTrackingStatus(
      isTracking: isTracking ?? this.isTracking,
      activityId: activityId ?? this.activityId,
      siteId: siteId ?? this.siteId,
      sessionId: sessionId ?? this.sessionId,
      siteName: siteName ?? this.siteName,
      isOnHold: isOnHold ?? this.isOnHold,
      lastPingLocation: lastPingLocation ?? this.lastPingLocation,
      lastPingTime: lastPingTime ?? this.lastPingTime,
      pingsSent: pingsSent ?? this.pingsSent,
      distanceFromLastPing: distanceFromLastPing ?? this.distanceFromLastPing,
      message: message ?? this.message,
    );
  }
}

/// Service that manages continuous GPS location pings while checked in.
///
/// Features:
/// 1. Recommended interval 270s (4–5 min); minimum 180s.
/// 2. Hold / Stationary Detection: If the user is on hold / stationary (< 20m movement),
///    pings are suspended until the user moves again.
/// 3. Rate-limit safe: respects server 429 / min interval.
/// 4. Auto-saves and restores tracking state across app reloads.
class LocationTrackingService with WidgetsBindingObserver {
  LocationTrackingService._();
  static final LocationTrackingService instance = LocationTrackingService._();

  final Dio _dio = DioClient.instance;

  Timer? _pingTimer;
  StreamSubscription<Position>? _movementSub;
  LocationTrackingStatus _status = const LocationTrackingStatus();

  final StreamController<LocationTrackingStatus> _statusController =
      StreamController<LocationTrackingStatus>.broadcast();

  Stream<LocationTrackingStatus> get statusStream => _statusController.stream;
  LocationTrackingStatus get currentStatus => _status;

  bool get isTracking => _status.isTracking;
  String? get activeActivityId => _status.activityId;
  String? get activeSiteId => _status.siteId;
  String? get activeSessionId => _status.sessionId;
  bool get isOnHold => _status.isOnHold;

  /// Movement threshold (in meters). If movement is less than this, user is on hold.
  static const double holdDistanceThresholdMeters = 20.0;

  /// Default ping interval from attendance API (270 seconds).
  static const Duration defaultPingInterval = Duration(seconds: 270);

  /// Default minimum interval before another ping is accepted (180 seconds).
  static const Duration defaultMinPingInterval = Duration(seconds: 180);

  Duration _recommendedInterval = defaultPingInterval;
  Duration _minPingInterval = defaultMinPingInterval;

  /// Test hook to override interval during testing.
  static Duration? testPingInterval;

  /// Test hook to disable periodic timers during widget tests.
  static bool disableTimerForTesting = false;

  /// Test hook to mock ping API call.
  static Future<bool> Function(String activityId, LocationResult loc)?
  mockPingSender;

  /// Test hook to swap in an isolated in-memory database during unit tests.
  static AppDatabase? testDatabase;

  Duration get pingInterval => testPingInterval ?? _recommendedInterval;
  Duration get minPingInterval => testPingInterval ?? _minPingInterval;

  /// Apply intervals returned by check-in / GET /attendance/active.
  void applyPingIntervals({
    int? recommendedSeconds,
    int? minSeconds,
  }) {
    if (recommendedSeconds != null && recommendedSeconds > 0) {
      _recommendedInterval = Duration(seconds: recommendedSeconds);
    }
    if (minSeconds != null && minSeconds > 0) {
      _minPingInterval = Duration(seconds: minSeconds);
    }
    if (_status.isTracking) {
      _startTimer();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inForeground = state == AppLifecycleState.resumed;
    NativeTrackingPlatform.setAppForeground(inForeground);
    if (_status.lastPingTime != null) {
      NativeTrackingPlatform.syncNativeConfig(
        lastPingAtMs: _status.lastPingTime!.millisecondsSinceEpoch,
        isAppInForeground: inForeground,
      );
    }
    if (inForeground) {
      // Reconcile open session + restart timer if still active.
      unawaited(_reconcileActiveOnResume());
    }
  }

  Future<void> _reconcileActiveOnResume() async {
    try {
      final active =
          await AttendanceRemoteDataSourceImpl().getActiveAttendanceResult();
      applyPingIntervals(
        recommendedSeconds: active.recommendedPingSeconds,
        minSeconds: active.minPingIntervalSeconds,
      );
      if (!active.active) {
        await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
        if (_status.isTracking) {
          await stopTracking();
        }
        return;
      }
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
      if (!_status.isTracking) {
        await startTracking(
          activityId: active.activityId,
          siteId: active.siteId,
          sessionId: active.sessionId,
          siteName: active.siteName ?? 'Field Duty',
          recommendedPingSeconds: active.recommendedPingSeconds,
          minPingIntervalSeconds: active.minPingIntervalSeconds,
        );
      } else {
        _startTimer();
        unawaited(checkAndSendPing());
      }
    } catch (e) {
      developer.log(
        'Resume active reconcile failed: $e',
        name: 'LocationTracking',
      );
    }
  }

  /// Initializes the service and resumes active tracking if the user was checked in.
  Future<void> init() async {
    try {
      WidgetsBinding.instance.addObserver(this);
      NativeTrackingPlatform.setAppForeground(true);
    } catch (_) {}

    // Prefer server source of truth on cold start / resume.
    // Hard timeout so a bad network never blocks app entry.
    try {
      final active = await AttendanceRemoteDataSourceImpl()
          .getActiveAttendanceResult()
          .timeout(const Duration(seconds: 6));
      applyPingIntervals(
        recommendedSeconds: active.recommendedPingSeconds,
        minSeconds: active.minPingIntervalSeconds,
      );
      if (!active.active) {
        await HiveStorage.put(StorageKeys.isDutyCheckedIn, false);
        await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
        await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
        await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
        if (_status.isTracking) {
          await stopTracking();
        }
        return;
      }

      if (active.sessionId != null && active.sessionId!.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingSessionId,
          active.sessionId,
        );
      }
      if (active.siteId != null && active.siteId!.isNotEmpty) {
        await HiveStorage.put(StorageKeys.activeTrackingSiteId, active.siteId);
      }
      if (active.activityId != null && active.activityId!.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingActivityId,
          active.activityId,
        );
      }
      if (active.siteName != null && active.siteName!.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingSiteName,
          active.siteName,
        );
      }
      if (active.checkInAt != null && active.checkInAt!.isNotEmpty) {
        await HiveStorage.put(
          StorageKeys.activeTrackingStartTime,
          active.checkInAt,
        );
      }
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
    } catch (e) {
      developer.log(
        'Attendance active sync on init failed: $e',
        name: 'LocationTracking',
      );
    }

    final savedActivityId = HiveStorage.getString(
      StorageKeys.activeTrackingActivityId,
    );
    final savedSiteId = HiveStorage.getString(StorageKeys.activeTrackingSiteId);
    final savedSessionId =
        HiveStorage.getString(StorageKeys.activeTrackingSessionId);
    final dutyOn = HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false;
    final canResume = dutyOn ||
        (savedActivityId != null && savedActivityId.isNotEmpty) ||
        (savedSessionId != null && savedSessionId.isNotEmpty) ||
        (savedSiteId != null && savedSiteId.isNotEmpty);

    if (canResume) {
      final trackingKey = (savedActivityId != null && savedActivityId.isNotEmpty)
          ? savedActivityId
          : (savedSessionId ?? savedSiteId ?? 'duty_tracking');
      final savedSiteName = HiveStorage.getString(
        StorageKeys.activeTrackingSiteName,
      );
      final pingsCount =
          HiveStorage.get<int>(StorageKeys.activeTrackingPingCount) ?? 0;

      final lastLat = HiveStorage.get<double>(
        StorageKeys.activeTrackingLastLat,
      );
      final lastLng = HiveStorage.get<double>(
        StorageKeys.activeTrackingLastLng,
      );
      final lastPingStr = HiveStorage.getString(
        StorageKeys.activeTrackingLastPingTime,
      );

      LocationResult? lastLoc;
      DateTime? lastTime;
      if (lastLat != null && lastLng != null) {
        lastLoc = LocationResult(
          latitude: lastLat,
          longitude: lastLng,
          accuracy: 10.0,
          capturedAt: lastPingStr ?? DateTime.now().toUtc().toIso8601String(),
        );
      }
      if (lastPingStr != null) {
        lastTime = DateTime.tryParse(lastPingStr);
      }

      _updateStatus(
        LocationTrackingStatus(
          isTracking: true,
          activityId: trackingKey,
          siteId: savedSiteId,
          sessionId: savedSessionId,
          siteName: savedSiteName,
          pingsSent: pingsCount,
          lastPingLocation: lastLoc,
          lastPingTime: lastTime,
          message: 'Resumed tracking session',
        ),
      );

      _startTimer();
      _syncNativeTracking(
        activityId: trackingKey,
        siteId: savedSiteId,
      );
      developer.log(
        'Resumed active tracking for $trackingKey (Pings: $pingsCount)',
        name: 'LocationTracking',
      );
    }
  }

  /// Starts continuous GPS tracking upon check-in (default every 270s).
  /// [activityId] and [siteId] are optional; tracking can run with only [sessionId] / duty flag.
  Future<void> startTracking({
    String? activityId,
    String? siteId,
    String? sessionId,
    String? siteName,
    LocationResult? initialLocation,
    int? recommendedPingSeconds,
    int? minPingIntervalSeconds,
  }) async {
    applyPingIntervals(
      recommendedSeconds: recommendedPingSeconds,
      minSeconds: minPingIntervalSeconds,
    );

    final trackingKey = (activityId != null && activityId.isNotEmpty)
        ? activityId
        : (sessionId ?? siteId ?? 'duty_tracking');

    // If already tracking another session, stop previous first
    if (_status.isTracking && _status.activityId != trackingKey) {
      await stopTracking();
    }

    _status = LocationTrackingStatus(
      isTracking: true,
      activityId: trackingKey,
      siteId: siteId,
      sessionId: sessionId,
      siteName: siteName,
      lastPingLocation: initialLocation,
      lastPingTime: initialLocation != null ? DateTime.now() : null,
      pingsSent: initialLocation != null ? 1 : 0,
      isOnHold: false,
      message:
          'Tracking started. Pings every ${pingInterval.inSeconds}s.',
    );
    _statusController.add(_status);

    // Persist in local storage
    await HiveStorage.put(StorageKeys.activeTrackingActivityId, trackingKey);
    if (siteId != null && siteId.isNotEmpty) {
      await HiveStorage.put(StorageKeys.activeTrackingSiteId, siteId);
    } else {
      await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      await HiveStorage.put(StorageKeys.activeTrackingSessionId, sessionId);
    } else {
      await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
    }
    if (siteName != null) {
      await HiveStorage.put(StorageKeys.activeTrackingSiteName, siteName);
    }
    await HiveStorage.put(
      StorageKeys.activeTrackingStartTime,
      DateTime.now().toIso8601String(),
    );
    if (initialLocation != null) {
      await HiveStorage.put(
        StorageKeys.activeTrackingLastLat,
        initialLocation.latitude,
      );
      await HiveStorage.put(
        StorageKeys.activeTrackingLastLng,
        initialLocation.longitude,
      );
      await HiveStorage.put(
        StorageKeys.activeTrackingLastPingTime,
        initialLocation.capturedAt,
      );
      await HiveStorage.put(StorageKeys.activeTrackingPingCount, 1);
    }

    _startTimer();
    _startMovementStream();
    _syncNativeTracking(activityId: trackingKey, siteId: siteId);
    developer.log(
      'Started location tracking for $trackingKey (every ${pingInterval.inSeconds}s)',
      name: 'LocationTracking',
    );
  }

  /// Stops tracking upon clock out / checkout.
  Future<void> stopTracking() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    _stopMovementStream();

    final actId = _status.activityId;
    _syncNativeTracking(activityId: '', siteId: '');
    _status = const LocationTrackingStatus(
      isTracking: false,
      message: 'Tracking stopped',
    );
    _statusController.add(_status);

    // Clean up local storage
    await HiveStorage.delete(StorageKeys.activeTrackingActivityId);
    await HiveStorage.delete(StorageKeys.activeTrackingSiteId);
    await HiveStorage.delete(StorageKeys.activeTrackingSessionId);
    await HiveStorage.delete(StorageKeys.activeTrackingSiteName);
    await HiveStorage.delete(StorageKeys.activeTrackingStartTime);
    await HiveStorage.delete(StorageKeys.activeTrackingLastLat);
    await HiveStorage.delete(StorageKeys.activeTrackingLastLng);
    await HiveStorage.delete(StorageKeys.activeTrackingLastPingTime);
    await HiveStorage.delete(StorageKeys.activeTrackingPingCount);

    developer.log(
      'Stopped location tracking for $actId',
      name: 'LocationTracking',
    );
  }

  void _syncNativeTracking({String? activityId, String? siteId}) {
    try {
      NativeTrackingPlatform.syncNativeConfig(
        activityId: activityId,
        siteId: siteId,
        baseUrl: AppConfig.baseUrl,
        sessionCookie: HiveStorage.getString(StorageKeys.sessionCookie),
        csrfToken: HiveStorage.getString(StorageKeys.csrfToken),
        authToken: HiveStorage.getString(StorageKeys.authToken),
        origin: AppConfig.appOrigin,
      );
    } catch (_) {}
  }

  void _startTimer() {
    _pingTimer?.cancel();
    if (disableTimerForTesting) return;
    _pingTimer = Timer.periodic(pingInterval, (_) => checkAndSendPing());
  }

  /// Subscribes to a Geolocator position stream that fires only when the
  /// device has moved ≥ [holdDistanceThresholdMeters] metres.
  /// On each movement event we immediately attempt a ping (rate-limit guard
  /// inside [checkAndSendPing] prevents server 429s).
  void _startMovementStream() {
    if (disableTimerForTesting) return;
    _movementSub?.cancel();
    try {
      _movementSub =
          Geolocator.getPositionStream(
            locationSettings: LocationSettings(
              accuracy: LocationAccuracy.best,
              distanceFilter: holdDistanceThresholdMeters
                  .toInt(), // fire on ≥ 20m
            ),
          ).listen(
            (position) {
              developer.log(
                '🚶 Movement detected (≥${holdDistanceThresholdMeters.toStringAsFixed(0)}m). Triggering immediate ping check.',
                name: 'LocationTracking',
              );
              // checkAndSendPing() already handles rate-limiting internally
              checkAndSendPing();
            },
            onError: (e) {
              developer.log(
                '⚠️ Movement stream error: $e',
                name: 'LocationTracking',
              );
            },
            cancelOnError: false,
          );
    } catch (e) {
      developer.log(
        '⚠️ Could not start movement stream: $e',
        name: 'LocationTracking',
      );
    }
  }

  void _stopMovementStream() {
    _movementSub?.cancel();
    _movementSub = null;
  }

  TrackingRepository? _openTrackingRepo() {
    try {
      return TrackingRepository(testDatabase ?? AppDatabase.instance);
    } catch (e) {
      developer.log(
        'Notice initializing tracking db: $e',
        name: 'LocationTracking',
      );
      return null;
    }
  }

  Future<bool> _sendAndMarkPending(
    TrackingRepository? trackingRepo,
    List<LocationRecord> pendingRecords, {
    LocationResult? currentLoc,
    String? siteId,
  }) async {
    if (pendingRecords.isEmpty && currentLoc == null) return false;

    final locToSend = pendingRecords.isNotEmpty
        ? LocationResult(
            latitude: pendingRecords.last.latitude,
            longitude: pendingRecords.last.longitude,
            accuracy: pendingRecords.last.accuracy,
            capturedAt: DateTime.now().toUtc().toIso8601String(),
            batteryPercent: currentLoc?.batteryPercent ??
                (pendingRecords.last.battery > 0
                    ? pendingRecords.last.battery
                    : null),
          )
        : currentLoc!;

    final sent = await _sendPing(locToSend, siteId: siteId);
    if (sent && trackingRepo != null && pendingRecords.isNotEmpty) {
      for (final record in pendingRecords) {
        await trackingRepo.markLocationSynced(record.id);
      }
    }
    return sent;
  }

  /// Checks local SQLite for unsynced location records (e.g. stored before the
  /// 5-minute interval elapsed) and sends the latest one to POST /attendance/pings
  /// before clock-out closes the active session.
  Future<bool> flushPendingPings({String? siteId}) async {
    final trackingRepo = _openTrackingRepo();
    if (trackingRepo == null) return false;

    try {
      final pendingRecords = await trackingRepo.getPendingLocations(limit: 50);
      if (pendingRecords.isEmpty) return false;
      developer.log(
        '📤 Flushing ${pendingRecords.length} pending local location record(s) before checkout.',
        name: 'LocationTracking',
      );
      return await _sendAndMarkPending(
        trackingRepo,
        pendingRecords,
        siteId: siteId,
      );
    } catch (e) {
      developer.log(
        'Pending ping flush notice: $e',
        name: 'LocationTracking',
      );
      return false;
    }
  }

  /// Checks local storage and GPS position.
  /// 1. Stationary hold: If movement < 20m, holds duplicate pings and DB inserts.
  /// 2. If moving, stores coordinates into local DB until the 5-minute interval arrives.
  /// 3. When the 5-minute interval arrives, sends ONE ping to the API and marks pending records synced.
  Future<void> checkAndSendPing() async {
    final activityId =
        _status.activityId ??
        HiveStorage.getString(StorageKeys.activeTrackingActivityId);
    final siteId =
        _status.siteId ?? HiveStorage.getString(StorageKeys.activeTrackingSiteId);
    final sessionId = _status.sessionId ??
        HiveStorage.getString(StorageKeys.activeTrackingSessionId);
    // siteId is optional — allow pings while tracking / with a session (daily duty).
    final hasContext = (activityId != null && activityId.isNotEmpty) ||
        (siteId != null && siteId.isNotEmpty) ||
        (sessionId != null && sessionId.isNotEmpty) ||
        _status.isTracking ||
        (HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false);
    if (!hasContext) {
      if (!_status.isTracking) _pingTimer?.cancel();
      return;
    }

    try {
      final trackingRepo = _openTrackingRepo();

      // 1. Capture current GPS fix
      final currentLoc = await LocationService.getCurrentLocation();
      final now = DateTime.now();

      // 2. Stationary hold detection (< 20m movement)
      final lastLoc = _status.lastPingLocation;
      final double distance = lastLoc != null
          ? LocationService.calculateDistance(
              lastLoc.latitude,
              lastLoc.longitude,
              currentLoc.latitude,
              currentLoc.longitude,
            )
          : double.infinity;

      final isStayingSameLocation = distance < holdDistanceThresholdMeters;

      if (isStayingSameLocation && lastLoc != null) {
        // User is staying in the same location and we already captured/sent >= 1 coordinate for it.
        developer.log(
          '⏸️ User staying at same location (${distance.toStringAsFixed(1)}m from last). Holding duplicate DB capture.',
          name: 'LocationTracking',
        );
        _updateStatus(
          _status.copyWith(
            isOnHold: true,
            distanceFromLastPing: distance,
            message: 'On Hold: Stationary at current location',
          ),
        );
        return;
      }

      // Movement detected: clear hold
      _updateStatus(
        _status.copyWith(isOnHold: false, distanceFromLastPing: distance),
      );

      // Store movement fix in local SQLite DB
      if (trackingRepo != null) {
        try {
          final rec = LocationRecord(
            id: const Uuid().v4(),
            employeeId: 'current_user',
            sessionId: activityId ?? siteId ?? 'duty_tracking',
            latitude: currentLoc.latitude,
            longitude: currentLoc.longitude,
            accuracy: currentLoc.accuracy,
            battery: 100,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: now,
            source: 'app_timer',
            syncStatus: 'pending',
          );
          await trackingRepo.insertLocationRecord(rec);
        } catch (_) {}
      }

      // 3. Rate-limit check: respect min interval (default 180s).
      final minInterval = minPingInterval;
      final lastPingTime = _status.lastPingTime;
      final bool canPingServer =
          lastPingTime == null || now.difference(lastPingTime) >= minInterval;

      if (!canPingServer) {
        final elapsedSec = now.difference(lastPingTime).inSeconds;
        developer.log(
          '⏳ Ping interval: ${elapsedSec}s elapsed since last ping (< ${minInterval.inSeconds}s). Coordinates stored locally.',
          name: 'LocationTracking',
        );
        return;
      }

      // 4. Interval reached: send ONE ping with the latest coordinate
      List<LocationRecord> pendingRecords = [];
      if (trackingRepo != null) {
        try {
          pendingRecords = await trackingRepo.getPendingLocations(limit: 50);
        } catch (_) {}
      }

      await _sendAndMarkPending(
        trackingRepo,
        pendingRecords,
        currentLoc: currentLoc,
        siteId: siteId,
      );
    } catch (e) {
      developer.log(
        'Error during location ping check: $e',
        name: 'LocationTracking',
      );
      _updateStatus(
        _status.copyWith(
          message: 'Ping error: ${e.toString().replaceAll('Exception: ', '')}',
        ),
      );
    }
  }

  /// Sends POST /api/attendance/pings (site-based; activity optional).
  Future<bool> _sendPing(LocationResult loc, {String? siteId}) async {
    final effectiveSiteId = siteId ??
        _status.siteId ??
        HiveStorage.getString(StorageKeys.activeTrackingSiteId);
    final trackingKey = _status.activityId ??
        HiveStorage.getString(StorageKeys.activeTrackingActivityId) ??
        effectiveSiteId ??
        'duty';

    if (mockPingSender != null) {
      final success = await mockPingSender!(trackingKey, loc);
      if (success) _recordSuccessfulPing(loc);
      return success;
    }

    const path = '/attendance/pings';
    // New API: pings body is `{ geo }` only (active session resolved server-side).
    final payload = {
      'geo': {
        'latitude': loc.latitude,
        'longitude': loc.longitude,
        'accuracy': loc.accuracy.round(),
        'capturedAt': DateTime.now().toUtc().toIso8601String(),
        if (loc.batteryPercent != null) 'batteryPercent': loc.batteryPercent,
      },
    };

    try {
      final response = await _dio.post(path, data: payload);
      final statusCode = response.statusCode ?? 200;

      if (statusCode == 200 || statusCode == 201) {
        _recordSuccessfulPing(loc);
        developer.log(
          '📍 Location ping sent successfully for $trackingKey [${loc.latitude}, ${loc.longitude}]',
          name: 'LocationTracking',
        );
        return true;
      } else if (statusCode == 429) {
        _backoffAfterRateLimit(trackingKey);
        return false;
      }
      return false;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      final body = e.response?.data?.toString() ?? '';

      if (statusCode == 429) {
        _backoffAfterRateLimit(trackingKey);
        return false;
      }

      if (statusCode == 422 && body.contains('stale')) {
        developer.log(
          '⚠️ Server rejected stale timestamp; marking synced so fresh fix can be captured.',
          name: 'LocationTracking',
        );
        return true;
      }
      developer.log(
        '❌ Location ping API error: ${e.message}',
        name: 'LocationTracking',
      );
      return false;
    } catch (e) {
      developer.log('❌ Location ping error: $e', name: 'LocationTracking');
      return false;
    }
  }

  void _backoffAfterRateLimit(String trackingKey) {
    final now = DateTime.now();
    developer.log(
      '⚠️ Location ping rate limited (429) for $trackingKey. Backing off ${minPingInterval.inSeconds}s.',
      name: 'LocationTracking',
    );
    _updateStatus(
      _status.copyWith(
        lastPingTime: now,
        message:
            'Rate-limited (429), waiting ${minPingInterval.inSeconds}s…',
      ),
    );
    NativeTrackingPlatform.syncNativeConfig(
      lastPingAtMs: now.millisecondsSinceEpoch,
    );
    // Restart timer on recommended interval so we don't hammer the API.
    _startTimer();
  }

  void _recordSuccessfulPing(LocationResult loc) {
    final newCount = _status.pingsSent + 1;
    final now = DateTime.now();

    _updateStatus(
      _status.copyWith(
        isOnHold: false,
        lastPingLocation: loc,
        lastPingTime: now,
        pingsSent: newCount,
        message:
            'Ping #$newCount sent at ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
      ),
    );

    // Save state in Hive
    HiveStorage.put(StorageKeys.activeTrackingLastLat, loc.latitude);
    HiveStorage.put(StorageKeys.activeTrackingLastLng, loc.longitude);
    HiveStorage.put(StorageKeys.activeTrackingLastPingTime, loc.capturedAt);
    HiveStorage.put(StorageKeys.activeTrackingPingCount, newCount);

    // Sync timestamp to native so Kotlin / Swift background timers count from this exact ping
    NativeTrackingPlatform.syncNativeConfig(
      lastPingAtMs: now.millisecondsSinceEpoch,
      isAppInForeground: true,
    );
  }

  void _updateStatus(LocationTrackingStatus newStatus) {
    _status = newStatus;
    if (!_statusController.isClosed) {
      _statusController.add(_status);
    }
  }
}
