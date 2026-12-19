import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/features/mom/data/datasources/mom_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/mom_activity_model.dart';
import 'package:propcare_governance/features/mom/data/models/mom_by_site_model.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_bloc.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_event.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_state.dart';
import 'package:propcare_governance/features/mom/presentation/pages/mom_page.dart';

class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      jsonEncode({
        'items': [
          {
            'id': 'act-1',
            'siteId': 'site-1',
            'siteName': 'Apple',
            'zoneName': 'Tamil Nadu',
            'clusterName': 'OMR',
            'role': 'EHS',
            'title': 'EHS Audit',
            'status': 'COMPLETED',
            'mom': {},
          }
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeMomDataSource implements MomRemoteDataSource {
  Map<String, dynamic>? lastFilterCall;
  int filterCallCount = 0;
  List<MomActivityModel> activitiesToReturn;

  _FakeMomDataSource({List<MomActivityModel>? activities})
      : activitiesToReturn = activities ??
            [
              const MomActivityModel(
                id: 'act-1',
                siteId: 'site-1',
                siteName: 'Apple',
                siteCode: 'AP01',
                zoneName: 'Tamil Nadu',
                clusterName: 'OMR',
                role: 'EHS',
                roleLabel: 'EHS',
                kind: 'GOVERNANCE',
                title: 'Field Executive Visit',
                code: 'ACT-1',
                scheduledDate: '2026-12-08',
                dueDate: '2026-12-08',
                status: 'COMPLETED',
                statusLabel: 'Pending',
                mom: MomDetailInfoModel(),
              ),
              MomActivityModel(
                id: 'act-2',
                siteId: 'site-2',
                siteName: 'Orange',
                siteCode: 'OR01',
                zoneName: 'Karnataka',
                clusterName: 'Whitefield',
                role: 'CRRM',
                roleLabel: 'CRRM',
                kind: 'GOVERNANCE',
                title: 'Cluster Executive Visit',
                code: 'ACT-2',
                scheduledDate: '2026-12-09',
                dueDate: '2026-12-09',
                status: 'COMPLETED',
                statusLabel: 'Sent',
                mom: const MomDetailInfoModel(sentAt: '2026-12-09T10:00:00Z'),
              ),
            ];

  @override
  Future<MomActivitiesResult> getGovernanceActivities({
    String? zoneId,
    String? clusterId,
    String? siteId,
    String? fromDate,
    String? toDate,
    String? dueFrom,
    String? dueTo,
    String? tab,
    bool? ops,
    String? role,
    String? kind,
    int limit = 200,
    int offset = 0,
  }) async {
    filterCallCount++;
    lastFilterCall = {
      'zoneId': zoneId,
      'clusterId': clusterId,
      'siteId': siteId,
      'fromDate': fromDate,
      'toDate': toDate,
      'dueFrom': dueFrom,
      'dueTo': dueTo,
      'limit': limit,
      'offset': offset,
    };
    return MomActivitiesResult(
      items: activitiesToReturn,
      pending: activitiesToReturn.where((a) => a.isPending).length,
      completed: activitiesToReturn.where((a) => a.isSent).length,
      total: activitiesToReturn.length,
      filteredTotal: activitiesToReturn.length,
    );
  }

  @override
  Future<MomBySiteModel> getMomBySite() async {
    return const MomBySiteModel(
      items: [
        MomSiteItemModel(
          siteId: 'site-1',
          siteName: 'Apple',
          siteCode: 'AP01',
          siteCity: 'Chennai',
          siteClientType: 'A',
          zoneName: 'Tamil Nadu',
          clusterName: 'OMR',
          siteStatus: 'LIVE',
          pending: 1,
          completed: 0,
          total: 1,
        ),
      ],
      pending: 1,
      completed: 1,
    );
  }

  @override
  Future<List<MomActivityModel>> getSiteMomActivities({
    required String siteId,
  }) async {
    return activitiesToReturn.where((a) => a.siteId == siteId).toList();
  }

  @override
  Future<MomActivityModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
    return activitiesToReturn.first;
  }

  @override
  Future<MomActivityModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    return activitiesToReturn.first;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('MomRemoteDataSourceImpl getGovernanceActivities query params', () {
    test('passes zoneId, clusterId, siteId, fromDate, toDate to /activities/mom',
        () async {
      final adapter = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'))
        ..httpClientAdapter = adapter;

      final ds = MomRemoteDataSourceImpl(dio: dio);
      final result = await ds.getGovernanceActivities(
        zoneId: '195d3533-42be-450d-860a-4070d7084e82',
        clusterId: '51fa47fd-1023-4659-bd49-9edcfff40655',
        siteId: 'site-uuid-1',
        fromDate: '2026-12-07',
        toDate: '2026-12-13',
        limit: 10,
        offset: 0,
      );

      expect(result.items.length, 1);
      expect(adapter.lastRequest?.path, '/activities/mom');
      final qp = adapter.lastRequest!.queryParameters;
      expect(qp['zoneId'], '195d3533-42be-450d-860a-4070d7084e82');
      expect(qp['clusterId'], '51fa47fd-1023-4659-bd49-9edcfff40655');
      expect(qp['siteId'], 'site-uuid-1');
      expect(qp['fromDate'], '2026-12-07');
      expect(qp['toDate'], '2026-12-13');
      // Web MOM This Month uses fromDate/toDate only — no due* mirror.
      expect(qp.containsKey('dueFrom'), isFalse);
      expect(qp.containsKey('dueTo'), isFalse);
      expect(qp['limit'], 10);
      expect(qp['offset'], 0);
    });

    test('omits null and empty filter params', () async {
      final adapter = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'))
        ..httpClientAdapter = adapter;

      final ds = MomRemoteDataSourceImpl(dio: dio);
      await ds.getGovernanceActivities(zoneId: '', clusterId: null);

      final qp = adapter.lastRequest!.queryParameters;
      expect(qp.containsKey('zoneId'), isFalse);
      expect(qp.containsKey('clusterId'), isFalse);
      expect(qp.containsKey('siteId'), isFalse);
      expect(qp.containsKey('fromDate'), isFalse);
      expect(qp.containsKey('toDate'), isFalse);
    });
  });

  group('MomBloc ApplyMomFilters', () {
    test('dispatches filtered API params and returns 0 counts when empty',
        () async {
      final ds = _FakeMomDataSource();
      final bloc = MomBloc(dataSource: ds);

      bloc.add(const LoadMomBySite());
      await pumpEventQueue();
      expect((bloc.state as MomLoaded).allCount, 2);

      // Apply filter returning empty list
      ds.activitiesToReturn = [];
      bloc.add(const ApplyMomFilters(
        zoneId: 'zone-tn',
        clusterId: 'cluster-omr',
        siteId: 'site-1',
        datePreset: 'this_week',
        fromDate: '2026-12-07',
        toDate: '2026-12-13',
      ));
      await pumpEventQueue();

      expect(ds.lastFilterCall?['zoneId'], 'zone-tn');
      expect(ds.lastFilterCall?['clusterId'], 'cluster-omr');
      expect(ds.lastFilterCall?['siteId'], 'site-1');
      expect(ds.lastFilterCall?['fromDate'], '2026-12-07');
      expect(ds.lastFilterCall?['toDate'], '2026-12-13');

      final filteredState = bloc.state as MomLoaded;
      expect(filteredState.hasActiveFilters, isTrue);
      expect(filteredState.allCount, 0);
      expect(filteredState.pendingCount, 0);
      expect(filteredState.completedCount, 0);
      expect(filteredState.filteredItems, isEmpty);

      await bloc.close();
    });
  });

  group('MomPage filter bar widget tests', () {
    setUp(() {
      MetaService.instance.setMockMeta(
        const MetaDataModel(
          units: [
            MetaUnitModel(
              id: 'zone-tn',
              name: 'Tamil Nadu',
              code: 'TN',
              kind: 'ZONE',
            ),
            MetaUnitModel(
              id: 'zone-ka',
              name: 'Karnataka',
              code: 'KA',
              kind: 'ZONE',
            ),
            MetaUnitModel(
              id: 'cluster-omr',
              name: 'OMR',
              code: 'OMR',
              kind: 'CLUSTER',
              parentId: 'zone-tn',
              zoneId: 'zone-tn',
            ),
            MetaUnitModel(
              id: 'cluster-wf',
              name: 'Whitefield',
              code: 'WF',
              kind: 'CLUSTER',
              parentId: 'zone-ka',
              zoneId: 'zone-ka',
            ),
            MetaUnitModel(
              id: 'zone-unused',
              name: 'Unused Random Zone',
              code: 'UN',
              kind: 'ZONE',
            ),
          ],
          sites: [
            MetaSiteModel(
              id: 'site-1',
              name: 'Apple',
              zoneId: 'zone-tn',
              clusterId: 'cluster-omr',
            ),
            MetaSiteModel(
              id: 'site-2',
              name: 'Orange',
              zoneId: 'zone-ka',
              clusterId: 'cluster-wf',
            ),
            MetaSiteModel(
              id: 'site-random-1',
              name: 'Random Irrelevant Site',
              zoneId: 'zone-tn',
              clusterId: 'cluster-omr',
            ),
            MetaSiteModel(
              id: 'site-random-2',
              name: 'Unused Company Site',
              zoneId: 'zone-unused',
            ),
          ],
        ),
      );
    });

    testWidgets(
      'opens simplified Filter sheet, scopes Sites strictly to current MOM list, and applies filters',
      timeout: const Timeout(Duration(seconds: 15)),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ds = _FakeMomDataSource();
        final bloc = MomBloc(dataSource: ds)..add(const LoadMomBySite());
        await bloc.stream.firstWhere((s) => s is MomLoaded);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MomPage(bloc: bloc),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Compact single Filter trigger beside Search box
        expect(find.text('Filter'), findsOneWidget);
        expect(find.text('All Zones'), findsNothing);

        // Open simplified Filter bottom sheet
        await tester.tap(find.text('Filter'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Filter MOM Visits'), findsOneWidget);
        expect(find.text('All Zones'), findsOneWidget);
        expect(find.text('All Clusters'), findsOneWidget);
        expect(find.text('All Sites'), findsOneWidget);
        expect(find.text('All Dates'), findsOneWidget);

        // Check Sites dropdown ONLY shows relevant sites in current MOM list
        await tester.tap(find.text('All Sites'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.descendant(
            of: find.byType(DropdownMenuItem<int>),
            matching: find.text('Apple'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(DropdownMenuItem<int>),
            matching: find.text('Orange'),
          ),
          findsOneWidget,
        );
        expect(find.text('Random Irrelevant Site'), findsNothing);
        expect(find.text('Unused Company Site'), findsNothing);
        // Pick Apple then clear back via Zone change
        await tester.tap(find.text('Apple').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Select Zone -> Tamil Nadu (also confirm unused random zone is omitted)
        await tester.tap(find.text('All Zones'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Unused Random Zone'), findsNothing);
        await tester.tap(find.text('Tamil Nadu').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Cluster dropdown cascades to show OMR and not Whitefield
        await tester.tap(find.text('All Clusters'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.descendant(
            of: find.byType(DropdownMenuItem<int>),
            matching: find.text('Whitefield'),
          ),
          findsNothing,
        );
        await tester.tap(find.text('OMR').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Select Date preset -> This Week (populates From/To dates)
        await tester.tap(find.text('All Dates'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('This Week').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Tap Apply
        await tester.tap(find.text('Apply'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(ds.lastFilterCall?['zoneId'], 'zone-tn');
        expect(ds.lastFilterCall?['clusterId'], 'cluster-omr');
        expect(
          ds.lastFilterCall?['fromDate']?.toString(),
          matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
        );
        expect(
          ds.lastFilterCall?['toDate']?.toString(),
          matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
        );

        // Active filter summary strip + Clear button visible
        expect(find.text('Zone: Tamil Nadu'), findsOneWidget);
        expect(find.text('Cluster: OMR'), findsOneWidget);
        expect(find.text('Clear'), findsOneWidget);

        // Tap Clear
        await tester.tap(find.text('Clear'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(ds.lastFilterCall?['zoneId'], isNull);
        expect(ds.lastFilterCall?['clusterId'], isNull);
        expect(ds.lastFilterCall?['fromDate'], isNull);
        expect(ds.lastFilterCall?['toDate'], isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        addTearDown(bloc.close);
      },
    );
  });
}
