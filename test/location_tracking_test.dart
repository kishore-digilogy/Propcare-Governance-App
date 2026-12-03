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
import 'package:propcare_governance/features/tracking/data/db/app_database.dart';
import 'package:propcare_governance/features/tracking/data/repositories/tracking_repository.dart';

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
    LocationTrackingService.testDatabase = null;
    LocationTrackingService.testPingInterval = null;
    LocationTrackingService.disableTimerForTesting = false;
    LocationService.mockLocationProvider = null;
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

    test('Stationary hold: sends 1st location coordinate, then holds if user stays at same location', () async {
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

      // Mock LocationService returning a location 5 meters away (< 20m, staying at same location)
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
      // Stays at same location: holds without inserting duplicate DB records or redundant pings!
      expect(status.isOnHold, isTrue);
      expect(pingsAttempted, equals(0));
    });

    test('Movement detected: captures and sends ping if moved in bike (>= 20m)', () async {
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

        // Move > 20m BEFORE 5 minutes elapses -> saved to SQLite, NOT sent yet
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
