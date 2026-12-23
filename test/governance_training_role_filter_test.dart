import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/location_service.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart';
import 'package:propcare_governance/features/activities/data/models/activity_site_summary_model.dart';
import 'package:propcare_governance/features/activities/data/models/checklist_report_model.dart';
import 'package:propcare_governance/features/activities/data/models/site_activity_item_model.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_event.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_state.dart';
import 'package:propcare_governance/features/activities/presentation/governance_role_filter.dart';
import 'package:propcare_governance/features/activities/presentation/pages/activities_page.dart';

const _counts = SiteActivityCountsModel(
  today: 0,
  upcoming: 1,
  pending: 1,
  overdue: 0,
  all: 1,
  scheduled: 1,
  assigned: 0,
  completed: 0,
  summaryOverdue: 0,
);

const _transitionRolesResponse = SiteActivitiesResponseModel(
  items: [
    SiteActivityItemModel(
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
    ),
  ],
  total: 1,
  limit: 10,
  offset: 0,
  counts: _counts,
  view: 'overall',
  myRole: 'CRRM',
  myRoleLabel: 'CRRM / Super Admin',
  belowRoles: [
    BelowRoleItemModel(role: 'FIELD_EXEC', label: 'Field Executive'),
    BelowRoleItemModel(role: 'LD_HEAD', label: 'L&D Head'),
    BelowRoleItemModel(role: 'LD', label: 'Transition'),
    BelowRoleItemModel(role: 'LD_LEAD', label: 'L&D Lead'),
  ],
);

class _CapturingActivitiesDataSource implements ActivitiesRemoteDataSource {
  String? lastView;
  String? lastKind;
  String? lastRole;
  String? lastDueFrom;
  String? lastDueTo;
  int getActivitiesCalls = 0;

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
    String? clientType,
    String? dueFrom,
    String? dueTo,
    String? kind,
    bool ops = false,
    bool includeTraining = false,
  }) async {
    getActivitiesCalls++;
    lastView = view;
    lastKind = kind;
    lastRole = role;
    lastDueFrom = dueFrom;
    lastDueTo = dueTo;
    return _transitionRolesResponse;
  }

  @override
  Future<ActivitiesBySiteResponseModel> getActivitiesBySite({
    required String view,
    String? zoneId,
    String? clusterId,
    String? status,
    String? role,
  }) async {
    return const ActivitiesBySiteResponseModel(
      items: [],
      pending: 0,
      completed: 0,
      total: 0,
      view: 'overall',
      myRoleLabel: 'CRRM / Super Admin',
    );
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
    return _transitionRolesResponse;
  }

  @override
  Future<ActivityDetailModel> getActivityDetail(String activityId) async {
    throw UnimplementedError();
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
    throw UnimplementedError();
  }

  @override
  Future<ActivityItemDetailModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<ActivityItemDetailModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<bool> sendLocationPing({
    required String activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async =>
      true;

  @override
  Future<List<Map<String, dynamic>>> getLocationTrail(String activityId) async =>
      [];

  @override
  Future<Map<String, dynamic>> getLocationTrailFull(String activityId) async =>
      {};

  @override
  Future<List<Map<String, dynamic>>> getMyTracking({bool activeOnly = false}) async =>
      [];

  @override
  Future<List<Map<String, dynamic>>> getLiveTracking({
    bool activeOnly = true,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async =>
      [];

  @override
  Future<Map<String, dynamic>> getLiveTrackingFull({
    bool activeOnly = false,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async =>
      {};

  @override
  Future<ChecklistReportResponseModel> getChecklistBySite({
    int offset = 0,
    int limit = 10,
  }) async {
    return const ChecklistReportResponseModel(items: []);
  }

  @override
  Future<SiteChecklistDetailResponseModel> getChecklistDetailBySite(
    String siteId,
  ) async {
    return SiteChecklistDetailResponseModel(
      siteId: siteId,
      siteName: 'Test',
      items: const [],
    );
  }

  @override
  Future<bool> saveChecklistAnswers({
    required String activityId,
    required List<Map<String, dynamic>> answers,
  }) async {
    return true;
  }
}

void main() {
  setUp(() {
    MetaService.instance.setMockMeta(const MetaDataModel(
      users: [],
      sites: [MetaSiteModel(id: 'site_1', name: 'BPT')],
      units: [],
    ));
  });

  group('Governance Training role mapping', () {
    test('replaces Transition with Training and leaves other L&D roles', () {
      final mapped = mapGovernanceRoleOptions(const [
        (role: 'FIELD_EXEC', label: 'Field Executive'),
        (role: 'LD_HEAD', label: 'L&D Head'),
        (role: 'LD', label: 'Transition'),
        (role: 'LD_LEAD', label: 'L&D Lead'),
      ]);

      expect(
        mapped.map((r) => r.label).toList(),
        ['Field Executive', 'L&D Head', 'Training', 'L&D Lead'],
      );
      expect(mapped[2].role, kGovernanceTrainingFilterValue);
    });

    test('Training filter uses kind=TRAINING and omits role', () {
      expect(governanceActivitiesApiRole('TRAINING'), isNull);
      expect(
        governanceActivitiesApiKind(role: 'TRAINING', baseKind: null),
        'TRAINING',
      );
      expect(governanceActivitiesApiRole('FIELD_EXEC'), 'FIELD_EXEC');
      expect(
        governanceActivitiesApiKind(role: 'FIELD_EXEC', baseKind: null),
        isNull,
      );
    });
  });

  group('Governance Training role API', () {
    test('applying Training queries overall activities with kind=TRAINING',
        () async {
      final source = _CapturingActivitiesDataSource();
      final bloc = ActivitiesBloc(remoteDataSource: source);

      bloc.add(const LoadActivities(
        view: 'overall',
        dueFrom: '2026-12-01',
        dueTo: '2026-12-31',
      ));
      await bloc.stream.firstWhere((s) => s is ActivitiesLoaded);

      bloc.add(const ApplyActivitiesFilters(
        role: 'TRAINING',
        dueFrom: '2026-12-01',
        dueTo: '2026-12-31',
      ));
      await bloc.stream.firstWhere(
        (s) => s is ActivitiesLoaded && s.selectedRole == 'TRAINING',
      );

      expect(source.lastView, 'overall');
      expect(source.lastKind, 'TRAINING');
      expect(source.lastRole, isNull);
      expect(source.lastDueFrom, '2026-12-01');
      expect(source.lastDueTo, '2026-12-31');

      final loaded = bloc.state as ActivitiesLoaded;
      expect(loaded.kind, 'TRAINING');
      expect(loaded.baseKind, isNull);
      expect(
        loaded.activitiesResponse.belowRoles.map((r) => r.label),
        contains('Transition'),
      );

      await bloc.close();
    });
  });

  testWidgets('Overall Governance role filter shows Training instead of Transition',
      (tester) async {
    final source = _CapturingActivitiesDataSource();
    final bloc = ActivitiesBloc(remoteDataSource: source);
    bloc.emit(ActivitiesLoaded(
      view: 'overall',
      activitiesResponse: _transitionRolesResponse,
    ));

    await tester.pumpWidget(
      MaterialApp(
        home: ActivitiesPage(
          isTeam: false,
          isOverall: true,
          bloc: bloc,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();

    expect(find.text('Filter Overall Governance'), findsOneWidget);
    await tester.tap(find.text('All Roles'));
    await tester.pumpAndSettle();

    expect(find.text('Training'), findsWidgets);
    expect(find.text('Transition'), findsNothing);
    expect(find.text('L&D Head'), findsOneWidget);

    await bloc.close();
  });
}
