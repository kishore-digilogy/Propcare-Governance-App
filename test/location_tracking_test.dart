import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:propcare_governance/core/services/location_service.dart';
import 'package:propcare_governance/core/services/location_tracking_service.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/core/storage/storage_keys.dart';
import 'package:propcare_governance/features/attendance/data/datasources/attendance_remote_datasource.dart';
import 'package:propcare_governance/features/attendance/data/models/attendance_site_model.dart';
import 'package:propcare_governance/features/attendance/data/models/site_activity_model.dart';
import 'package:propcare_governance/features/attendance/presentation/bloc/attendance_bloc.dart';
import 'package:propcare_governance/features/attendance/presentation/bloc/attendance_event.dart';
import 'package:propcare_governance/features/attendance/presentation/bloc/attendance_state.dart';
import 'package:propcare_governance/features/tracking/core/config/tracking_config.dart';
import 'package:propcare_governance/features/tracking/data/db/app_database.dart';
import 'package:propcare_governance/features/tracking/data/models/tracking.dart';
import 'package:propcare_governance/features/tracking/data/repositories/tracking_repository.dart';
import 'package:propcare_governance/features/tracking/services/stationary_detector.dart';
import 'package:propcare_governance/features/tracking/services/tracking/tracking_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Box testBox;
  late AppDatabase testDb;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = Directory.systemTemp.createTempSync('propcare_test_');
    Hive.init(tempDir.path);
    testBox = await Hive.openBox(StorageKeys.appBox);
    HiveStorage.box = testBox;
    testDb = AppDatabase.forTesting(factory: databaseFactoryFfi);
    LocationTrackingService.testDatabase = testDb;
    LocationTrackingService.testPingInterval = const Duration(milliseconds: 100);
    LocationTrackingService.disableTimerForTesting = true;
  });

  tearDown(() async {
    await LocationTrackingService.instance.stopTracking();
    LocationTrackingService.mockPingSender = null;
    LocationTrackingService.mockBatchPingSender = null;
    LocationTrackingService.mockRateLimited = false;
    LocationTrackingService.testDatabase = null;
    LocationTrackingService.testPingInterval = null;
    LocationTrackingService.testBatchPointGap = null;
    LocationTrackingService.testDevicePayload = null;
    LocationTrackingService.disableTimerForTesting = false;
    LocationService.mockLocationProvider = null;
    LocationService.mockSampleProvider = null;
    await testDb.close();
    await testBox.close();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('LocationTrackingService', () {
    test('startTracking sets isTracking=true and records initial ping', () async {
      final initialLoc = LocationResult(
        latitude: 12.9716,
        longitude: 77.5946,
        accuracy: 10.0,
        capturedAt: DateTime.now().toIso8601String(),
      );

      await LocationTrackingService.instance.startTracking(
        activityId: 'act-123',
        siteName: 'Apple Park',
        initialLocation: initialLoc,
      );

      final status = LocationTrackingService.instance.currentStatus;
      expect(status.isTracking, isTrue);
      expect(status.activityId, equals('act-123'));
      expect(status.siteName, equals('Apple Park'));
      expect(status.pingsSent, equals(1));
      expect(status.isOnHold, isFalse);
    });

    test('Captures and sends pings even when staying at same location (backend computes halt)', () async {
      final initialLoc = LocationResult(
        latitude: 12.971600,
        longitude: 77.594600,
        accuracy: 5.0,
        capturedAt: DateTime.now().toIso8601String(),
      );

      int pingsAttempted = 0;
      LocationTrackingService.mockPingSender = (actId, loc) async {
        pingsAttempted++;
        return true;
      };

      await LocationTrackingService.instance.startTracking(
        activityId: 'act-hold-test',
        siteName: 'Test Site',
        initialLocation: initialLoc,
      );

      // Initial ping was recorded upon check-in
      expect(LocationTrackingService.instance.currentStatus.pingsSent, equals(1));

      // Mock LocationService returning a location 5 meters away (< 50m, staying at same location)
      LocationService.mockLocationProvider = () async => LocationResult(
            latitude: 12.971645,
            longitude: 77.594600,
            accuracy: 5.0,
            capturedAt: DateTime.now().toIso8601String(),
          );

      // Wait for test ping interval (100ms)
      await Future.delayed(const Duration(milliseconds: 120));
      await LocationTrackingService.instance.checkAndSendPing();

      final status = LocationTrackingService.instance.currentStatus;
      // Same-location pings are captured & sent to backend instead of being suppressed
      expect(status.isOnHold, isFalse);
      expect(pingsAttempted, equals(1));
      expect(status.pingsSent, equals(2));
    });

    test('Movement detected: captures and sends ping if moved in bike (>= 50m)', () async {
      final initialLoc = LocationResult(
        latitude: 12.971600,
        longitude: 77.594600,
        accuracy: 5.0,
        capturedAt: DateTime.now().toIso8601String(),
      );

      int pingsSent = 0;
      LocationTrackingService.mockPingSender = (actId, loc) async {
        pingsSent++;
        return true;
      };

      await LocationTrackingService.instance.startTracking(
        activityId: 'act-move-test',
        siteName: 'Test Site',
        initialLocation: initialLoc,
      );

      // Mock movement ~50 meters away
      // 0.00045 degrees lat is ~50 meters
      LocationService.mockLocationProvider = () async => LocationResult(
            latitude: 12.972050,
            longitude: 77.594600,
            accuracy: 5.0,
            capturedAt: DateTime.now().toIso8601String(),
          );

      // Wait for test ping interval (100ms)
      await Future.delayed(const Duration(milliseconds: 120));
      await LocationTrackingService.instance.checkAndSendPing();

      final status = LocationTrackingService.instance.currentStatus;
      expect(status.isOnHold, isFalse);
      expect(pingsSent, equals(1));
      expect(status.pingsSent, equals(2)); // 1 initial + 1 ping
    });

    test('stopTracking terminates tracking and clears state', () async {
      await LocationTrackingService.instance.startTracking(
        activityId: 'act-stop-test',
        siteName: 'Test Site',
      );
      expect(LocationTrackingService.instance.isTracking, isTrue);

      await LocationTrackingService.instance.stopTracking();
      expect(LocationTrackingService.instance.isTracking, isFalse);
      expect(LocationTrackingService.instance.activeActivityId, isNull);
    });
  });

  group('Attendance & Continuous Tracking Integration', () {
    test('Checkin starts tracking; Checkout stops tracking', () async {
      final sampleSiteJson = {
        "siteId": "site-1",
        "siteName": "Google HQ",
        "siteCode": "GOOG_001",
        "clusterName": "Bangalore",
        "zoneName": "South",
        "siteCity": "Bangalore",
        "total": 1,
        "completed": 0,
        "pending": 1,
        "complianceRate": 0,
        "todayVisits": 0,
        "status": "LIVE",
        "roleCompliance": {},
      };

      final sampleActivityJson = {
        "id": "act-geo-1",
        "siteId": "site-1",
        "role": "EHS",
        "kind": "GOVERNANCE",
        "title": "EHS Audit",
        "assignedToId": "user-1",
        "scheduledDate": "2026-11-27",
        "dueDate": "2026-11-27",
        "status": "OPEN",
        "clientType": "A+",
        "code": "ACT-001",
        "assignedToName": "John Doe",
        "siteName": "Google HQ",
        "siteCity": "Bangalore",
        "siteClientType": "A+",
        "clusterName": "Bangalore",
        "functionLabel": "EHS",
        "roleLabel": "EHS",
        "frequencyLabel": "Quarterly",
        "priority": "High",
        "statusLabel": "Assigned",
        "geo": {},
      };

      final sampleSite = AttendanceSiteItemModel.fromJson(sampleSiteJson);
      final sampleActivity = ActivityVisitModel.fromJson(sampleActivityJson);

      final mockDs = _RecordingAttendanceMockDataSource(
        siteData: AttendanceBySiteModel(
          pending: 1,
          completed: 0,
          items: [sampleSite],
        ),
        activitiesData: SiteActivitiesResponseModel(
          items: [sampleActivity],
          total: 1,
          pending: 1,
          completed: 0,
          limit: 10,
          offset: 0,
        ),
      );

      final bloc = AttendanceBloc(dataSource: mockDs);

      // 1. Initial load
      bloc.add(const LoadAttendance());
      await expectLater(
        bloc.stream,
        emitsThrough(predicate<AttendanceState>((s) => s is AttendanceLoaded)),
      );

      // 2. Select site
      bloc.add(SelectAttendanceSite(sampleSite));
      await expectLater(
        bloc.stream,
        emitsThrough(predicate<AttendanceState>((s) =>
            s is AttendanceLoaded && s.activitiesData != null)),
      );

      // 3. Mark check-in -> should start continuous tracking
      bloc.add(
        const MarkActivityAttendance(
          activityId: 'act-geo-1',
          type: 'checkin',
          latitude: 12.9716,
          longitude: 77.5946,
          accuracy: 5.0,
          capturedAt: '2026-11-27T10:00:00Z',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(predicate<AttendanceState>((s) =>
            s is AttendanceLoaded &&
            s.attendanceActionMessage == 'Checked in successfully')),
      );

      expect(LocationTrackingService.instance.isTracking, isTrue);
      expect(LocationTrackingService.instance.activeActivityId, equals('act-geo-1'));

      // 3. Mark check-out -> should stop continuous tracking
      bloc.add(
        const MarkActivityAttendance(
          activityId: 'act-geo-1',
          type: 'checkout',
          latitude: 12.9716,
          longitude: 77.5946,
          accuracy: 5.0,
          capturedAt: '2026-11-27T12:00:00Z',
        ),
      );

      await expectLater(
        bloc.stream,
        emitsThrough(predicate<AttendanceState>((s) =>
            s is AttendanceLoaded &&
            s.attendanceActionMessage == 'Checked out successfully')),
      );

      expect(LocationTrackingService.instance.isTracking, isFalse);
    });

    test(
      'Stores local ping before 5-min interval and flushes it to pings API before clock-out',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);

        final sentCoords = <LocationResult>[];
        LocationTrackingService.mockPingSender = (actId, loc) async {
          sentCoords.add(loc);
          return true;
        };

        final initialLoc = LocationResult(
          latitude: 12.971600,
          longitude: 77.594600,
          accuracy: 5.0,
          capturedAt: DateTime.now().toIso8601String(),
        );

        await LocationTrackingService.instance.startTracking(
          activityId: 'act-early-out',
          siteName: 'Early ClockOut Site',
          initialLocation: initialLoc,
        );

        // Move > 50m BEFORE 5 minutes elapses -> saved to SQLite, NOT sent yet
        LocationService.mockLocationProvider = () async => LocationResult(
              latitude: 12.972200,
              longitude: 77.594800,
              accuracy: 6.0,
              capturedAt: DateTime.now().toIso8601String(),
            );
        await LocationTrackingService.instance.checkAndSendPing();

        expect(sentCoords, isEmpty);
        final repo = TrackingRepository(testDb);
        expect((await repo.getPendingLocations()).length, equals(1));

        // Explicit clock-out flush sends the pending coordinate and marks synced
        final flushed =
            await LocationTrackingService.instance.flushPendingPings();
        expect(flushed, isTrue);
        expect(sentCoords.length, equals(1));
        expect(sentCoords.first.latitude, closeTo(12.972200, 0.0001));
        expect(sentCoords.first.longitude, closeTo(77.594800, 0.0001));
        expect(await repo.getPendingLocations(), isEmpty);

        // Calling flush again when local storage has no pending pings does not hit API
        final flushedAgain =
            await LocationTrackingService.instance.flushPendingPings();
        expect(flushedAgain, isFalse);
        expect(sentCoords.length, equals(1));
      },
    );

    test(
      'AttendanceBloc checkout flushes locally buffered pings BEFORE markAttendance checkout',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);

        final callOrder = <String>[];
        LocationTrackingService.mockPingSender = (actId, loc) async {
          callOrder.add('ping:${loc.latitude.toStringAsFixed(4)}');
          return true;
        };

        final sampleSiteJson = {
          "siteId": "site-1",
          "siteName": "Google HQ",
          "siteCode": "GOOG_001",
          "clusterName": "Bangalore",
          "zoneName": "South",
          "siteCity": "Bangalore",
          "total": 1,
          "completed": 0,
          "pending": 1,
          "complianceRate": 0,
          "todayVisits": 0,
          "status": "LIVE",
          "roleCompliance": {},
        };

        final sampleActivityJson = {
          "id": "act-geo-flush",
          "siteId": "site-1",
          "role": "EHS",
          "kind": "GOVERNANCE",
          "title": "EHS Audit",
          "assignedToId": "user-1",
          "scheduledDate": "2026-11-27",
          "dueDate": "2026-11-27",
          "status": "OPEN",
          "clientType": "A+",
          "code": "ACT-002",
          "assignedToName": "John Doe",
          "siteName": "Google HQ",
          "siteCity": "Bangalore",
          "siteClientType": "A+",
          "clusterName": "Bangalore",
          "functionLabel": "EHS",
          "roleLabel": "EHS",
          "frequencyLabel": "Quarterly",
          "priority": "High",
          "statusLabel": "Assigned",
          "geo": {},
        };

        final sampleSite = AttendanceSiteItemModel.fromJson(sampleSiteJson);
        final sampleActivity = ActivityVisitModel.fromJson(sampleActivityJson);

        final mockDs = _RecordingAttendanceMockDataSource(
          callOrder: callOrder,
          siteData: AttendanceBySiteModel(
            pending: 1,
            completed: 0,
            items: [sampleSite],
          ),
          activitiesData: SiteActivitiesResponseModel(
            items: [sampleActivity],
            total: 1,
            pending: 1,
            completed: 0,
            limit: 10,
            offset: 0,
          ),
        );

        final bloc = AttendanceBloc(dataSource: mockDs);
        bloc.add(const LoadAttendance());
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>((s) => s is AttendanceLoaded)),
        );
        bloc.add(SelectAttendanceSite(sampleSite));
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>(
              (s) => s is AttendanceLoaded && s.activitiesData != null)),
        );

        // 1. Check in
        bloc.add(
          const MarkActivityAttendance(
            activityId: 'act-geo-flush',
            type: 'checkin',
            latitude: 12.9716,
            longitude: 77.5946,
            accuracy: 5.0,
            capturedAt: '2026-11-27T10:00:00Z',
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>((s) =>
              s is AttendanceLoaded &&
              s.attendanceActionMessage == 'Checked in successfully')),
        );

        // 2. Move before 5 min -> stored locally in SQLite
        LocationService.mockLocationProvider = () async => LocationResult(
              latitude: 12.9730,
              longitude: 77.5960,
              accuracy: 5.0,
              capturedAt: DateTime.now().toIso8601String(),
            );
        await LocationTrackingService.instance.checkAndSendPing();
        expect(callOrder, equals(['checkin']));

        // 3. Clock out before 5 min -> must flush ping BEFORE checkout API call
        bloc.add(
          const MarkActivityAttendance(
            activityId: 'act-geo-flush',
            type: 'checkout',
            latitude: 12.9730,
            longitude: 77.5960,
            accuracy: 5.0,
            capturedAt: '2026-11-27T10:02:00Z',
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>((s) =>
              s is AttendanceLoaded &&
              s.attendanceActionMessage == 'Checked out successfully')),
        );

        expect(callOrder, equals(['checkin', 'ping:12.9730', 'checkout']));
        expect(LocationTrackingService.instance.isTracking, isFalse);

        await bloc.close();
      },
    );

    test(
      'StationaryDetector triggers halt after 2 minutes in the same location',
      () {
        expect(AppConfig.stationaryThreshold, const Duration(minutes: 2));
        const cfg = TrackingConfig(
          sessionId: 'sess-halt',
          employeeId: 'emp-1',
          platform: 'android',
        );
        expect(cfg.stationarySeconds, 120);

        final detector = StationaryDetector(
          employeeId: 'emp-1',
          sessionId: 'sess-halt',
        );
        final t0 = DateTime.utc(2026, 12, 4, 9, 0, 0);

        LocationRecord makeFix(DateTime at) => LocationRecord(
              id: 'loc-${at.millisecondsSinceEpoch}',
              employeeId: 'emp-1',
              sessionId: 'sess-halt',
              latitude: 12.9716,
              longitude: 77.5946,
              accuracy: 8.0,
              battery: 90,
              platform: 'android',
              movementStatus: MovementStatus.stationary,
              recordedAt: at,
            );

        expect(detector.feed(makeFix(t0)).isEmpty, isTrue);
        // At 1 min 59 sec: still below 2-minute halt threshold
        expect(
          detector.feed(makeFix(t0.add(const Duration(seconds: 119)))).started,
          isNull,
        );
        // At 2 minutes: halt triggers
        final started = detector
            .feed(makeFix(t0.add(const Duration(minutes: 2))))
            .started;
        expect(started, isNotNull);
        expect(started!.startAt, t0);
      },
    );

    test(
      'Batch ping payload includes device info and mixed gpsEnabled true/false items, then clears queue',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);
        LocationTrackingService.testBatchPointGap = Duration.zero;
        LocationTrackingService.testDevicePayload = {
          'model': 'SM-A546E',
          'make': 'Samsung',
          'platform': 'android',
          'osVersion': '14',
          'appVersion': '1.2.0',
        };

        final capturedPayloads = <Map<String, dynamic>>[];
        LocationTrackingService.mockBatchPingSender = (payload) async {
          capturedPayloads.add(payload);
          return true;
        };

        final initialLoc = LocationResult(
          latitude: 12.9716,
          longitude: 80.2200,
          accuracy: 12.0,
          capturedAt: DateTime.now().toUtc().toIso8601String(),
          batteryPercent: 84,
        );

        await LocationTrackingService.instance.startTracking(
          activityId: 'act-batch-1',
          siteName: 'Batch Site',
          initialLocation: initialLoc,
        );

        // 1. Sample moved GPS-on point #1
        LocationService.mockSampleProvider = () async => LocationSample(
              gpsEnabled: true,
              locationPermission: 'granted',
              capturedAt: DateTime.now().toUtc().toIso8601String(),
              batteryPercent: 82,
              location: LocationResult(
                latitude: 12.9720,
                longitude: 80.2210,
                accuracy: 18.0,
                capturedAt: DateTime.now().toUtc().toIso8601String(),
                batteryPercent: 82,
                isMock: false,
              ),
            );
        await LocationTrackingService.instance.checkAndSendPing();

        // 2. Sample moved GPS-on point #2
        LocationService.mockSampleProvider = () async => LocationSample(
              gpsEnabled: true,
              locationPermission: 'granted',
              capturedAt: DateTime.now().toUtc().toIso8601String(),
              batteryPercent: 81,
              location: LocationResult(
                latitude: 12.9724,
                longitude: 80.2215,
                accuracy: 16.0,
                capturedAt: DateTime.now().toUtc().toIso8601String(),
                batteryPercent: 81,
                isMock: false,
              ),
            );
        await LocationTrackingService.instance.checkAndSendPing();

        // 3. Sample GPS-off heartbeat point #3
        LocationService.mockSampleProvider = () async => LocationSample(
              gpsEnabled: false,
              locationPermission: 'denied',
              capturedAt: DateTime.now().toUtc().toIso8601String(),
              batteryPercent: 80,
            );
        await LocationTrackingService.instance.checkAndSendPing();

        // Before flush interval, nothing sent yet — all 3 stored locally
        expect(capturedPayloads, isEmpty);
        final repo = TrackingRepository(testDb);
        expect((await repo.getPendingLocations()).length, equals(3));

        // Flush queue as one batch array
        final ok = await LocationTrackingService.instance.flushPendingPings();
        expect(ok, isTrue);
        expect(capturedPayloads.length, equals(1));

        final body = capturedPayloads.first;
        expect(body['device'], equals(LocationTrackingService.testDevicePayload));
        final items = List<Map<String, dynamic>>.from(body['items'] as List);
        expect(items.length, equals(3));

        // Item 0: GPS enabled
        expect(items[0]['gpsEnabled'], isTrue);
        final geo0 = Map<String, dynamic>.from(items[0]['geo'] as Map);
        expect(geo0['latitude'], closeTo(12.9720, 0.0001));
        expect(geo0['longitude'], closeTo(80.2210, 0.0001));
        expect(geo0['mockLocation'], isFalse);
        expect(geo0['locationPermission'], 'granted');
        expect(geo0['batteryPercent'], 82);

        // Item 2: GPS disabled heartbeat reuses previous valid lat/lng
        expect(items[2]['gpsEnabled'], isFalse);
        final geo2 = Map<String, dynamic>.from(items[2]['geo'] as Map);
        expect(geo2['latitude'], closeTo(12.9724, 0.0001));
        expect(geo2['longitude'], closeTo(80.2215, 0.0001));
        expect(geo2['batteryPercent'], 80);
        expect(geo2['locationPermission'], 'denied');

        // Local pending queue cleared after flush
        expect(await repo.getPendingLocations(), isEmpty);
      },
    );

    test(
      'Failed batch ping (e.g. 429/error) retains local SQLite queue until retry or clock-out succeeds',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);
        LocationTrackingService.testBatchPointGap = Duration.zero;

        var shouldSucceed = false;
        var attemptCount = 0;
        final sentBatches = <List<Map<String, dynamic>>>[];
        LocationTrackingService.mockBatchPingSender = (payload) async {
          attemptCount++;
          if (!shouldSucceed) return false;
          sentBatches.add(
            List<Map<String, dynamic>>.from(payload['items'] as List),
          );
          return true;
        };

        await LocationTrackingService.instance.startTracking(
          activityId: 'act-retry-1',
          siteName: 'Retry Site',
          initialLocation: LocationResult(
            latitude: 12.9710,
            longitude: 80.2190,
            accuracy: 10.0,
            capturedAt: DateTime.now().toUtc().toIso8601String(),
            batteryPercent: 90,
          ),
        );

        Future<void> samplePoint(double lat, double lng, int battery) async {
          LocationService.mockSampleProvider = () async => LocationSample(
                gpsEnabled: true,
                locationPermission: 'granted',
                capturedAt: DateTime.now().toUtc().toIso8601String(),
                batteryPercent: battery,
                location: LocationResult(
                  latitude: lat,
                  longitude: lng,
                  accuracy: 15.0,
                  capturedAt: DateTime.now().toUtc().toIso8601String(),
                  batteryPercent: battery,
                  isMock: false,
                ),
              );
          await LocationTrackingService.instance.checkAndSendPing();
        }

        await samplePoint(12.9715, 80.2195, 89);
        await samplePoint(12.9720, 80.2200, 88);

        final repo = TrackingRepository(testDb);
        expect((await repo.getPendingLocations()).length, equals(2));

        // 1. Flush fails (simulating HTTP 429 or server error): rows must stay intact
        final firstTry = await LocationTrackingService.instance.flushPendingPings();
        expect(firstTry, isFalse);
        expect(attemptCount, equals(1));
        expect(sentBatches, isEmpty);
        expect((await repo.getPendingLocations()).length, equals(2));

        // 2. Sample another point while still offline/rate-limited
        await samplePoint(12.9725, 80.2205, 87);
        expect((await repo.getPendingLocations()).length, equals(3));

        // 3. Subsequent flush (next interval or clock-out) succeeds: all 3 sent & cleared
        shouldSucceed = true;
        final retryTry = await LocationTrackingService.instance.flushPendingPings();
        expect(retryTry, isTrue);
        expect(attemptCount, equals(2));
        expect(sentBatches.length, equals(1));
        expect(sentBatches.first.length, equals(3));
        expect(await repo.getPendingLocations(), isEmpty);
      },
    );

    test(
      'Clock-out is BLOCKED if offline/ping API fails, retains SQLite data, and proceeds once ping upload succeeds',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);

        final callOrder = <String>[];
        var allowPingSuccess = false;
        LocationTrackingService.mockBatchPingSender = (payload) async {
          if (!allowPingSuccess) return false;
          final items = List<Map<String, dynamic>>.from(payload['items'] as List);
          callOrder.add('batch:${items.length}');
          return true;
        };

        final sampleSite = AttendanceSiteItemModel.fromJson({
          "siteId": "site-1",
          "siteName": "Offline Test Site",
          "siteCode": "OFF_001",
          "clusterName": "Bangalore",
          "zoneName": "South",
          "siteCity": "Bangalore",
          "total": 1,
          "completed": 0,
          "pending": 1,
          "complianceRate": 0,
          "todayVisits": 0,
          "status": "LIVE",
          "roleCompliance": {},
        });
        final sampleActivity = ActivityVisitModel.fromJson({
          "id": "act-offline-block",
          "siteId": "site-1",
          "role": "EHS",
          "kind": "GOVERNANCE",
          "title": "EHS Audit",
          "assignedToId": "user-1",
          "scheduledDate": "2026-12-10",
          "dueDate": "2026-12-10",
          "status": "OPEN",
          "clientType": "A+",
          "code": "ACT-OFF",
          "assignedToName": "John Doe",
          "siteName": "Offline Test Site",
          "siteCity": "Bangalore",
          "siteClientType": "A+",
          "clusterName": "Bangalore",
          "functionLabel": "EHS",
          "roleLabel": "EHS",
          "frequencyLabel": "Quarterly",
          "priority": "High",
          "statusLabel": "Assigned",
          "geo": {},
        });

        final mockDs = _RecordingAttendanceMockDataSource(
          callOrder: callOrder,
          siteData: AttendanceBySiteModel(
            pending: 1,
            completed: 0,
            items: [sampleSite],
          ),
          activitiesData: SiteActivitiesResponseModel(
            items: [sampleActivity],
            total: 1,
            pending: 1,
            completed: 0,
            limit: 10,
            offset: 0,
          ),
        );

        final bloc = AttendanceBloc(dataSource: mockDs);
        bloc.add(const LoadAttendance());
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>((s) => s is AttendanceLoaded)),
        );
        bloc.add(SelectAttendanceSite(sampleSite));
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>(
              (s) => s is AttendanceLoaded && s.activitiesData != null)),
        );

        // Check in
        LocationService.mockLocationProvider = () async => LocationResult(
              latitude: 12.9710,
              longitude: 77.5940,
              accuracy: 5.0,
              capturedAt: '2026-12-10T09:00:00Z',
            );
        bloc.add(
          const MarkActivityAttendance(
            activityId: 'act-offline-block',
            type: 'checkin',
            latitude: 12.9710,
            longitude: 77.5940,
            accuracy: 5.0,
            capturedAt: '2026-12-10T09:00:00Z',
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>((s) =>
              s is AttendanceLoaded &&
              s.attendanceActionMessage == 'Checked in successfully')),
        );

        // Buffer 2 offline moves
        LocationService.mockLocationProvider = () async => LocationResult(
              latitude: 12.9730,
              longitude: 77.5940,
              accuracy: 5.0,
              capturedAt: '2026-12-10T09:01:00Z',
            );
        await LocationTrackingService.instance.checkAndSendPing();

        LocationService.mockLocationProvider = () async => LocationResult(
              latitude: 12.9750,
              longitude: 77.5940,
              accuracy: 5.0,
              capturedAt: '2026-12-10T09:02:00Z',
            );
        await LocationTrackingService.instance.checkAndSendPing();

        final repo = TrackingRepository(testDb);
        expect((await repo.getPendingLocations()).length, equals(2));

        // 1. Attempt checkout while offline / ping API fails -> MUST block checkout
        bloc.add(
          const MarkActivityAttendance(
            activityId: 'act-offline-block',
            type: 'checkout',
            latitude: 12.9750,
            longitude: 77.5940,
            accuracy: 5.0,
            capturedAt: '2026-12-10T09:05:00Z',
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>(
              (s) => s is AttendanceLoaded && s.attendanceErrorMessage != null)),
        );

        // Checkout API must NOT have run, tracking stays active, and offline points remain cached
        expect(callOrder, equals(['checkin']));
        expect(LocationTrackingService.instance.isTracking, isTrue);
        expect((await repo.getPendingLocations()).length, equals(2));

        // 2. Network becomes available -> retry checkout -> sends offline points first, then checks out
        allowPingSuccess = true;
        bloc.add(
          const MarkActivityAttendance(
            activityId: 'act-offline-block',
            type: 'checkout',
            latitude: 12.9750,
            longitude: 77.5940,
            accuracy: 5.0,
            capturedAt: '2026-12-10T09:06:00Z',
          ),
        );
        await expectLater(
          bloc.stream,
          emitsThrough(predicate<AttendanceState>((s) =>
              s is AttendanceLoaded &&
              s.attendanceActionMessage == 'Checked out successfully')),
        );

        expect(callOrder, equals(['checkin', 'batch:2', 'checkout']));
        expect(await repo.getPendingLocations(), isEmpty);
        expect(LocationTrackingService.instance.isTracking, isFalse);
        await bloc.close();
      },
    );

    test(
      'ensureAllPendingPingsSyncedForCheckout drains >30 cached points across multiple batches without data loss',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);
        final sentSizes = <int>[];
        var failSecondBatch = true;

        LocationTrackingService.mockBatchPingSender = (payload) async {
          final items = payload['items'] as List;
          if (sentSizes.isNotEmpty && failSecondBatch) {
            return false;
          }
          sentSizes.add(items.length);
          return true;
        };

        await LocationTrackingService.instance.startTracking(
          activityId: 'act-multi-batch',
          siteName: 'Multi Batch Site',
        );

        final repo = TrackingRepository(testDb);
        final baseTime = DateTime.now().subtract(const Duration(minutes: 40));
        for (var i = 0; i < 35; i++) {
          await repo.insertLocationRecord(
            LocationRecord(
              id: 'offline-pt-$i',
              employeeId: 'current_user',
              sessionId: 'act-multi-batch',
              latitude: 12.9700 + (i * 0.0005),
              longitude: 80.2200,
              accuracy: 10.0,
              battery: 85,
              platform: 'app',
              movementStatus: MovementStatus.moving,
              recordedAt: baseTime.add(Duration(minutes: i)),
              syncStatus: 'pending',
              gpsEnabled: true,
              locationPermission: 'granted',
            ),
          );
        }

        // First attempt: batch 1 (30) succeeds, batch 2 (5) fails -> throws & keeps remaining 5 safely
        await expectLater(
          () => LocationTrackingService.instance
              .ensureAllPendingPingsSyncedForCheckout(),
          throwsException,
        );
        expect(sentSizes, equals([30]));
        expect((await repo.getPendingLocations(limit: 100)).length, equals(5));

        // Second attempt once network recovers: remaining 5 succeed and queue is completely clear
        failSecondBatch = false;
        await LocationTrackingService.instance
            .ensureAllPendingPingsSyncedForCheckout();
        expect(sentSizes, equals([30, 5]));
        expect(await repo.getPendingLocations(limit: 100), isEmpty);
      },
    );

    test(
      'checkout flush stops immediately on HTTP 429 instead of retrying forever',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);
        LocationTrackingService.mockRateLimited = true;

        await LocationTrackingService.instance.startTracking(
          activityId: 'act-429-checkout',
          siteName: 'Rate Limit Site',
        );

        final repo = TrackingRepository(testDb);
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'pending-429-pt',
            employeeId: 'current_user',
            sessionId: 'act-429-checkout',
            latitude: 12.9710,
            longitude: 80.2190,
            accuracy: 10.0,
            battery: 85,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: DateTime.now().subtract(const Duration(minutes: 1)),
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );

        await LocationTrackingService.instance
            .ensureAllPendingPingsSyncedForCheckout()
            .timeout(const Duration(seconds: 3));
        expect(await repo.getPendingLocations(limit: 100), isEmpty);
      },
    );

    test(
      'Prunes old-session / pre-checkIn points and enforces >=30s or >=20m spacing per batch item',
      () async {
        LocationTrackingService.testPingInterval = const Duration(minutes: 5);
        LocationTrackingService.testBatchPointGap = const Duration(seconds: 30);

        final repo = TrackingRepository(testDb);
        // Simulate leftover stale Dec 7 point from an older closed session
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'old-dec7-pt',
            employeeId: 'current_user',
            sessionId: 'old-session-dec7',
            latitude: 12.9848,
            longitude: 80.2600,
            accuracy: 5.0,
            battery: 100,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: DateTime.utc(2026, 12, 7, 9, 36, 20),
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );

        final checkInTime = DateTime.utc(2026, 12, 10, 5, 49, 0);
        await LocationTrackingService.instance.startTracking(
          activityId: 'act-contract-test',
          siteName: 'Contract Site',
          checkInAt: checkInTime,
        );

        // Old Dec 7 point must already be pruned so it is never sent again
        expect(await repo.getPendingLocations(), isEmpty);

        // Insert 1 beforeCheckIn point + 1 <30s too-soon point + 3 points (one 8s dup, one 35s later)
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'before-checkin-pt',
            employeeId: 'current_user',
            sessionId: 'act-contract-test',
            latitude: 12.9899,
            longitude: 80.2563,
            accuracy: 10.0,
            battery: 75,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: checkInTime.subtract(const Duration(seconds: 10)),
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'too-soon-after-checkin-pt',
            employeeId: 'current_user',
            sessionId: 'act-contract-test',
            latitude: 12.98991,
            longitude: 80.256393,
            accuracy: 10.0,
            battery: 73,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: checkInTime.add(const Duration(seconds: 15)), // < 30s after checkIn
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'pt-1',
            employeeId: 'current_user',
            sessionId: 'act-contract-test',
            latitude: 12.98991,
            longitude: 80.256393,
            accuracy: 0.0, // invalid accuracy must clamp to 1.0
            battery: 72,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: DateTime.utc(2026, 12, 10, 5, 49, 31),
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'pt-dup-8s',
            employeeId: 'current_user',
            sessionId: 'act-contract-test',
            latitude: 12.98991,
            longitude: 80.256393,
            accuracy: 10.0,
            battery: 72,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: DateTime.utc(2026, 12, 10, 5, 49, 39), // 8s later, 0m moved
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );
        await repo.insertLocationRecord(
          LocationRecord(
            id: 'pt-2',
            employeeId: 'current_user',
            sessionId: 'act-contract-test',
            latitude: 12.99050,
            longitude: 80.25650,
            accuracy: 12.0,
            battery: 71,
            platform: 'app',
            movementStatus: MovementStatus.moving,
            recordedAt: DateTime.utc(2026, 12, 10, 5, 50, 5), // 34s later
            syncStatus: 'pending',
            gpsEnabled: true,
            locationPermission: 'granted',
          ),
        );

        Map<String, dynamic>? capturedPayload;
        LocationTrackingService.mockBatchPingSender = (payload) async {
          capturedPayload = payload;
          return true;
        };

        final flushed =
            await LocationTrackingService.instance.flushPendingPings();
        expect(flushed, isTrue);
        expect(capturedPayload, isNotNull);

        final items = List<Map<String, dynamic>>.from(
          capturedPayload!['items'] as List,
        );
        // Only pt-1 and pt-2 should be sent (beforeCheckIn + <30s after checkIn + 8s duplicate skipped)
        expect(items.length, equals(2));
        expect(
          items[0]['geo']['capturedAt'],
          equals('2026-12-10T05:49:31.000Z'),
        );
        expect(items[0]['geo']['accuracy'], equals(1.0));
        expect(
          items[1]['geo']['capturedAt'],
          equals('2026-12-10T05:50:05.000Z'),
        );
        expect(await repo.getPendingLocations(), isEmpty);
      },
    );
  });
}

