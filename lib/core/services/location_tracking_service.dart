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
import 'device_info_service.dart';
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
  LocationResult? _lastSampleLocation;
  DateTime? _lastSampleTime;
  Map<String, dynamic>? _cachedDeviceInfo;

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

  /// Recommended flush interval from attendance API (270 seconds / ~4.5 min).
  static const Duration defaultPingInterval = Duration(seconds: 270);

  /// Minimum interval before another request is accepted (180 seconds).
  static const Duration defaultMinPingInterval = Duration(seconds: 180);

  /// Local GPS sampling cadence before batch flush (45 seconds, within 30-60s).
  static const Duration defaultSampleInterval = Duration(seconds: 45);

  /// Minimum time gap between two queued batch points (30 seconds).
  static const Duration defaultBatchPointGap = Duration(seconds: 30);

  /// Maximum items allowed per batch ping request (30).
  static const int defaultMaxBatchItems = 30;

  Duration _recommendedInterval = defaultPingInterval;
  Duration _minPingInterval = defaultMinPingInterval;
  Duration _batchPointGap = defaultBatchPointGap;
  int _maxBatchItems = defaultMaxBatchItems;

  /// Test hook to override flush interval during testing.
  static Duration? testPingInterval;

  /// Test hook to override minimum queued point gap during testing.
  static Duration? testBatchPointGap;

  /// Test hook to disable periodic timers during widget tests.
  static bool disableTimerForTesting = false;

  /// Test hook to mock per-location ping API call (legacy tests).
  static Future<bool> Function(String activityId, LocationResult loc)?
  mockPingSender;

  /// Test hook to capture exact batch JSON sent to POST /attendance/pings.
  static Future<bool> Function(Map<String, dynamic> payload)?
  mockBatchPingSender;

  /// Test hook to swap in an isolated in-memory database during unit tests.
  static AppDatabase? testDatabase;

  /// Test hook to inject device payload cleanly in unit tests.
  static Map<String, dynamic>? testDevicePayload;

  Duration get pingInterval => testPingInterval ?? _recommendedInterval;
  Duration get minPingInterval => testPingInterval ?? _minPingInterval;
  Duration get batchPointGap =>
      testBatchPointGap ??
      (testPingInterval != null ? Duration.zero : _batchPointGap);
  int get maxBatchItems => _maxBatchItems;

  /// Apply intervals returned by check-in / GET /attendance/active / POST pings.
  void applyPingIntervals({
    int? recommendedSeconds,
    int? minSeconds,
    int? batchPointGapSeconds,
    int? maxBatchItems,
  }) {
    if (recommendedSeconds != null && recommendedSeconds > 0) {
      _recommendedInterval = Duration(seconds: recommendedSeconds);
    }
    if (minSeconds != null && minSeconds > 0) {
      _minPingInterval = Duration(seconds: minSeconds);
    }
    if (batchPointGapSeconds != null && batchPointGapSeconds > 0) {
      _batchPointGap = Duration(seconds: batchPointGapSeconds);
    }
    if (maxBatchItems != null && maxBatchItems > 0) {
      _maxBatchItems = maxBatchItems;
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
      NativeTrackingPlatform.syncNativeConfig(
        baseUrl: AppConfig.baseUrl,
        origin: AppConfig.appOrigin,
      );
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
      } else {
        final startStr = HiveStorage.getString(
          StorageKeys.activeTrackingStartTime,
        );
        if (startStr != null) {
          lastTime = DateTime.tryParse(startStr);
        }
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
          'Tracking started. Flushing every ${pingInterval.inSeconds}s.',
    );
    _lastSampleLocation = initialLocation;
    _lastSampleTime = initialLocation != null ? DateTime.now() : null;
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
    _lastSampleLocation = null;
    _lastSampleTime = null;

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
    _pingTimer = Timer.periodic(
      defaultSampleInterval,
      (_) => checkAndSendPing(),
    );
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

  Future<Map<String, dynamic>?> _getDevicePayload() async {
    if (testDevicePayload != null) return testDevicePayload;
    if (_cachedDeviceInfo != null) return _cachedDeviceInfo;
    try {
      _cachedDeviceInfo = await DeviceInfoService.buildDevicePayload();
    } catch (_) {
      return null;
    }
    return _cachedDeviceInfo;
  }

  /// Builds a single item object matching `{ gpsEnabled, geo }`.
  Map<String, dynamic> _buildPingItem(
    LocationRecord record, {
    double? fallbackLat,
    double? fallbackLng,
  }) {
    final capturedIso = record.recordedAt.toUtc().toIso8601String();
    final hasRecordCoords = record.latitude != 0.0 || record.longitude != 0.0;
    final lat = hasRecordCoords ? record.latitude : fallbackLat;
    final lng = hasRecordCoords ? record.longitude : fallbackLng;
    final hasValidCoords =
        lat != null && lng != null && (lat != 0.0 || lng != 0.0);

    if (!record.gpsEnabled) {
      return {
        'gpsEnabled': false,
        'geo': {
          if (hasValidCoords) 'latitude': lat,
          if (hasValidCoords) 'longitude': lng,
          'capturedAt': capturedIso,
          if (record.battery > 0) 'batteryPercent': record.battery,
          'locationPermission': record.locationPermission,
        },
      };
    }
    return {
      'gpsEnabled': true,
      'geo': {
        'latitude': record.latitude,
        'longitude': record.longitude,
        'accuracy': record.accuracy,
        'capturedAt': capturedIso,
        if (record.battery > 0) 'batteryPercent': record.battery,
        'mockLocation': record.mockLocation,
        'locationPermission': record.locationPermission,
      },
    };
  }

  LocationResult? _resolveLastKnownLocation() {
    if (_lastSampleLocation != null &&
        (_lastSampleLocation!.latitude != 0.0 ||
            _lastSampleLocation!.longitude != 0.0)) {
      return _lastSampleLocation;
    }
    if (_status.lastPingLocation != null &&
        (_status.lastPingLocation!.latitude != 0.0 ||
            _status.lastPingLocation!.longitude != 0.0)) {
      return _status.lastPingLocation;
    }
    try {
      final lastLat = HiveStorage.get<double>(StorageKeys.activeTrackingLastLat);
      final lastLng = HiveStorage.get<double>(StorageKeys.activeTrackingLastLng);
      if (lastLat != null &&
          lastLng != null &&
          (lastLat != 0.0 || lastLng != 0.0)) {
        return LocationResult(
          latitude: lastLat,
          longitude: lastLng,
          accuracy: 10.0,
          capturedAt: DateTime.now().toUtc().toIso8601String(),
        );
      }
    } catch (_) {
      // Hive might not be initialized in unit tests.
    }
    return null;
  }

  Future<bool> _flushBatchRecords(
    TrackingRepository? trackingRepo,
    List<LocationRecord> pendingRecords, {
    String? siteId,
  }) async {
    if (pendingRecords.isEmpty) return false;

    final effectiveSiteId = siteId ??
        _status.siteId ??
        HiveStorage.getString(StorageKeys.activeTrackingSiteId);
    final trackingKey = _status.activityId ??
        HiveStorage.getString(StorageKeys.activeTrackingActivityId) ??
        effectiveSiteId ??
        'duty';

    final prevLoc = _resolveLastKnownLocation();
    var fallbackLat = prevLoc?.latitude;
    var fallbackLng = prevLoc?.longitude;
    final items = <Map<String, dynamic>>[];
    for (final record in pendingRecords) {
      if (record.latitude != 0.0 || record.longitude != 0.0) {
        fallbackLat = record.latitude;
        fallbackLng = record.longitude;
      }
      items.add(
        _buildPingItem(
          record,
          fallbackLat: fallbackLat,
          fallbackLng: fallbackLng,
        ),
      );
    }

    final device = await _getDevicePayload();
    final payload = <String, dynamic>{
      if (device != null && device.isNotEmpty) 'device': device,
      'items': items,
    };

    var sent = false;
    int? serverTotalPingCount;

    if (mockBatchPingSender != null) {
      sent = await mockBatchPingSender!(payload);
    } else if (mockPingSender != null) {
      final lastRec = pendingRecords.last;
      final loc = LocationResult(
        latitude: lastRec.latitude,
        longitude: lastRec.longitude,
        accuracy: lastRec.accuracy,
        capturedAt: lastRec.recordedAt.toUtc().toIso8601String(),
        batteryPercent: lastRec.battery > 0 ? lastRec.battery : null,
        isMock: lastRec.mockLocation,
      );
      sent = await mockPingSender!(trackingKey, loc);
    } else {
      sent = await _postBatchPayload(
        payload,
        trackingKey: trackingKey,
        onServerTracking: (tracking) {
          final cnt = tracking['pingCount'];
          if (cnt is num) serverTotalPingCount = cnt.toInt();
        },
      );
    }

    if (sent) {
      if (trackingRepo != null) {
        for (final record in pendingRecords) {
          await trackingRepo.markLocationSynced(record.id);
        }
      }
      _recordSuccessfulBatch(
        pendingRecords,
        serverTotalPingCount: serverTotalPingCount,
      );
    }
    return sent;
  }

  Future<bool> _postBatchPayload(
    Map<String, dynamic> payload, {
    required String trackingKey,
    void Function(Map<String, dynamic> tracking)? onServerTracking,
  }) async {
    const path = '/attendance/pings';
    try {
      final response = await _dio.post(
        path,
        data: payload,
        options: Options(
          validateStatus: (s) =>
              s != null && ((s >= 200 && s < 400) || s == 429),
        ),
      );
      final statusCode = response.statusCode ?? 200;

      if (statusCode == 200 || statusCode == 201) {
        if (response.data is Map) {
          final data = Map<String, dynamic>.from(response.data as Map);
          applyPingIntervals(
            recommendedSeconds: (data['recommendedPingSeconds'] as num?)?.toInt(),
            minSeconds: (data['minPingIntervalSeconds'] as num?)?.toInt(),
            batchPointGapSeconds: (data['batchPointGapSeconds'] as num?)?.toInt(),
            maxBatchItems: (data['maxBatchItems'] as num?)?.toInt(),
          );
          if (data['tracking'] is Map) {
            onServerTracking?.call(
              Map<String, dynamic>.from(data['tracking'] as Map),
            );
          }
        }
        developer.log(
          '📍 Location batch ping (${(payload['items'] as List).length} item(s)) sent for $trackingKey',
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
          '⚠️ Server rejected stale timestamp; keeping queued items locally for next retry/clock-out.',
          name: 'LocationTracking',
        );
        return false;
      }
      developer.log(
        '❌ Location batch ping API error: ${e.message}',
        name: 'LocationTracking',
      );
      return false;
    } catch (e) {
      developer.log(
        '❌ Location batch ping error: $e',
        name: 'LocationTracking',
      );
      return false;
    }
  }

  /// Checks local SQLite for unsynced location records (e.g. sampled before the
  /// 4.5-min flush interval) and sends them as an array to POST /attendance/pings
  /// before clock-out closes the active session.
  Future<bool> flushPendingPings({String? siteId}) async {
    final trackingRepo = _openTrackingRepo();
    if (trackingRepo == null) return false;

    try {
      final pendingRecords =
          await trackingRepo.getPendingLocations(limit: _maxBatchItems);
      if (pendingRecords.isEmpty) return false;
      developer.log(
        '📤 Flushing ${pendingRecords.length} pending local record(s) before checkout.',
        name: 'LocationTracking',
      );
      return await _flushBatchRecords(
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

  /// Samples GPS locally every 30-60s (storing into local SQLite queue,
  /// including GPS-off heartbeats) and flushes queued points as an `items`
  /// array every ~270s (min 180s).
  Future<void> checkAndSendPing() async {
    // After clock-out, tracking is stopped — never capture or POST pings.
    if (!_status.isTracking) {
      _pingTimer?.cancel();
      _stopMovementStream();
      return;
    }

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
        (HiveStorage.get<bool>(StorageKeys.isDutyCheckedIn) ?? false);
    if (!hasContext) {
      _pingTimer?.cancel();
      return;
    }

    try {
      final trackingRepo = _openTrackingRepo();
      final sample = await LocationService.captureSample();
      final now = DateTime.now();

      bool shouldEnqueue = true;
      double? distance;

      if (sample.gpsEnabled && sample.location != null) {
        final currentLoc = sample.location!;
        final compareLoc = _lastSampleLocation ?? _status.lastPingLocation;
        distance = compareLoc != null
            ? LocationService.calculateDistance(
                compareLoc.latitude,
                compareLoc.longitude,
                currentLoc.latitude,
                currentLoc.longitude,
              )
            : double.infinity;

        final isStayingSameLocation = distance < holdDistanceThresholdMeters;
        if (isStayingSameLocation && compareLoc != null) {
          developer.log(
            '⏸️ User staying at same location (${distance.toStringAsFixed(1)}m). Holding duplicate DB sample.',
            name: 'LocationTracking',
          );
          _updateStatus(
            _status.copyWith(
              isOnHold: true,
              distanceFromLastPing: distance,
              message: 'On Hold: Stationary at current location',
            ),
          );
          shouldEnqueue = false;
        } else {
          _updateStatus(
            _status.copyWith(isOnHold: false, distanceFromLastPing: distance),
          );
        }
      }

      // Respect minimum gap between queued points when movement stream fires rapidly
      if (shouldEnqueue &&
          _lastSampleTime != null &&
          now.difference(_lastSampleTime!) < batchPointGap) {
        shouldEnqueue = false;
      }

      LocationRecord? latestSampled;
      if (shouldEnqueue) {
        final rec = _recordFromSample(
          sample: sample,
          sessionKey: activityId ?? siteId ?? sessionId ?? 'duty_tracking',
          now: now,
        );
        latestSampled = rec;

        _lastSampleTime = now;
        if (sample.gpsEnabled && sample.location != null) {
          _lastSampleLocation = sample.location;
          try {
            await HiveStorage.put(
              StorageKeys.activeTrackingLastLat,
              sample.location!.latitude,
            );
            await HiveStorage.put(
              StorageKeys.activeTrackingLastLng,
              sample.location!.longitude,
            );
          } catch (_) {}
        }

        if (trackingRepo != null) {
          try {
            await trackingRepo.insertLocationRecord(rec);
          } catch (_) {}
        }
      }

      // Check flush interval (~270s recommended, >= 180s minimum)
      final lastPingTime = _status.lastPingTime;
      final bool canFlushNow =
          lastPingTime == null || now.difference(lastPingTime) >= pingInterval;

      if (!canFlushNow) {
        final elapsedSec = now.difference(lastPingTime).inSeconds;
        developer.log(
          '⏳ Flush interval: ${elapsedSec}s elapsed (< ${pingInterval.inSeconds}s). Sample buffered locally.',
          name: 'LocationTracking',
        );
        return;
      }

      List<LocationRecord> pendingRecords = [];
      if (trackingRepo != null) {
        try {
          pendingRecords =
              await trackingRepo.getPendingLocations(limit: _maxBatchItems);
        } catch (_) {}
      }

      // Fallback when SQLite unavailable in a bare widget test & sample was not held
      if (pendingRecords.isEmpty && latestSampled != null) {
        pendingRecords = [latestSampled];
      }

      await _flushBatchRecords(
        trackingRepo,
        pendingRecords,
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

  LocationRecord _recordFromSample({
    required LocationSample sample,
    required String sessionKey,
    required DateTime now,
  }) {
    final loc = sample.location;
    final hasSampleCoords =
        loc != null && (loc.latitude != 0.0 || loc.longitude != 0.0);
    final prevLoc = hasSampleCoords ? null : _resolveLastKnownLocation();
    return LocationRecord(
      id: const Uuid().v4(),
      employeeId: 'current_user',
      sessionId: sessionKey,
      latitude: hasSampleCoords ? loc.latitude : (prevLoc?.latitude ?? 0.0),
      longitude: hasSampleCoords ? loc.longitude : (prevLoc?.longitude ?? 0.0),
      accuracy: loc?.accuracy ?? prevLoc?.accuracy ?? 0.0,
      battery: sample.batteryPercent ?? loc?.batteryPercent ?? 100,
      platform: 'app',
      movementStatus:
          sample.gpsEnabled ? MovementStatus.moving : MovementStatus.unknown,
      recordedAt: now,
      source: sample.gpsEnabled ? 'app_timer' : 'app_gps_off',
      syncStatus: 'pending',
      gpsEnabled: sample.gpsEnabled,
      mockLocation: loc?.isMock ?? false,
      locationPermission: sample.locationPermission,
    );
  }

  void _recordSuccessfulBatch(
    List<LocationRecord> records, {
    int? serverTotalPingCount,
  }) {
    final newCount = serverTotalPingCount ?? (_status.pingsSent + records.length);
    final now = DateTime.now();

    LocationResult? lastGpsLoc = _status.lastPingLocation;
    for (var i = records.length - 1; i >= 0; i--) {
      final r = records[i];
      if (r.gpsEnabled) {
        lastGpsLoc = LocationResult(
          latitude: r.latitude,
          longitude: r.longitude,
          accuracy: r.accuracy,
          capturedAt: r.recordedAt.toUtc().toIso8601String(),
          batteryPercent: r.battery > 0 ? r.battery : null,
          isMock: r.mockLocation,
        );
        break;
      }
    }

    _updateStatus(
      _status.copyWith(
        isOnHold: false,
        lastPingLocation: lastGpsLoc,
        lastPingTime: now,
        pingsSent: newCount,
        message:
            'Ping #$newCount (${records.length} queued) sent at ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
      ),
    );

    if (lastGpsLoc != null) {
      HiveStorage.put(StorageKeys.activeTrackingLastLat, lastGpsLoc.latitude);
      HiveStorage.put(StorageKeys.activeTrackingLastLng, lastGpsLoc.longitude);
      HiveStorage.put(
        StorageKeys.activeTrackingLastPingTime,
        lastGpsLoc.capturedAt,
      );
    }
    HiveStorage.put(StorageKeys.activeTrackingPingCount, newCount);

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
