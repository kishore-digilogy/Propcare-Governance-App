import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:propcare_governance/features/dashboard/presentation/pages/app_shell.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/location_service.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart';
import 'package:propcare_governance/features/activities/data/models/activity_site_summary_model.dart';
import 'package:propcare_governance/features/activities/data/models/checklist_report_model.dart';
import 'package:propcare_governance/features/activities/data/models/site_activity_item_model.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_event.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_state.dart';
import 'package:propcare_governance/features/activities/presentation/pages/activities_page.dart';
import 'package:propcare_governance/features/activities/presentation/widgets/activity_execution_view.dart';

const sampleActivityDetail = ActivityDetailModel(
  activity: ActivityItemDetailModel(
    id: 'act_1',
    siteId: 'site_123',
    role: 'CRRM',
    kind: 'GOVERNANCE',
    title: 'CRRM Visit',
    status: 'OPEN',
    statusLabel: 'Scheduled',
    clientType: 'A+',
    code: 'ACT-09006',
    functionLabel: 'CRRM',
    roleLabel: 'CRRM / Super Admin',
    frequencyLabel: 'Quarterly',
    priority: 'High',
    scheduledDate: '2027-01-30',
    dueDate: '2027-01-30',
  ),
  site: ActivitySiteDetailModel(
    id: 'site_123',
    name: 'Digilogy',
    code: 'DIGILO_0001',
    clientName: 'Digilogy',
    clientEmail: 'prem@gmail.com',
    contactPersonName: 'Prem',
    city: 'NA',
    state: 'NA',
    zoneId: 'z_1',
    status: 'LIVE',
    contactEmails: [
      EmailRecipientModel(
        value: 'prem@gmail.com',
        label: 'Prem · prem@gmail.com',
        name: 'Prem',
        role: 'CLIENT',
      ),
    ],
    ccEmails: [
      EmailRecipientModel(
        value: 'manibharathi@casagrandepropcare.com',
        label: 'Mani Bharathi · Cluster Executive · manibharathi@casagrandepropcare.com',
        name: 'Mani Bharathi',
        role: 'CLUSTER_EXECUTIVE',
      ),
    ],
  ),
);

class MockActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  final ActivitiesBySiteResponseModel bySiteResponse;
  final SiteActivitiesResponseModel siteActivitiesResponse;
  final ActivityDetailModel? overrideDetail;
  int completeCallCount = 0;
  int momCallCount = 0;
  List<dynamic>? lastCompleteAnswers;

  MockActivitiesRemoteDataSource({
    required this.bySiteResponse,
    required this.siteActivitiesResponse,
    this.overrideDetail,
  });

  @override
  Future<ActivityItemDetailModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<ActivitiesBySiteResponseModel> getActivitiesBySite({
    required String view,
    String? zoneId,
    String? clusterId,
    String? status,
    String? role,
  }) async {
    return bySiteResponse;
  }

  @override
  Future<SiteActivitiesResponseModel> getActivities({
    String? view,
    String? siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? statusBucket,
    String? role,
    String? zoneId,
    String? clusterId,
    String? kind,
  }) async {
    return siteActivitiesResponse;
  }

  @override
  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String view,
    required String siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? role,
  }) async {
    return siteActivitiesResponse;
  }

  @override
  Future<ActivityDetailModel> getActivityDetail(String activityId) async {
    return overrideDetail ?? sampleActivityDetail;
  }

  @override
  Future<ActivityItemDetailModel> completeActivity({
    required String activityId,
    required String visitDate,
    required bool clientMet,
    String? note,
    List<dynamic>? answers,
    List<dynamic>? findings,
    LocationResult? geo,
  }) async {
    completeCallCount++;
    lastCompleteAnswers = answers;
    final base = (overrideDetail ?? sampleActivityDetail).activity;
    return base.copyWith(
      status: 'COMPLETED',
      statusLabel: 'MOM Pending',
      visitDate: visitDate,
      clientMet: clientMet,
      completionNote: note,
    );
  }

  @override
  Future<bool> sendLocationPing({
    required String activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async => true;

  @override
  Future<List<Map<String, dynamic>>> getLocationTrail(String activityId) async => [];

  @override
  Future<Map<String, dynamic>> getLocationTrailFull(String activityId) async => {};

  @override
  Future<List<Map<String, dynamic>>> getMyTracking({bool activeOnly = false}) async => [];

  @override
  Future<List<Map<String, dynamic>>> getLiveTracking({
    bool activeOnly = true,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async => [];

  @override
  Future<Map<String, dynamic>> getLiveTrackingFull({
    bool activeOnly = false,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async => {};

  @override
  Future<ActivityItemDetailModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
    momCallCount++;
    final curMom = Map<String, dynamic>.from(payload);
    curMom['sentAt'] = DateTime.now().toIso8601String();
    final base = (overrideDetail ?? sampleActivityDetail).activity;
    return base.copyWith(
      status: 'COMPLETED',
      statusLabel: 'Completed',
      mom: curMom,
    );
  }

  @override
  Future<ChecklistReportResponseModel> getChecklistBySite({
    int offset = 0,
    int limit = 10,
  }) async {
    return const ChecklistReportResponseModel(items: []);
  }

  @override
  Future<SiteChecklistDetailResponseModel> getChecklistDetailBySite(String siteId) async {
    return SiteChecklistDetailResponseModel(siteId: siteId, siteName: 'Test', items: const []);
  }

  @override
  Future<bool> saveChecklistAnswers({required String activityId, required List<Map<String, dynamic>> answers}) async {
    return true;
  }
}

class DelayActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  final ActivitiesBySiteResponseModel bySiteResponse;
  final SiteActivitiesResponseModel siteActivitiesResponse;
  final Future<SiteActivitiesResponseModel> Function()? onGetActivities;
  final ActivityDetailModel? overrideDetail;
  int completeCallCount = 0;
  int momCallCount = 0;
  List<dynamic>? lastCompleteAnswers;

  DelayActivitiesRemoteDataSource({
    required this.bySiteResponse,
    required this.siteActivitiesResponse,
    this.onGetActivities,
    this.overrideDetail,
  });

  @override
  Future<ActivitiesBySiteResponseModel> getActivitiesBySite({
    required String view,
    String? zoneId,
    String? clusterId,
    String? status,
    String? role,
  }) async {
    return bySiteResponse;
  }

  @override
  Future<SiteActivitiesResponseModel> getActivities({
    String? view,
    String? siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? statusBucket,
    String? role,
    String? zoneId,
    String? clusterId,
    String? kind,
  }) async {
    if (onGetActivities != null) {
      return onGetActivities!();
    }
    return siteActivitiesResponse;
  }

  @override
  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String view,
    required String siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? role,
  }) async {
    return siteActivitiesResponse;
  }

  @override
  Future<ActivityDetailModel> getActivityDetail(String activityId) async {
    return overrideDetail ?? sampleActivityDetail;
  }

  @override
  Future<ActivityItemDetailModel> completeActivity({
    required String activityId,
    required String visitDate,
    required bool clientMet,
    String? note,
    List<dynamic>? answers,
    List<dynamic>? findings,
    LocationResult? geo,
  }) async {
    completeCallCount++;
    lastCompleteAnswers = answers;
    final base = (overrideDetail ?? sampleActivityDetail).activity;
    return base.copyWith(
      status: 'COMPLETED',
      statusLabel: 'MOM Pending',
      visitDate: visitDate,
      clientMet: clientMet,
      completionNote: note,
    );
  }

  @override
  Future<bool> sendLocationPing({
    required String activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async => true;

  @override
  Future<List<Map<String, dynamic>>> getLocationTrail(String activityId) async => [];

  @override
  Future<Map<String, dynamic>> getLocationTrailFull(String activityId) async => {};

  @override
  Future<List<Map<String, dynamic>>> getMyTracking({bool activeOnly = false}) async => [];

  @override
  Future<List<Map<String, dynamic>>> getLiveTracking({
    bool activeOnly = true,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async => [];

  @override
  Future<Map<String, dynamic>> getLiveTrackingFull({
    bool activeOnly = false,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async => {};

  @override
  Future<ActivityItemDetailModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
    momCallCount++;
    final curMom = Map<String, dynamic>.from(payload);
    curMom['sentAt'] = DateTime.now().toIso8601String();
    final base = (overrideDetail ?? sampleActivityDetail).activity;
    return base.copyWith(
      status: 'COMPLETED',
      statusLabel: 'Completed',
      mom: curMom,
    );
  }

  @override
  Future<ChecklistReportResponseModel> getChecklistBySite({
    int offset = 0,
    int limit = 10,
  }) async {
    return const ChecklistReportResponseModel(items: []);
  }

  @override
  Future<SiteChecklistDetailResponseModel> getChecklistDetailBySite(String siteId) async {
    return SiteChecklistDetailResponseModel(siteId: siteId, siteName: 'Test', items: const []);
  }

  @override
  Future<bool> saveChecklistAnswers({required String activityId, required List<Map<String, dynamic>> answers}) async {
    return true;
  }

  @override
  Future<ActivityItemDetailModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    throw UnimplementedError();
  }
}

void main() {
  const sampleSite = ActivitySiteItemModel(
    siteId: 'site_123',
    siteName: 'BPT',
    siteCode: 'BPT_0001',
    siteCity: 'NA',
    siteClientType: 'A',
    zoneId: 'z_1',
    zoneName: 'Hospitality Zone',
    clusterId: 'c_1',
    clusterName: 'Pan India',
    siteStatus: 'LIVE',
    pending: 1,
    completed: 0,
    total: 1,
  );

  const sampleBySiteResponse = ActivitiesBySiteResponseModel(
    items: [sampleSite],
    pending: 6,
    completed: 0,
    total: 6,
    view: 'mine',
    myRoleLabel: 'CRRM / Super Admin',
    belowRoles: [
      RoleOptionModel(role: 'COO', label: 'COO'),
      RoleOptionModel(role: 'ZONAL_HEAD', label: 'Zonal Head'),
    ],
  );

  const sampleActivity = SiteActivityItemModel(
    id: 'act_1',
    siteId: 'site_123',
    role: 'CRRM',
    kind: 'GOVERNANCE',
    title: 'CRRM Visit',
    status: 'SCHEDULED',
    clientType: 'A',
    code: 'BPT_0001',
    siteName: 'BPT',
    siteCity: 'NA',
    clusterName: 'Pan India',
    functionLabel: 'CRRM',
    roleLabel: 'CRRM',
    frequencyLabel: 'Quarterly',
    priority: 'Medium',
    statusLabel: 'Scheduled',
    scheduledDate: '2027-02-02',
  );

  const sampleSiteActivitiesResponse = SiteActivitiesResponseModel(
    items: [sampleActivity],
    total: 1,
    limit: 10,
    offset: 0,
    counts: SiteActivityCountsModel(
      today: 0,
      upcoming: 1,
      pending: 1,
      overdue: 0,
      all: 1,
      scheduled: 1,
      assigned: 0,
      completed: 0,
      summaryOverdue: 0,
    ),
    view: 'mine',
    myRole: 'CRRM',
    myRoleLabel: 'CRRM / Super Admin',
  );

  setUp(() {
    LocationService.mockLocationProvider = () async => const LocationResult(
          latitude: 12.9716,
          longitude: 77.5946,
          accuracy: 10.0,
          capturedAt: '2026-11-27T10:00:00Z',
        );
    MetaService.instance.setMockMeta(const MetaDataModel(
      users: [],
      sites: [MetaSiteModel(id: 'site_1', name: 'BPT')],
      units: [],
    ));
  });

  tearDown(() {
    LocationService.mockLocationProvider = null;
  });

  group('Activities Models', () {
    test('ActivitySiteItemModel completionPercent calculation', () {
      expect(sampleSite.completionPercent, 0);

      const partialSite = ActivitySiteItemModel(
        siteId: 'site_2',
        siteName: 'Space Intel',
        siteCode: 'SPACEI_0001',
        siteCity: 'NA',
        siteClientType: 'A',
        zoneName: 'Karnataka',
        clusterName: 'City & ORR',
        siteStatus: 'LIVE',
        pending: 12,
        completed: 1,
        total: 13,
      );
      // 1 / 13 * 100 = 7.69% -> 8%
      expect(partialSite.completionPercent, 8);
    });

    test('SiteActivityItemModel formattedDate', () {
      expect(sampleActivity.formattedDate, '2 Feb 2027');
    });
  });

  group('ActivitiesBloc', () {
    test('loads activities by site successfully', () async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.add(const LoadActivitiesBySite(view: 'mine'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          const ActivitiesLoading(),
          isA<ActivitiesLoaded>().having((s) => s.response.items.length, 'items.length', 1),
        ]),
      );
      bloc.close();
    });

    test('selects site and fetches site activities', () async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'mine',
      ));

      bloc.add(const SelectSiteForActivities(sampleSite));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<ActivitiesLoaded>()
              .having((s) => s.selectedSite?.siteId, 'siteId', 'site_123')
              .having((s) => s.isLoadingDetail, 'isLoadingDetail', true),
          isA<ActivitiesLoaded>()
              .having((s) => s.selectedSiteActivities?.items.length, 'items.length', 1)
              .having((s) => s.isLoadingDetail, 'isLoadingDetail', false),
        ]),
      );
      bloc.close();
    });

    test('LoadActivities loads all activities directly and extracts knownSites', () async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.add(const LoadActivities(view: 'mine'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<ActivitiesLoading>(),
          isA<ActivitiesLoaded>()
              .having((s) => s.activitiesResponse.items.length, 'items.length', 1)
              .having((s) => s.knownSites.length, 'knownSites.length', 1)
              .having((s) => s.knownSites.first.siteName, 'siteName', 'BPT')
              .having((s) => s.isLoadingActivities, 'isLoadingActivities', false),
        ]),
      );
      bloc.close();
    });

    test('ChangeActivitiesSiteFilter filters activities by selected site', () async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(ActivitiesLoaded(
        activitiesResponse: sampleSiteActivitiesResponse,
        knownSites: const [ActivitySiteOptionModel(siteId: 'site_123', siteName: 'BPT')],
        view: 'mine',
      ));

      bloc.add(const ChangeActivitiesSiteFilter('site_123'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<ActivitiesLoaded>()
              .having((s) => s.selectedSiteId, 'selectedSiteId', 'site_123')
              .having((s) => s.isLoadingActivities, 'isLoadingActivities', true),
          isA<ActivitiesLoaded>()
              .having((s) => s.selectedSiteId, 'selectedSiteId', 'site_123')
              .having((s) => s.activitiesResponse.items.length, 'items.length', 1)
              .having((s) => s.isLoadingActivities, 'isLoadingActivities', false),
        ]),
      );
      bloc.close();
    });
  });

  group('ActivitiesPage Widget Tests', () {
    testWidgets('Renders My Activities page with top cards and site list', (tester) async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'mine',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: false,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('My Governance'), findsOneWidget);
      expect(find.text('Filter'), findsOneWidget);
      expect(find.text('BPT · NA'), findsOneWidget);
      expect(find.text('CRRM Visit'), findsOneWidget);

      bloc.close();
    });

    testWidgets('Renders Team Activities page with role chips', (tester) async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'below',
        activitiesResponse: sampleSiteActivitiesResponse,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: true,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Team Governance'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('COO'), findsOneWidget);
      expect(find.text('Zonal Head'), findsOneWidget);

      bloc.close();
    });

    testWidgets('Flexible role chips show up to 2 lines and View more expands all on mobile', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const manyRolesResponse = ActivitiesBySiteResponseModel(
        items: [],
        view: 'below',
        belowRoles: [
          RoleOptionModel(role: 'CEO', label: 'CEO'),
          RoleOptionModel(role: 'COO', label: 'COO'),
          RoleOptionModel(role: 'OPS_HEAD', label: 'Operations Head'),
          RoleOptionModel(role: 'ZONE_HEAD', label: 'Zonal Head'),
          RoleOptionModel(role: 'CLUSTER_HEAD', label: 'Cluster Head'),
          RoleOptionModel(role: 'FIELD_EXEC', label: 'Field Executive'),
          RoleOptionModel(role: 'HR_LEAD', label: 'HR Lead'),
          RoleOptionModel(role: 'QUALITY_LEAD', label: 'Quality Lead'),
        ],
        total: 0,
        completed: 0,
        pending: 0,
        myRoleLabel: 'Admin',
      );

      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: manyRolesResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: manyRolesResponse,
        view: 'below',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: true,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // "View more" should be visible because 8+ chips exceed 2 lines on a 360px screen
      expect(find.textContaining('View more'), findsOneWidget);

      // Tap "View more"
      await tester.tap(find.textContaining('View more'));
      await tester.pumpAndSettle();

      // All chips are now visible, including the ones previously hidden
      expect(find.text('Quality Lead'), findsOneWidget);
      expect(find.text('Show less'), findsOneWidget);

      // Tap "Show less"
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();

      expect(find.textContaining('View more'), findsOneWidget);

      bloc.close();
    });

    testWidgets('Tapping site opens detail view and tapping All sites returns', (tester) async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'mine',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: false,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Dispatch SelectSiteForActivities to open detail view
      bloc.add(const SelectSiteForActivities(sampleSite));
      await tester.pumpAndSettle();

      // In detail view, should see 'All sites' and 4 count cards
      expect(find.text('All sites'), findsOneWidget);
      expect(find.text('Scheduled'), findsWidgets);
      expect(find.text('Assigned'), findsOneWidget);
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Overdue'), findsOneWidget);

      // Tap All sites to return
      await tester.tap(find.text('All sites'));
      await tester.pumpAndSettle();

      // Main view again
      expect(find.text('My Governance'), findsOneWidget);

      bloc.close();
    });

    testWidgets('Tapping role chip shows loader until new values arrive', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final completer = Completer<SiteActivitiesResponseModel>();
      var callCount = 0;

      final mockSource = DelayActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
        onGetActivities: () {
          callCount++;
          if (callCount > 1) {
            return completer.future;
          }
          return Future.value(sampleSiteActivitiesResponse);
        },
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'below',
        activitiesResponse: sampleSiteActivitiesResponse,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: true,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // State is initially loaded with BPT activity
      expect(find.text('BPT · NA'), findsOneWidget);

      // Now tap on 'COO' role chip with in-flight response
      await tester.tap(find.text('COO'));
      await tester.pump();

      // While request is in-flight, loader is visible!
      expect(find.text('Loading activities...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Now complete the response
      completer.complete(sampleSiteActivitiesResponse);
      await tester.pumpAndSettle();

      // Loader is gone and activities are visible
      expect(find.text('Loading activities...'), findsNothing);
      expect(find.text('BPT · NA'), findsOneWidget);

      bloc.close();
    });

    testWidgets('Renders compact mobile view without overflow and toggles between Card and Table in detail view', (tester) async {
      // Simulate mobile phone screen dimensions (375x667)
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'mine',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: false,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Mobile compact metric bar displays Total, Completed, Pending
      expect(find.text('Total'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('BPT · NA'), findsOneWidget);

      // Card View is active by default and displays rich activity card
      expect(find.text('Cards'), findsOneWidget);
      expect(find.text('Table'), findsOneWidget);
      expect(find.text('CRRM Visit'), findsOneWidget);
      expect(find.text('2 Feb 2027'), findsOneWidget);
      expect(find.text('BPT_0001'), findsOneWidget);

      // Switch to Table View
      await tester.tap(find.text('Table'));
      await tester.pumpAndSettle();

      // DataTable is rendered
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Frequency'), findsOneWidget);
      expect(find.text('Site'), findsOneWidget);
      expect(find.text('Activity'), findsOneWidget);

      // Switch back to Card View
      await tester.tap(find.text('Cards'));
      await tester.pumpAndSettle();

      expect(find.text('CRRM Visit'), findsOneWidget);

      bloc.close();
    });

    testWidgets('Tapping on activity opens ActivityExecutionView, submits visit with green completed stepper and disabled fields, and opens MOM step', (tester) async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'mine',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: false,
            bloc: bloc,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Tap directly on the activity card
      expect(find.text('CRRM Visit'), findsOneWidget);
      await tester.tap(find.text('CRRM Visit'));
      await tester.pumpAndSettle();

      // ActivityExecutionView should now be visible with small Activity Master button in header
      expect(find.text('Activities > ACT-09006'), findsOneWidget);
      expect(find.textContaining('Visit Details'), findsWidgets);
      expect(find.textContaining('MOM'), findsWidgets);
      expect(find.text('Activity Master'), findsOneWidget);
      expect(find.text('Execution Flow'), findsNothing);

      // Tapping small Activity Master button shows details & Execution Flow in bottom sheet
      await tester.tap(find.text('Activity Master'));
      await tester.pumpAndSettle();
      expect(find.text('Execution Flow'), findsOneWidget);
      expect(find.text('See Attendance'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Step 1: only Complete button is shown (never Send MOM)
      expect(find.widgetWithText(ElevatedButton, 'Complete'), findsWidgets);
      expect(find.text('Complete → Send MOM'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsNothing);

      // Select Client Met explicitly before completing
      await tester.ensureVisible(find.text('Yes').first);
      await tester.tap(find.text('Yes').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.widgetWithText(ElevatedButton, 'Complete').last,
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
      await tester.pumpAndSettle();

      expect(mockSource.completeCallCount, 1);
      expect(mockSource.momCallCount, 0);

      // After visit is completed, auto-advances to Step 2: MOM & Email (shows Send MOM, hides Complete)
      expect(find.text('2. MOM & Email'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, 'Complete'), findsNothing);
      expect(find.text('prem@gmail.com'), findsWidgets);
      expect(find.text('POINTS DISCUSSED'), findsOneWidget);

      // Tap back onto Step 1 in stepper: Send MOM must NOT appear on Step 1
      await tester.ensureVisible(find.textContaining('Checklist').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Checklist').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('Visit Details'), findsWidgets);
      expect(find.byIcon(Icons.check), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsNothing);

      // Return to Step 2 MOM and send MOM
      await tester.tap(find.text('MOM & Email'));
      await tester.pumpAndSettle();

      // Wait for visit-submitted SnackBar to dismiss before tapping sticky bottom bar button
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsWidgets);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Send MOM').first);
      await tester.pumpAndSettle();
      expect(mockSource.momCallCount, 1);

      // Automatically transitions to Action Points tab on MOM send, showing Sent badge & Completed metrics
      expect(find.text('Sent'), findsOneWidget);
      expect(find.text('Completed'), findsWidgets);

      // Tap Back to return to activities
      await tester.ensureVisible(find.text('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      expect(find.text('My Governance'), findsOneWidget);

      bloc.close();
    });

    testWidgets('ActivityExecutionView renders without any horizontal overflow on narrow mobile screens (360px)', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );

      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(const ActivitiesLoaded(
        response: sampleBySiteResponse,
        view: 'mine',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: ActivitiesPage(
            isTeam: false,
            bloc: bloc,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open activity execution view directly
      FlutterErrorDetails? caughtDetails;
      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        caughtDetails = details;
      };

      await tester.tap(find.text('CRRM Visit'));
      await tester.pumpAndSettle();

      FlutterError.onError = oldOnError;

      expect(find.text('Activities > ACT-09006'), findsOneWidget);
      expect(find.text('Save Draft'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, 'Complete'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsNothing);
      expect(caughtDetails, isNull);

      // Tapping step 2 without submitting visit details allows proceeding to MOM
      await tester.tap(find.text('MOM'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please submit visit details first before proceeding to MOM.'),
        findsNothing,
      );
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsOneWidget);

      // Navigate back to step 1 (Checklist & Visit Details) to submit visit
      await tester.tap(find.text('Checklist'));
      await tester.pumpAndSettle();

      // Select Client Met explicitly before completing
      await tester.ensureVisible(find.text('Yes').first);
      await tester.tap(find.text('Yes').first);
      await tester.pumpAndSettle();

      // Tapping 'Complete' opens the confirmation dialog
      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').first);
      await tester.pumpAndSettle();

      expect(find.text('Submit Visit'), findsOneWidget);
      expect(
        find.text('After Submit You Will Move To MOM & Email To Send The Client Communication.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ElevatedButton, 'Complete'), findsWidgets);

      // Tapping Complete in dialog submits complete API only and transitions to Step 2
      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
      await tester.pumpAndSettle();

      expect(find.text('Submit Visit'), findsNothing);
      expect(mockSource.completeCallCount, 1);
      expect(mockSource.momCallCount, 0);
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsWidgets);

      bloc.close();
    });

    testWidgets('ActivityExecutionView shows Complete button and hits complete API even when checklist is empty', (tester) async {
      final emptyChecklistDetail = ActivityDetailModel(
        activity: sampleActivityDetail.activity.copyWith(template: const []),
        site: sampleActivityDetail.site,
      );
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
        overrideDetail: emptyChecklistDetail,
      );
      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(ActivitiesLoaded(
        response: sampleBySiteResponse,
        selectedActivityDetail: emptyChecklistDetail,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityExecutionView(
              activityDetail: emptyChecklistDetail,
              isSubmittingVisit: false,
              isSendingMom: false,
              bloc: bloc,
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 Items'), findsOneWidget);
      expect(find.text('No checklist items configured for this activity.'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Complete'), findsWidgets);
      expect(find.widgetWithText(ElevatedButton, 'Send MOM'), findsNothing);

      // Select Client Met explicitly before completing
      await tester.ensureVisible(find.text('Yes').first);
      await tester.tap(find.text('Yes').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.widgetWithText(ElevatedButton, 'Complete').last,
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
      await tester.pumpAndSettle();

      expect(mockSource.completeCallCount, 1);
      expect(mockSource.momCallCount, 0);
      expect(mockSource.lastCompleteAnswers, isEmpty);

      bloc.close();
    });

    testWidgets('Walk Around Checklist paginates 10 by 10 with View All and hides button when all items are shown', (tester) async {
      final items = List.generate(
        23,
        (i) => ActivityTemplateItemModel(
          key: 'k_$i',
          title: 'Checklist Item ${i + 1}',
          sortOrder: i,
        ),
      );
      final longChecklistDetail = ActivityDetailModel(
        activity: sampleActivityDetail.activity.copyWith(template: items),
        site: sampleActivityDetail.site,
      );
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
        overrideDetail: longChecklistDetail,
      );
      final bloc = ActivitiesBloc(remoteDataSource: mockSource);
      bloc.emit(ActivitiesLoaded(
        response: sampleBySiteResponse,
        selectedActivityDetail: longChecklistDetail,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityExecutionView(
              activityDetail: longChecklistDetail,
              isSubmittingVisit: false,
              isSendingMom: false,
              bloc: bloc,
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Page 1: first 10 visible, 11th hidden, View All (+10) visible
      expect(find.text('Checklist Item 1'), findsOneWidget);
      expect(find.text('Checklist Item 10'), findsOneWidget);
      expect(find.text('Checklist Item 11'), findsNothing);
      expect(find.text('Showing 10 of 23'), findsOneWidget);
      expect(find.text('View All (+10)'), findsOneWidget);

      await tester.ensureVisible(find.text('View All (+10)'));
      await tester.tap(find.text('View All (+10)'));
      await tester.pumpAndSettle();

      // Page 2: 20 visible, 21st hidden, View All (+3) visible
      expect(find.text('Checklist Item 20'), findsOneWidget);
      expect(find.text('Checklist Item 21'), findsNothing);
      expect(find.text('Showing 20 of 23'), findsOneWidget);
      expect(find.text('View All (+3)'), findsOneWidget);

      await tester.ensureVisible(find.text('View All (+3)'));
      await tester.tap(find.text('View All (+3)'));
      await tester.pumpAndSettle();

      // Page 3: all 23 visible and View All hidden
      expect(find.text('Checklist Item 23'), findsOneWidget);
      expect(find.textContaining('View All'), findsNothing);
      expect(find.textContaining('Showing '), findsNothing);

      bloc.close();
    });

    testWidgets('ActivityExecutionView tapping See Attendance inside Activity Master sheet shows under progress SnackBar', (tester) async {
      final mockSource = MockActivitiesRemoteDataSource(
        bySiteResponse: sampleBySiteResponse,
        siteActivitiesResponse: sampleSiteActivitiesResponse,
      );
      final bloc = ActivitiesBloc(remoteDataSource: mockSource);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityExecutionView(
              activityDetail: sampleActivityDetail,
              isSubmittingVisit: false,
              isSendingMom: false,
              bloc: bloc,
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Activity Master'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('See Attendance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('See Attendance'));
      await tester.pumpAndSettle();

      expect(find.text('Attendance is under progress'), findsOneWidget);

      bloc.close();
    });

    test('ActivityItemDetailModel correctly sets isCompleted and isMomSent for COMPLETED activity', () {
      final json = {
        'id': '09006f56-0127-43ab-98d2-d6b5ee528b16',
        'siteId': 'ef261f20-3171-4f37-bb12-ad3ca34dbd18',
        'role': 'CRRM',
        'kind': 'GOVERNANCE',
        'title': 'CRRM Visit',
        'status': 'COMPLETED',
        'scheduledDate': '2027-01-30',
        'dueDate': '2027-01-30',
        'visitDate': '2026-11-18',
        'completionNote': 'Visit date: 2026-11-18\nClient met: Yes\nNote: Kishore test\nMOM required',
        'mom': <String, dynamic>{},
      };

      final model = ActivityItemDetailModel.fromJson(json);
      expect(model.isCompleted, isTrue);
      expect(model.isMomSent, isFalse);
      expect(model.clientMet, isTrue);
    });

    test('HiveStorage.isClusterExecutive identifies Cluster Executive and hides roles and draft sites', () {
      HiveStorage.mockUserRole = 'CLUSTER_EXECUTIVE';
      expect(HiveStorage.isClusterExecutive, isTrue);
      expect(HiveStorage.isClusterHead, isFalse);

      HiveStorage.mockUserRole = 'CLUSTER_HEAD';
      expect(HiveStorage.isClusterHead, isTrue);
      expect(HiveStorage.isClusterExecutive, isFalse);

      HiveStorage.mockUserRole = 'CRRM';
      expect(HiveStorage.isClusterExecutive, isFalse);
      HiveStorage.mockUserRole = null;
    });

    testWidgets(
      'Checklist and Client Met have no default selection and require manual selection before completing',
      (tester) async {
        final items = const [
          ActivityTemplateItemModel(
            key: 'k_1',
            title: 'Sofas & crevices areas',
            sortOrder: 0,
          ),
          ActivityTemplateItemModel(
            key: 'k_2',
            title: 'Odour check',
            sortOrder: 1,
          ),
        ];
        final detailWithChecklist = ActivityDetailModel(
          activity: sampleActivityDetail.activity.copyWith(template: items),
          site: sampleActivityDetail.site,
        );
        final mockSource = MockActivitiesRemoteDataSource(
          bySiteResponse: sampleBySiteResponse,
          siteActivitiesResponse: sampleSiteActivitiesResponse,
          overrideDetail: detailWithChecklist,
        );
        final bloc = ActivitiesBloc(remoteDataSource: mockSource);
        bloc.emit(
          ActivitiesLoaded(
            response: sampleBySiteResponse,
            selectedActivityDetail: detailWithChecklist,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ActivityExecutionView(
                activityDetail: detailWithChecklist,
                isSubmittingVisit: false,
                isSendingMom: false,
                bloc: bloc,
                onBack: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially nothing is selected for checklist items or Client Met
        expect(find.textContaining('0/2 Answered'), findsOneWidget);
        expect(find.textContaining('Client Met Not selected'), findsOneWidget);

        // Attempting Complete without selections blocks submission & flags rows
        await tester.ensureVisible(
          find.widgetWithText(ElevatedButton, 'Complete').last,
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
        await tester.pumpAndSettle();

        expect(mockSource.completeCallCount, 0);
        expect(find.text('Checklist Incomplete'), findsOneWidget);
        expect(find.text('Please select Yes, No, or NA'), findsWidgets);

        // Dismiss snackbar if visible by advancing time, then select answers manually
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Checklist item 1 -> Yes, item 2 -> NA (0: item1 Yes, 1: item2 Yes, 2: Client Met Yes)
        await tester.ensureVisible(find.text('Sofas & crevices areas'));
        await tester.tap(find.text('Yes').at(0));
        await tester.pumpAndSettle();
        await tester.tap(find.text('NA').at(1));
        await tester.pumpAndSettle();

        // Trying Complete while Client Met is still unselected blocks with Client Met error
        await tester.ensureVisible(
          find.widgetWithText(ElevatedButton, 'Complete').last,
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
        await tester.pumpAndSettle();

        expect(mockSource.completeCallCount, 0);
        expect(find.text('Client Met Required'), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Now select Client Met -> Yes and complete
        await tester.ensureVisible(find.text('Client Met *'));
        await tester.tap(find.text('Yes').last);
        await tester.pumpAndSettle();

        expect(find.textContaining('2/2 Answered'), findsOneWidget);
        expect(find.textContaining('Client Met Yes'), findsOneWidget);

        await tester.ensureVisible(
          find.widgetWithText(ElevatedButton, 'Complete').last,
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Complete').last);
        await tester.pumpAndSettle();

        expect(mockSource.completeCallCount, 1);
        expect(mockSource.lastCompleteAnswers, [
          {'key': 'k_1', 'status': 'OK', 'remarks': ''},
          {'key': 'k_2', 'status': 'NA', 'remarks': ''},
        ]);

        bloc.close();
      },
    );

    testWidgets(
      'Mobile system back inside Governance execution closes detail first, then returns to Dashboard',
      (tester) async {
        final mockSource = MockActivitiesRemoteDataSource(
          bySiteResponse: sampleBySiteResponse,
          siteActivitiesResponse: sampleSiteActivitiesResponse,
        );
        final bloc = ActivitiesBloc(remoteDataSource: mockSource);
        bloc.emit(
          const ActivitiesLoaded(
            response: sampleBySiteResponse,
            view: 'mine',
          ),
        );

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => AppShell(
                initialPageIndex: 6,
                pages: [
                  const Scaffold(body: Center(child: Text('Home Dashboard'))),
                  const Scaffold(body: Text('Sites')),
                  const Scaffold(body: Text('Renewals')),
                  const Scaffold(body: Text('Drafts')),
                  const Scaffold(body: Text('Transition')),
                  const Scaffold(body: Text('Create')),
                  ActivitiesPage(
                    isTeam: false,
                    bloc: bloc,
                  ),
                ],
              ),
            ),
          ],
        );

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        // Open an activity inside Governance
        await tester.tap(find.text('CRRM Visit'));
        await tester.pumpAndSettle();
        expect(find.text('Activities > ACT-09006'), findsOneWidget);

        // First system back closes ActivityExecutionView back to My Governance list
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Activities > ACT-09006'), findsNothing);
        expect(find.text('My Governance'), findsOneWidget);

        // Second system back returns from My Governance to Home Dashboard
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Home Dashboard'), findsOneWidget);
        expect(tester.takeException(), isNull);

        bloc.close();
      },
    );
  });
}