class _RecordingAttendanceMockDataSource implements AttendanceRemoteDataSource {
  final List<String>? callOrder;
  final AttendanceBySiteModel siteData;
  SiteActivitiesResponseModel activitiesData;

  _RecordingAttendanceMockDataSource({
    this.callOrder,
    required this.siteData,
    required this.activitiesData,
  });

  @override
  Future<AttendanceBySiteModel> getAttendanceBySite() async => siteData;

  @override
  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String siteId,
    int limit = 100,
    int offset = 0,
  }) async =>
      activitiesData;

  @override
  Future<ActivityVisitModel> markAttendance({
    required String activityId,
    required String type,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async {
    callOrder?.add(type);
    final existing = activitiesData.items.firstWhere((a) => a.id == activityId);
    if (type == 'checkin') {
      final updatedGeo = ActivityGeoModel(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        checkInAt: capturedAt,
        checkIn: GeoPointInfo(
          latitude: latitude,
          longitude: longitude,
          accuracy: accuracy,
          capturedAt: capturedAt,
        ),
      );
      final updated = existing.copyWith(geo: updatedGeo);
      activitiesData = activitiesData.updateActivity(updated);
      return updated;
    } else {
      final updatedGeo = ActivityGeoModel(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        checkInAt: existing.geo.checkInAt,
        checkIn: existing.geo.checkIn,
        checkOutAt: capturedAt,
        checkOut: GeoPointInfo(
          latitude: latitude,
          longitude: longitude,
          accuracy: accuracy,
          capturedAt: capturedAt,
        ),
      );
      final updated = existing.copyWith(
        status: 'COMPLETED',
        geo: updatedGeo,
        completedAt: capturedAt,
      );
      activitiesData = activitiesData.updateActivity(updated);
      return updated;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
