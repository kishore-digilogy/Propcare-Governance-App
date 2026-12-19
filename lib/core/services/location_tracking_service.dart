import 'dart:async';
import 'dart:developer' as developer;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../../features/attendance/data/datasources/attendance_remote_datasource.dart';
import '../../features/tracking/data/db/app_database.dart';
import '../../features/tracking/data/models/tracking.dart';
import '../../features/tracking/data/repositories/tracking_repository.dart';
import '../../features/tracking/services/tracking/native_tracking_platform.dart';
import '../../features/tracking/services/tracking/tracking_platform.dart';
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
  final int? lastPingStatusCode;
  final bool? lastPingSucceeded;
  final String? lastPingResponse;
  final String message;

  const LocationTrackingStatus({
    this.isTracking = false,
    this.activityId,
    this.siteId,
    this.siteName,
    this.sessionId,
    this.isOnHold = false,
    this.lastPingLocation,
    this.lastPingTime,
    this.pingsSent = 0,
    this.distanceFromLastPing,
    this.lastPingStatusCode,
    this.lastPingSucceeded,
    this.lastPingResponse,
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
    int? lastPingStatusCode,
    bool? lastPingSucceeded,
    String? lastPingResponse,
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
      lastPingStatusCode: lastPingStatusCode ?? this.lastPingStatusCode,
      lastPingSucceeded: lastPingSucceeded ?? this.lastPingSucceeded,
      lastPingResponse: lastPingResponse ?? this.lastPingResponse,
      message: message ?? this.message,
    );
  }
}

class _BatchPingOutcome {
  final bool succeeded;
  final bool sessionClosed;
  final bool validationRejected;
  final bool rateLimited;
  final bool batchStartsTooSoon;
  final int? count;
  final DateTime? lastPingAtUtc;
  final int? serverTotalPingCount;

  const _BatchPingOutcome({
    required this.succeeded,
    this.sessionClosed = false,
    this.validationRejected = false,
    this.rateLimited = false,
    this.batchStartsTooSoon = false,
    this.count,
    this.lastPingAtUtc,
    this.serverTotalPingCount,
  });
}

/// Service that manages continuous GPS location pings while checked in.
///
/// Capture (SQLite): every ~15s OR move ≥ 50m OR GPS flip (skip if <10s AND <50m).
/// Accuracy: drop GPS-on samples with accuracy > 50m (check-in/out use attendance API).
/// Flush: unchanged — ~270s recommended / ≥180s min, or checkout; max 30 items.
/// Background: native Android/iOS foreground service continues capture while screen off.
class LocationTrackingService with WidgetsBindingObserver {
  LocationTrackingService._();
  static final LocationTrackingService instance = LocationTrackingService._();

  final Dio _dio = DioClient.instance;

  Timer? _pingTimer;
  StreamSubscription<Position>? _movementSub;
  bool _checkoutFlushInProgress = false;
  LocationTrackingStatus _status = const LocationTrackingStatus();
  LocationResult? _lastSampleLocation;
  DateTime? _lastSampleTime;
  DateTime? _sessionCheckInAt;
  DateTime? _lastServerPingAt;
  Map<String, dynamic>? _cachedDeviceInfo;
  bool _hasPendingNetworkRetry = false;
  bool _isCheckingPing = false;
  bool _isAppInForeground = true;

  final StreamController<LocationTrackingStatus> _statusController =
      StreamController<LocationTrackingStatus>.broadcast();

  Stream<LocationTrackingStatus> get statusStream => _statusController.stream;
  LocationTrackingStatus get currentStatus => _status;

  bool get isTracking => _status.isTracking;
  String? get activeActivityId => _status.activityId;
  String? get activeSiteId => _status.siteId;
  String? get activeSessionId => _status.sessionId;
  bool get isOnHold => _status.isOnHold;

  /// Movement threshold (meters). Store/trigger when moved ≥ this amount.
  static const double holdDistanceThresholdMeters = 50.0;

  /// Drop GPS-on samples worse than this (meters). Check-in/out are separate APIs.
  static const double maxAccuracyMetersForEnqueue = 50.0;

  /// Recommended flush interval from attendance API (270 seconds / ~4.5 min).
  static const Duration defaultPingInterval = Duration(seconds: 270);

  /// Minimum interval before another request is accepted (180 seconds).
  static const Duration defaultMinPingInterval = Duration(seconds: 180);

  /// Local GPS sampling cadence before batch flush (10–15s target).
  static const Duration defaultSampleInterval = Duration(seconds: 15);

  /// Minimum time gap between two queued points when stationary (10 seconds).
  static const Duration defaultBatchPointGap = Duration(seconds: 10);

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

  /// Test hook: treat the next ping POST as HTTP 429 rate-limited.
  static bool mockRateLimited = false;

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
      // Keep denser local capture (≤ default 10s); allow only stricter server gaps.
      final secs = batchPointGapSeconds < defaultBatchPointGap.inSeconds
          ? batchPointGapSeconds
          : defaultBatchPointGap.inSeconds;
      _batchPointGap = Duration(seconds: secs);
    }
    if (maxBatchItems != null && maxBatchItems > 0) {
      _maxBatchItems = maxBatchItems;
    }
    if (_status.isTracking && _isAppInForeground) {
      _startTimer();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppInForeground = true;
      NativeTrackingPlatform.setAppForeground(true);
      NativeTrackingPlatform.syncNativeConfig(
        lastPingAtMs: _status.lastPingTime?.millisecondsSinceEpoch,
        isAppInForeground: true,
      );
      unawaited(_reconcileActiveOnResume());
      // If duty tracking was restored before Activity was ready, start native FGS now.
      if (_status.isTracking) {
        final key = _status.activityId ??
            _status.sessionId ??
            _status.siteId ??
            'duty_tracking';
        unawaited(
          _ensureNativeForegroundTracking(
            sessionKey: key,
            siteId: _status.siteId,
          ),
        );
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Hand off cleanly to native Android/iOS background service — stop Flutter
      // timer & stream so Flutter and native never hit POST /attendance/pings together.
      _isAppInForeground = false;
      _pingTimer?.cancel();
      _pingTimer = null;
      _stopMovementStream();
      NativeTrackingPlatform.setAppForeground(false);
      NativeTrackingPlatform.syncNativeConfig(
        lastPingAtMs: _status.lastPingTime?.millisecondsSinceEpoch,
        isAppInForeground: false,
      );
    }
  }

  String _computeSessionKey({
    String? activityId,
    String? sessionId,
    String? siteId,
  }) {
    if (activityId != null && activityId.isNotEmpty) return activityId;
    if (sessionId != null && sessionId.isNotEmpty) return sessionId;
    if (siteId != null && siteId.isNotEmpty) return siteId;
    return 'duty_tracking';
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
        await _openTrackingRepo()?.clearAllPendingLocations(
          status: 'skipped_closed',
        );
        await NativeTrackingPlatform.clearPendingBackgroundPings();
        if (_status.isTracking) {
          await stopTracking();
        }
        return;
      }
      await HiveStorage.put(StorageKeys.isDutyCheckedIn, true);
      final checkInDt =
          DateTime.tryParse(active.checkInAt ?? '')?.toUtc();
      if (checkInDt != null) {
        _sessionCheckInAt = checkInDt;
      }
      final activeLastPingStr =
          active.session?['tracking']?['lastPingAt']?.toString() ??
          active.raw['lastPingAt']?.toString() ??
          active.checkInAt;
      final activeLastPingDt = DateTime.tryParse(activeLastPingStr ?? '')?.toUtc();
      if (activeLastPingDt != null &&
          (_lastServerPingAt == null ||
              activeLastPingDt.isAfter(_lastServerPingAt!))) {
        _lastServerPingAt = activeLastPingDt;
      }
      if (!_status.isTracking) {
        await startTracking(
          activityId: active.activityId,
          siteId: active.siteId,
          sessionId: active.sessionId,
          siteName: active.siteName ?? 'Field Duty',
          checkInAt: checkInDt,
          recommendedPingSeconds: active.recommendedPingSeconds,
          minPingIntervalSeconds: active.minPingIntervalSeconds,
        );
      } else {
        final activeKey = _computeSessionKey(
          activityId: active.activityId ?? _status.activityId,
          sessionId: active.sessionId ?? _status.sessionId,
          siteId: active.siteId ?? _status.siteId,
        );
        await _openTrackingRepo()?.pruneStalePendingLocations(
          activeSessionId: activeKey,
          minRecordedAt: _sessionCheckInAt,
        );
        _startTimer();
        _startMovementStream();
        unawaited(_ensureNativeForegroundTracking(
          sessionKey: activeKey,
          siteId: active.siteId ?? _status.siteId,
        ));
        _syncNativeTracking(
          activityId: activeKey,
          siteId: active.siteId ?? _status.siteId,
        );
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
        await _openTrackingRepo()?.clearAllPendingLocations(
          status: 'skipped_closed',
        );
        await NativeTrackingPlatform.clearPendingBackgroundPings();
        if (_status.isTracking) {
          await stopTracking();
        }
        return;
      }

      if (active.checkInAt != null && active.checkInAt!.isNotEmpty) {
        _sessionCheckInAt = DateTime.tryParse(active.checkInAt!)?.toUtc();
      }
      final initLastPingStr =
          active.session?['tracking']?['lastPingAt']?.toString() ??
          active.raw['lastPingAt']?.toString() ??
          active.checkInAt;
      final initLastPingDt = DateTime.tryParse(initLastPingStr ?? '')?.toUtc();
      if (initLastPingDt != null &&
          (_lastServerPingAt == null ||
              initLastPingDt.isAfter(_lastServerPingAt!))) {
        _lastServerPingAt = initLastPingDt;
      }
      final activeKey = _computeSessionKey(
        activityId: active.activityId,
        sessionId: active.sessionId,
        siteId: active.siteId,
      );
      await _openTrackingRepo()?.pruneStalePendingLocations(
        activeSessionId: activeKey,
        minRecordedAt: _sessionCheckInAt,
      );
      await NativeTrackingPlatform.clearPendingBackgroundPings(
        cutoffMs: _sessionCheckInAt?.millisecondsSinceEpoch,
        activeSessionId: activeKey,
      );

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
      _startMovementStream();
      unawaited(_ensureNativeForegroundTracking(
        sessionKey: trackingKey,
        siteId: savedSiteId,
      ));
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
    DateTime? checkInAt,
    LocationResult? initialLocation,
    int? recommendedPingSeconds,
    int? minPingIntervalSeconds,
  }) async {
    applyPingIntervals(
      recommendedSeconds: recommendedPingSeconds,
      minSeconds: minPingIntervalSeconds,
    );

    final trackingKey = _computeSessionKey(
      activityId: activityId,
      sessionId: sessionId,
      siteId: siteId,
    );

    final isNewSession =
        !_status.isTracking || _status.activityId != trackingKey;
    // If already tracking another session, stop previous first
    if (_status.isTracking && _status.activityId != trackingKey) {
      await stopTracking();
    }

    if (checkInAt != null) {
      _sessionCheckInAt = checkInAt.toUtc();
      _lastServerPingAt ??= _sessionCheckInAt;
    } else if (isNewSession) {
      _lastServerPingAt = null;
      _sessionCheckInAt = null;
    }

    // Clear stale pre-check-in / previous-session leftover points so old Dec samples never leak in
    try {
      await _openTrackingRepo()?.pruneStalePendingLocations(
        activeSessionId: trackingKey,
        minRecordedAt: _sessionCheckInAt,
      );
    } catch (_) {}
    if (isNewSession || _sessionCheckInAt != null) {
      unawaited(
        NativeTrackingPlatform.clearPendingBackgroundPings(
          cutoffMs: _sessionCheckInAt?.millisecondsSinceEpoch,
          activeSessionId: trackingKey,
        ),
      );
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
    _lastSampleTime = _lastServerPingAt?.toLocal() ??
        _sessionCheckInAt?.toLocal() ??
        (initialLocation != null ? DateTime.now() : null);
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
    unawaited(_ensureNativeForegroundTracking(
      sessionKey: trackingKey,
      siteId: siteId,
    ));
    _syncNativeTracking(activityId: trackingKey, siteId: siteId);
    developer.log(
      'Started location tracking for $trackingKey '
      '(sample ${defaultSampleInterval.inSeconds}s, flush ${pingInterval.inSeconds}s)',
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
    _sessionCheckInAt = null;
    _lastServerPingAt = null;

    final actId = _status.activityId;
    _syncNativeTracking(activityId: '', siteId: '');
    unawaited(NativeTrackingPlatform.stopForegroundTracking());
    unawaited(NativeTrackingPlatform.clearPendingBackgroundPings());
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
        isAppInForeground: _isAppInForeground,
      );
    } catch (_) {}
  }

  /// Starts the native Android/iOS foreground service so Bus/Car trips keep
  /// capturing while the screen is off. Flutter owns foreground enqueue/flush;
  /// native owns background buffer + flush when app is backgrounded.
  ///
  /// On real Android devices, starting FGS before Activity is resumed / without
  /// location permission can terminate the entire process — so we gate + retry.
  Future<void> _ensureNativeForegroundTracking({
    required String sessionKey,
    String? siteId,
  }) async {
    if (disableTimerForTesting) return;

    // Wait briefly for Activity resume after cold start (real-device crash fix).
    for (var i = 0; i < 10 && !_isAppInForeground; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!_isAppInForeground) {
      developer.log(
        'Skip native FGS (app not foreground) for $sessionKey',
        name: 'LocationTracking',
      );
      return;
    }

    // Android 14+: never invoke startForegroundService without location grant.
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever ||
            permission == LocationPermission.unableToDetermine) {
          developer.log(
            'Skip native FGS (no location permission) for $sessionKey',
            name: 'LocationTracking',
          );
          return;
        }
      } catch (_) {
        return;
      }
    }

    try {
      final started = await NativeTrackingPlatform.startForegroundTracking(
        TrackingConfig(
          sessionId: sessionKey,
          employeeId: HiveStorage.userId ?? 'current_user',
          platform: defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
          intervalMs: defaultSampleInterval.inMilliseconds,
          distanceFilterMeters: holdDistanceThresholdMeters,
          activityId: sessionKey,
          siteId: siteId,
          baseUrl: AppConfig.baseUrl,
          sessionCookie: HiveStorage.getString(StorageKeys.sessionCookie),
          csrfToken: HiveStorage.getString(StorageKeys.csrfToken),
          authToken: HiveStorage.getString(StorageKeys.authToken),
          origin: AppConfig.appOrigin,
        ),
      );
      developer.log(
        started
            ? 'Native foreground tracking started for $sessionKey'
            : 'Native foreground tracking did not start for $sessionKey',
        name: 'LocationTracking',
      );
    } catch (e) {
      developer.log(
        'Native foreground tracking start failed: $e',
        name: 'LocationTracking',
      );
    }
  }

  void _startTimer() {
    _pingTimer?.cancel();
    if (disableTimerForTesting || !_isAppInForeground) return;
    _pingTimer = Timer.periodic(
      defaultSampleInterval,
      (_) => checkAndSendPing(),
    );
  }

  /// Subscribes to a Geolocator position stream that fires only when the
  /// device has moved ≥ [holdDistanceThresholdMeters] metres.
  /// On each movement event we immediately attempt a local sample (flush still
  /// rate-limited inside [checkAndSendPing]).
  void _startMovementStream() {
    if (disableTimerForTesting || !_isAppInForeground) return;
    _movementSub?.cancel();
    try {
      _movementSub =
          Geolocator.getPositionStream(
            locationSettings: LocationSettings(
              accuracy: LocationAccuracy.best,
              distanceFilter: holdDistanceThresholdMeters
                  .toInt(), // fire on ≥ 50m
            ),
          ).listen(
            (position) {
              developer.log(
                '🚶 Movement detected (≥${holdDistanceThresholdMeters.toStringAsFixed(0)}m). Triggering sample check.',
                name: 'LocationTracking',
              );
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
    final hasRecordCoords =
        record.latitude.isFinite &&
        record.longitude.isFinite &&
        (record.latitude != 0.0 || record.longitude != 0.0);
    final lat = hasRecordCoords ? record.latitude : fallbackLat;
    final lng = hasRecordCoords ? record.longitude : fallbackLng;
    final hasValidCoords =
        lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        (lat != 0.0 || lng != 0.0);

    if (!record.gpsEnabled || !hasValidCoords) {
      return {
        'gpsEnabled': false,
        'geo': {
          if (hasValidCoords) 'latitude': lat,
          if (hasValidCoords) 'longitude': lng,
          'capturedAt': capturedIso,
          if (record.battery > 0) 'batteryPercent': record.battery,
          'locationPermission':
              record.gpsEnabled ? 'gps_off' : record.locationPermission,
        },
      };
    }

    final safeAccuracy =
        record.accuracy.isFinite && record.accuracy > 0 ? record.accuracy : 1.0;
    return {
      'gpsEnabled': true,
      'geo': {
        'latitude': lat,
        'longitude': lng,
        'accuracy': safeAccuracy,
        'capturedAt': capturedIso,
        if (record.battery > 0) 'batteryPercent': record.battery,
        'mockLocation': record.mockLocation,
        'locationPermission': record.locationPermission,
      },
    };
  }

  /// Enforces backend Pings rules before uploading:
  /// 1. Skip items from older sessions or <= server `lastPingAt` / before checkIn.
  /// 2. Enforce >= 10s (`batchPointGap`) or >= 50m movement (or GPS state flip) between items.
  /// 3. Cap each request to `_maxBatchItems` (30).
  ({
    List<LocationRecord> toSend,
    List<LocationRecord> toSkipStale,
    List<LocationRecord> toSkipTooClose,
  }) _selectBatchRecords(
    List<LocationRecord> pendingRecords, {
    required String activeSessionKey,
  }) {
    final toSend = <LocationRecord>[];
    final toSkipStale = <LocationRecord>[];
    final toSkipTooClose = <LocationRecord>[];
    LocationRecord? lastAccepted;

    for (final rec in pendingRecords) {
      if (toSend.length >= _maxBatchItems) break;

      final recUtc = rec.recordedAt.toUtc();
      final wrongSession =
          rec.sessionId.isNotEmpty && rec.sessionId != activeSessionKey;
      final beforeCheckIn =
          _sessionCheckInAt != null && recUtc.isBefore(_sessionCheckInAt!);
      final serverAnchorUtc = _lastServerPingAt ?? _sessionCheckInAt;
      final alreadyAckedByServer =
          serverAnchorUtc != null && !recUtc.isAfter(serverAnchorUtc);

      if (wrongSession || beforeCheckIn || alreadyAckedByServer) {
        toSkipStale.add(rec);
        continue;
      }

      // Server requires batch to start >= ~30s by capturedAt after server lastPingAt.
      if (lastAccepted == null &&
          serverAnchorUtc != null &&
          batchPointGap > Duration.zero &&
          recUtc.difference(serverAnchorUtc) < batchPointGap) {
        toSkipTooClose.add(rec);
        continue;
      }

      if (lastAccepted != null && batchPointGap > Duration.zero) {
        final timeDiff = rec.recordedAt.difference(lastAccepted.recordedAt);
        final gpsChanged = rec.gpsEnabled != lastAccepted.gpsEnabled;
        var movedMeters = 0.0;
        if (rec.gpsEnabled &&
            lastAccepted.gpsEnabled &&
            (rec.latitude != 0.0 || rec.longitude != 0.0) &&
            (lastAccepted.latitude != 0.0 || lastAccepted.longitude != 0.0)) {
          movedMeters = LocationService.calculateDistance(
            lastAccepted.latitude,
            lastAccepted.longitude,
            rec.latitude,
            rec.longitude,
          );
        }

        if (!gpsChanged &&
            timeDiff < batchPointGap &&
            movedMeters < holdDistanceThresholdMeters) {
          toSkipTooClose.add(rec);
          continue;
        }
      }

      toSend.add(rec);
      lastAccepted = rec;
    }

    return (
      toSend: toSend,
      toSkipStale: toSkipStale,
      toSkipTooClose: toSkipTooClose,
    );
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
    bool isCheckoutFlush = false,
  }) async {
    if (pendingRecords.isEmpty) return false;

    final effectiveSiteId = siteId ??
        _status.siteId ??
        HiveStorage.getString(StorageKeys.activeTrackingSiteId);
    final trackingKey = _status.activityId ??
        _computeSessionKey(
          activityId: HiveStorage.getString(StorageKeys.activeTrackingActivityId),
          sessionId: _status.sessionId ??
              HiveStorage.getString(StorageKeys.activeTrackingSessionId),
          siteId: effectiveSiteId,
        );

    final selection = _selectBatchRecords(
      pendingRecords,
      activeSessionKey: trackingKey,
    );

    if (trackingRepo != null) {
      for (final stale in selection.toSkipStale) {
        await trackingRepo.markLocationSynced(stale.id, status: 'skipped_stale');
      }
      for (final closeRec in selection.toSkipTooClose) {
        await trackingRepo.markLocationSynced(
          closeRec.id,
          status: 'skipped_close',
        );
      }
    }

    final recordsToSend = selection.toSend;
    if (recordsToSend.isEmpty) return false;

    final prevLoc = _resolveLastKnownLocation();
    var fallbackLat = prevLoc?.latitude;
    var fallbackLng = prevLoc?.longitude;
    final items = <Map<String, dynamic>>[];
    for (final record in recordsToSend) {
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

    late final _BatchPingOutcome outcome;

    if (mockRateLimited) {
      outcome = const _BatchPingOutcome(succeeded: false, rateLimited: true);
    } else if (mockBatchPingSender != null) {
      final ok = await mockBatchPingSender!(payload);
      outcome = _BatchPingOutcome(succeeded: ok);
    } else if (mockPingSender != null) {
      final lastRec = recordsToSend.last;
      final loc = LocationResult(
        latitude: lastRec.latitude,
        longitude: lastRec.longitude,
        accuracy: lastRec.accuracy,
        capturedAt: lastRec.recordedAt.toUtc().toIso8601String(),
        batteryPercent: lastRec.battery > 0 ? lastRec.battery : null,
        isMock: lastRec.mockLocation,
      );
      final ok = await mockPingSender!(trackingKey, loc);
      outcome = _BatchPingOutcome(succeeded: ok);
    } else {
      outcome = await _postBatchPayload(
        payload,
        trackingKey: trackingKey,
      );
    }

    if (outcome.sessionClosed) {
      _hasPendingNetworkRetry = false;
      await trackingRepo?.clearAllPendingLocations(status: 'skipped_closed');
      await NativeTrackingPlatform.clearPendingBackgroundPings();
      unawaited(stopTracking());
      return true;
    }

    if (outcome.succeeded) {
      _hasPendingNetworkRetry = false;
      final cutoffUtc =
          outcome.lastPingAtUtc ?? recordsToSend.last.recordedAt.toUtc();
      _lastServerPingAt = cutoffUtc;

      if (trackingRepo != null) {
        for (final record in recordsToSend) {
          await trackingRepo.markLocationSynced(record.id);
        }
        await trackingRepo.markLocationsBeforeCutoff(
          cutoffUtc,
          sessionId: trackingKey,
          status: 'synced',
        );
      }

      unawaited(
        NativeTrackingPlatform.clearPendingBackgroundPings(
          cutoffMs: cutoffUtc.millisecondsSinceEpoch,
          activeSessionId: trackingKey,
        ),
      );

      if (outcome.count == 0) {
        // Backend rule: count == 0 means all points were skipped (stale).
        // Buffer up to lastPingAt is cleared, and no 180s backoff is applied.
        _updateStatus(
          _status.copyWith(
            isOnHold: false,
            lastPingTime: null,
            message: 'Stale points cleared up to server lastPingAt',
          ),
        );
        NativeTrackingPlatform.syncNativeConfig(
          lastPingAtMs: 0,
          isAppInForeground: true,
        );
      } else {
        _recordSuccessfulBatch(
          recordsToSend,
          serverTotalPingCount: outcome.serverTotalPingCount,
        );
      }
      return true;
    }

    if (outcome.validationRejected) {
      // Backend rule (422): never keep resending the same rejected/stale batch endlessly.
      _hasPendingNetworkRetry = false;
      if (trackingRepo != null) {
        for (final record in recordsToSend) {
          await trackingRepo.markLocationSynced(
            record.id,
            status: 'rejected_422',
          );
        }
        if (outcome.lastPingAtUtc != null) {
          await trackingRepo.markLocationsBeforeCutoff(
            outcome.lastPingAtUtc!,
            sessionId: trackingKey,
            status: 'skipped_stale',
          );
        }
      }
      if (outcome.lastPingAtUtc != null) {
        _lastServerPingAt = outcome.lastPingAtUtc;
        unawaited(
          NativeTrackingPlatform.clearPendingBackgroundPings(
            cutoffMs: outcome.lastPingAtUtc!.millisecondsSinceEpoch,
            activeSessionId: trackingKey,
          ),
        );
      }
      return false;
    }

    if (outcome.batchStartsTooSoon) {
      // Server rejected leading item(s) for starting < 30s after lastPingAt.
      // Skip the conflicting head item so remaining spaced items can upload cleanly.
      final headUtc = recordsToSend.first.recordedAt.toUtc();
      final newAnchor = outcome.lastPingAtUtc ?? headUtc;
      _lastServerPingAt = newAnchor;
      if (trackingRepo != null) {
        await trackingRepo.markLocationSynced(
          recordsToSend.first.id,
          status: 'skipped_too_soon',
        );
        if (outcome.lastPingAtUtc != null) {
          await trackingRepo.markLocationsBeforeCutoff(
            outcome.lastPingAtUtc!,
            sessionId: trackingKey,
            status: 'skipped_stale',
          );
        }
      }
      unawaited(
        NativeTrackingPlatform.clearPendingBackgroundPings(
          cutoffMs: newAnchor.millisecondsSinceEpoch,
          activeSessionId: trackingKey,
        ),
      );
      _hasPendingNetworkRetry = true;
      return false;
    }

    if (outcome.rateLimited && isCheckoutFlush) {
      // 429 means the server already has a recent ping. Checkout POST still
      // sends the final GPS, so drop leftover pending points and stop retrying.
      if (outcome.lastPingAtUtc != null) {
        _lastServerPingAt = outcome.lastPingAtUtc;
      }
      if (trackingRepo != null) {
        for (final record in recordsToSend) {
          await trackingRepo.markLocationSynced(
            record.id,
            status: 'skipped_rate_limited',
          );
        }
        await trackingRepo.clearAllPendingLocations(
          status: 'skipped_rate_limited',
        );
      }
      await NativeTrackingPlatform.clearPendingBackgroundPings();
      _hasPendingNetworkRetry = false;
      return true;
    }

    // Transient / 429 / offline failure: keep valid current-session records locally,
    // but prune anything <= server lastPingAt if provided.
    if (outcome.lastPingAtUtc != null) {
      _lastServerPingAt = outcome.lastPingAtUtc;
      await trackingRepo?.markLocationsBeforeCutoff(
        outcome.lastPingAtUtc!,
        sessionId: trackingKey,
        status: 'skipped_stale',
      );
      unawaited(
        NativeTrackingPlatform.clearPendingBackgroundPings(
          cutoffMs: outcome.lastPingAtUtc!.millisecondsSinceEpoch,
          activeSessionId: trackingKey,
        ),
      );
    }
    _hasPendingNetworkRetry = true;
    return false;
  }

  /// Drains offline/background pings stored natively by Kotlin/Swift into
  /// Flutter's durable SQLite queue before removing them from native prefs.
  Future<void> _ingestNativeBackgroundPings(
    TrackingRepository trackingRepo,
  ) async {
    try {
      final rawItems = await NativeTrackingPlatform.drainBackgroundPings();
      if (rawItems.isEmpty) return;

      final sessionKey = _status.activityId ??
          _computeSessionKey(
            activityId: HiveStorage.getString(StorageKeys.activeTrackingActivityId),
            sessionId: _status.sessionId ??
                HiveStorage.getString(StorageKeys.activeTrackingSessionId),
            siteId: _status.siteId ??
                HiveStorage.getString(StorageKeys.activeTrackingSiteId),
          );
      final fallbackLoc = _resolveLastKnownLocation();
      final ackIds = <String>[];
      final allowedSessions = <String>{
        sessionKey,
        if (_status.sessionId != null && _status.sessionId!.isNotEmpty)
          _status.sessionId!,
        if (_status.siteId != null && _status.siteId!.isNotEmpty)
          _status.siteId!,
      };
      try {
        final storedSid =
            HiveStorage.getString(StorageKeys.activeTrackingSessionId);
        if (storedSid != null && storedSid.isNotEmpty) {
          allowedSessions.add(storedSid);
        }
      } catch (_) {}

      for (final raw in rawItems) {
        final itemId = raw['id']?.toString();
        final rawGeo = raw['geo'];
        if (rawGeo is! Map) {
          if (itemId != null && itemId.isNotEmpty) ackIds.add(itemId);
          continue;
        }
        final itemSession = raw['sessionId']?.toString();
        if (itemSession != null &&
            itemSession.isNotEmpty &&
            !allowedSessions.contains(itemSession) &&
            !itemSession.startsWith('sess-')) {
          if (itemId != null && itemId.isNotEmpty) ackIds.add(itemId);
          continue;
        }

        final geo = Map<String, dynamic>.from(rawGeo);
        final parsedAt =
            DateTime.tryParse(geo['capturedAt']?.toString() ?? '')?.toUtc();
        if (parsedAt != null) {
          if (_sessionCheckInAt != null &&
              parsedAt.isBefore(_sessionCheckInAt!)) {
            if (itemId != null && itemId.isNotEmpty) ackIds.add(itemId);
            continue;
          }
          if (_lastServerPingAt != null &&
              !parsedAt.isAfter(_lastServerPingAt!)) {
            if (itemId != null && itemId.isNotEmpty) ackIds.add(itemId);
            continue;
          }
        }

        final gpsEnabled = raw['gpsEnabled'] != false;
        final lat = (geo['latitude'] as num?)?.toDouble() ??
            fallbackLoc?.latitude ??
            0.0;
        final lng = (geo['longitude'] as num?)?.toDouble() ??
            fallbackLoc?.longitude ??
            0.0;
        final accuracy = (geo['accuracy'] as num?)?.toDouble() ??
            fallbackLoc?.accuracy ??
            0.0;
        final battery = (geo['batteryPercent'] as num?)?.toInt() ?? 100;
        final capturedAt = parsedAt?.toLocal() ?? DateTime.now();
        final mockLoc = geo['mockLocation'] == true;
        final perm = geo['locationPermission']?.toString() ??
            (gpsEnabled ? 'granted' : 'gps_off');
        final recordId = (itemId != null && itemId.isNotEmpty)
            ? itemId
            : const Uuid().v4();

        await trackingRepo.insertLocationRecord(
          LocationRecord(
            id: recordId,
            employeeId: 'current_user',
            sessionId: sessionKey,
            latitude: lat,
            longitude: lng,
            accuracy: accuracy,
            battery: battery,
            platform: 'native_bg',
            movementStatus:
                gpsEnabled ? MovementStatus.moving : MovementStatus.unknown,
            recordedAt: capturedAt,
            source: gpsEnabled ? 'native_bg' : 'native_bg_gps_off',
            syncStatus: 'pending',
            gpsEnabled: gpsEnabled,
            mockLocation: mockLoc,
            locationPermission: perm,
          ),
        );
        if (itemId != null && itemId.isNotEmpty) {
          ackIds.add(itemId);
        }
      }

      if (ackIds.isNotEmpty) {
        await NativeTrackingPlatform.ackBackgroundPings(ackIds);
      }
    } catch (e) {
      developer.log(
        'Native background ping ingest notice: $e',
        name: 'LocationTracking',
      );
    }
  }

  void _logPingOutcome({
    required int? statusCode,
    required bool succeeded,
    required int itemCount,
    required String trackingKey,
    required String reason,
    Object? responseBody,
  }) {
    final bodyText = responseBody?.toString() ?? '';
    _updateStatus(
      _status.copyWith(
        lastPingStatusCode: statusCode,
        lastPingSucceeded: succeeded,
        lastPingResponse: bodyText,
      ),
    );
    final statusLabel = statusCode != null ? 'HTTP $statusCode' : 'NO RESPONSE';
    final banner = succeeded
        ? '✅ PINGS API SUCCESS ($statusLabel | $reason)'
        : '❌ PINGS API FAILED ($statusLabel | $reason)';
    final sep = '────────────────────────────────────────';
    debugPrint(sep);
    debugPrint(banner);
    debugPrint('  Key   : $trackingKey | Sent: $itemCount item(s)');
    debugPrint('  Body  : $bodyText');
    debugPrint(sep);
  }

  DateTime? _parseServerLastPingAt(dynamic rawData) {
    if (rawData is! Map) return null;
    final top = rawData['lastPingAt']?.toString();
    final nested = (rawData['tracking'] is Map)
        ? (rawData['tracking'] as Map)['lastPingAt']?.toString()
        : null;
    return DateTime.tryParse(top ?? nested ?? '')?.toUtc();
  }

  Future<_BatchPingOutcome> _postBatchPayload(
    Map<String, dynamic> payload, {
    required String trackingKey,
  }) async {
    const path = '/attendance/pings';
    final itemCount = (payload['items'] as List?)?.length ?? 0;
    debugPrint(
      '📤 [PING REQUEST] POST /api/attendance/pings | items=$itemCount | key=$trackingKey',
    );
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
      final parsedLastPingAt = _parseServerLastPingAt(response.data);

      if (statusCode == 200 || statusCode == 201) {
        int? savedCount;
        int? serverTotalPingCount;
        if (response.data is Map) {
          final data = Map<String, dynamic>.from(response.data as Map);
          savedCount = (data['count'] as num?)?.toInt();
          applyPingIntervals(
            recommendedSeconds: (data['recommendedPingSeconds'] as num?)?.toInt(),
            minSeconds: (data['minPingIntervalSeconds'] as num?)?.toInt(),
            batchPointGapSeconds: (data['batchPointGapSeconds'] as num?)?.toInt(),
            maxBatchItems: (data['maxBatchItems'] as num?)?.toInt(),
          );
          if (data['tracking'] is Map) {
            final tracking = Map<String, dynamic>.from(data['tracking'] as Map);
            final cnt = tracking['pingCount'];
            if (cnt is num) serverTotalPingCount = cnt.toInt();
          }
        }
        _logPingOutcome(
          statusCode: statusCode,
          succeeded: true,
          itemCount: itemCount,
          trackingKey: trackingKey,
          reason: savedCount == 0 ? 'OK_ALL_SKIPPED' : 'OK',
          responseBody: response.data,
        );
        return _BatchPingOutcome(
          succeeded: true,
          count: savedCount,
          lastPingAtUtc: parsedLastPingAt,
          serverTotalPingCount: serverTotalPingCount,
        );
      } else if (statusCode == 429) {
        final bodyStr = (response.data?.toString() ?? '').toLowerCase();
        final isBatchTooSoon = bodyStr.contains('starts too soon') ||
            (bodyStr.contains('too soon') && bodyStr.contains('capturedat'));
        _logPingOutcome(
          statusCode: statusCode,
          succeeded: false,
          itemCount: itemCount,
          trackingKey: trackingKey,
          reason: isBatchTooSoon ? 'BATCH_TOO_SOON_30S' : 'RATE_LIMITED',
          responseBody: response.data,
        );
        if (!isBatchTooSoon && !_checkoutFlushInProgress) {
          _backoffAfterRateLimit(trackingKey);
        }
        return _BatchPingOutcome(
          succeeded: false,
          rateLimited: true,
          batchStartsTooSoon: isBatchTooSoon,
          lastPingAtUtc: parsedLastPingAt,
        );
      }
      _logPingOutcome(
        statusCode: statusCode,
        succeeded: false,
        itemCount: itemCount,
        trackingKey: trackingKey,
        reason: 'UNEXPECTED_STATUS',
        responseBody: response.data,
      );
      return _BatchPingOutcome(
        succeeded: false,
        lastPingAtUtc: parsedLastPingAt,
      );
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      final rawData = e.response?.data;
      final parsedLastPingAt = _parseServerLastPingAt(rawData);

      if (statusCode == 409) {
        _logPingOutcome(
          statusCode: statusCode,
          succeeded: false,
          itemCount: itemCount,
          trackingKey: trackingKey,
          reason: 'NO_OPEN_SESSION_409',
          responseBody: rawData ?? e.message,
        );
        return _BatchPingOutcome(
          succeeded: false,
          sessionClosed: true,
          lastPingAtUtc: parsedLastPingAt,
        );
      }

      if (statusCode == 422) {
        _logPingOutcome(
          statusCode: statusCode,
          succeeded: false,
          itemCount: itemCount,
          trackingKey: trackingKey,
          reason: 'VALIDATION_OR_STALE_422',
          responseBody: rawData ?? e.message,
        );
        return _BatchPingOutcome(
          succeeded: false,
          validationRejected: true,
          lastPingAtUtc: parsedLastPingAt,
        );
      }

      if (statusCode == 429) {
        final bodyStr = (rawData?.toString() ?? '').toLowerCase();
        final isBatchTooSoon = bodyStr.contains('starts too soon') ||
            (bodyStr.contains('too soon') && bodyStr.contains('capturedat'));
        _logPingOutcome(
          statusCode: statusCode,
          succeeded: false,
          itemCount: itemCount,
          trackingKey: trackingKey,
          reason: isBatchTooSoon ? 'BATCH_TOO_SOON_30S' : 'RATE_LIMITED',
          responseBody: rawData ?? e.message,
        );
        if (!isBatchTooSoon && !_checkoutFlushInProgress) {
          _backoffAfterRateLimit(trackingKey);
        }
        return _BatchPingOutcome(
          succeeded: false,
          rateLimited: true,
          batchStartsTooSoon: isBatchTooSoon,
          lastPingAtUtc: parsedLastPingAt,
        );
      }

      _logPingOutcome(
        statusCode: statusCode,
        succeeded: false,
        itemCount: itemCount,
        trackingKey: trackingKey,
        reason: 'DIO_ERROR:${e.type.name}',
        responseBody: rawData ?? e.message,
      );
      return _BatchPingOutcome(
        succeeded: false,
        lastPingAtUtc: parsedLastPingAt,
      );
    } catch (e) {
      _logPingOutcome(
        statusCode: null,
        succeeded: false,
        itemCount: itemCount,
        trackingKey: trackingKey,
        reason: 'EXCEPTION',
        responseBody: e.toString(),
      );
      return const _BatchPingOutcome(succeeded: false);
    }
  }

  /// Checks local SQLite (and drains native background queue) for unsynced
  /// location records and sends them as an array to POST /attendance/pings.
  Future<bool> flushPendingPings({String? siteId}) async {
    final trackingRepo = _openTrackingRepo();
    if (trackingRepo == null) return false;

    try {
      await _ingestNativeBackgroundPings(trackingRepo);
      final pendingRecords =
          await trackingRepo.getPendingLocations(limit: _maxBatchItems * 3);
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

  /// Strictly flushes ALL locally cached (SQLite + native background) location
  /// records to POST /attendance/pings before allowing Clock Out to proceed.
  ///
  /// Throws an [Exception] if offline or any batch fails to upload so Clock Out
  /// is blocked and no unsent location data is erased.
  Future<void> ensureAllPendingPingsSyncedForCheckout({String? siteId}) async {
    final trackingRepo = _openTrackingRepo();
    if (trackingRepo == null) {
      throw Exception(
        'Local location cache is unavailable. Please retry Check Out.',
      );
    }

    await _ingestNativeBackgroundPings(trackingRepo);

    _checkoutFlushInProgress = true;
    try {
      var loops = 0;
      while (true) {
        loops++;
        if (loops > 20) {
          throw Exception(
            'Unable to finish sending cached location points. Please try Check Out again.',
          );
        }

        final pendingRecords =
            await trackingRepo.getPendingLocations(limit: _maxBatchItems * 3);
        if (pendingRecords.isEmpty) {
          return;
        }

        developer.log(
          '📤 Syncing ${pendingRecords.length} pending location record(s) before checkout...',
          name: 'LocationTracking',
        );
        final beforeCount = pendingRecords.length;
        final sent = await _flushBatchRecords(
          trackingRepo,
          pendingRecords,
          siteId: siteId,
          isCheckoutFlush: true,
        );
        final remainingCount =
            (await trackingRepo.getPendingLocations(limit: 1000)).length;
        if (remainingCount == 0) {
          return;
        }
        if (!sent) {
          if (remainingCount < beforeCount) {
            // Dropped a conflicting head item (e.g. "Batch starts too soon"); continue uploading rest.
            continue;
          }
          throw Exception(
            'Unable to send $remainingCount offline location point(s) to the server. '
            'Your location data is safely cached locally — please connect to the internet and try Check Out again.',
          );
        }
        if (remainingCount >= beforeCount) {
          throw Exception(
            'Unable to send $remainingCount offline location point(s) to the server. '
            'Please try Check Out again.',
          );
        }
      }
    } finally {
      _checkoutFlushInProgress = false;
    }
  }

  /// Samples GPS locally every ~15s (SQLite queue, including GPS-off heartbeats)
  /// and flushes queued points as an `items` array every ~270s (min 180s).
  Future<void> checkAndSendPing() async {
    // After clock-out, tracking is stopped — never capture or POST pings.
    if (!_status.isTracking) {
      _pingTimer?.cancel();
      _stopMovementStream();
      return;
    }

    // Strict ownership: when app is in background, native Kotlin/Swift owns pings.
    if (!_isAppInForeground) {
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

    if (_isCheckingPing) return;
    _isCheckingPing = true;
    try {
      final trackingRepo = _openTrackingRepo();
      if (trackingRepo != null) {
        await _ingestNativeBackgroundPings(trackingRepo);
      }
      final sample = await LocationService.captureSample();
      final now = DateTime.now();

      bool shouldEnqueue = true;
      double? distance;
      final compareLoc = _lastSampleLocation ?? _status.lastPingLocation;

      if (sample.gpsEnabled && sample.location != null) {
        final currentLoc = sample.location!;
        // Poor accuracy fixes pollute the trip trail — drop before SQLite insert.
        // Check-in / check-out still go through attendance APIs with their own geo.
        if (currentLoc.accuracy > maxAccuracyMetersForEnqueue) {
          developer.log(
            '⏭ Skipping inaccurate GPS sample '
            '(${currentLoc.accuracy.toStringAsFixed(1)}m > ${maxAccuracyMetersForEnqueue.toStringAsFixed(0)}m)',
            name: 'LocationTracking',
          );
          shouldEnqueue = false;
        } else {
          distance = compareLoc != null
              ? LocationService.calculateDistance(
                  compareLoc.latitude,
                  compareLoc.longitude,
                  currentLoc.latitude,
                  currentLoc.longitude,
                )
              : double.infinity;

          _updateStatus(
            _status.copyWith(isOnHold: false, distanceFromLastPing: distance),
          );
        }
      }

      // Capture samples (incl. stationary / GPS-off) unless sub-10s + <50m + GPS unchanged.
      final movedMeaningfully =
          distance != null && distance >= holdDistanceThresholdMeters;
      final gpsStateChanged = _status.lastPingLocation != null &&
          !sample.gpsEnabled;
      if (shouldEnqueue &&
          _lastSampleTime != null &&
          batchPointGap > Duration.zero &&
          now.difference(_lastSampleTime!) < batchPointGap &&
          !movedMeaningfully &&
          !gpsStateChanged) {
        shouldEnqueue = false;
      }

      LocationRecord? latestSampled;
      if (shouldEnqueue) {
        final rec = _recordFromSample(
          sample: sample,
          sessionKey: _status.activityId ??
              _computeSessionKey(
                activityId: activityId,
                sessionId: sessionId,
                siteId: siteId,
              ),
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
      final bool intervalElapsed =
          lastPingTime == null || now.difference(lastPingTime) >= pingInterval;
      final bool minIntervalElapsed =
          lastPingTime == null || now.difference(lastPingTime) >= minPingInterval;
      final bool canFlushNow =
          intervalElapsed || (_hasPendingNetworkRetry && minIntervalElapsed);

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
              await trackingRepo.getPendingLocations(limit: _maxBatchItems * 3);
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
    } finally {
      _isCheckingPing = false;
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
