import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/mom/data/datasources/mom_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/mom_activity_model.dart';
import 'package:propcare_governance/features/mom/data/models/mom_by_site_model.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_bloc.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_event.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_state.dart';
import 'package:propcare_governance/features/mom/presentation/pages/mom_page.dart';

class MockMomRemoteDataSource implements MomRemoteDataSource {
  final List<MomActivityModel> dummyActivities;
  Map<String, dynamic>? lastSentPayload;
  String? lastSentActivityId;
  Duration delay;

  MockMomRemoteDataSource({
    List<MomActivityModel>? activities,
    this.delay = Duration.zero,
  })
      : dummyActivities = activities ??
            [
              MomActivityModel(
                id: 'act-1',
                siteId: 'site-apple',
                siteName: 'Apple',
                siteCode: 'apple1126001',
                zoneName: 'Tamil Nadu',
                clusterName: 'OMR',
                role: 'EHS',
                roleLabel: 'EHS',
                kind: 'GOVERNANCE',
                title: 'EHS Audit Visit',
                code: 'ACT-4C28C',
                scheduledDate: '2027-02-24',
                dueDate: '2027-02-24',
                status: 'COMPLETED',
                statusLabel: 'Sent',
                frequencyLabel: 'Quarterly',
                priority: 'High',
                clientType: 'A+',
                mom: MomDetailInfoModel(
                  to: ['kishorekumar@digilogy.co'],
                  cc: [],
                  subject: 'Site walkaround MOM - Apple - 25 Nov 2026',
                  sentAt: '2026-11-25T10:49:00.000Z',
                  points: const [
                    MomPointModel(
                      id: 'pt-1',
                      point: 'Ceiling Lights Free From Dust & Cobwebs',
                      status: 'DONE',
                      department: 'EHS',
                      targetDate: '2026-11-28',
                    ),
                  ],
                ),
              ),
              MomActivityModel(
                id: 'act-2',
                siteId: 'site-apple',
                siteName: 'Apple',
                siteCode: 'apple1126001',
                zoneName: 'Tamil Nadu',
                clusterName: 'OMR',
                role: 'CRRM',
                roleLabel: 'CRRM',
                kind: 'GOVERNANCE',
                title: 'CRRM Review',
                code: 'ACT-BE8E3',
                scheduledDate: '2028-02-24',
                dueDate: '2028-02-24',
                status: 'OPEN',
                statusLabel: 'Assigned',
                frequencyLabel: 'Quarterly',
                priority: 'High',
                clientType: 'A+',
                mom: const MomDetailInfoModel(),
              ),
            ];

  @override
  Future<MomBySiteModel> getMomBySite() async {
    return MomBySiteModel(
      items: [
        MomSiteItemModel(
          siteId: 'site-apple',
          siteName: 'Apple',
          siteCode: 'apple1126001',
          siteCity: 'NA',
          siteClientType: 'A+',
          zoneName: 'Tamil Nadu',
          clusterName: 'OMR',
          siteStatus: 'LIVE',
          pending: 1,
          completed: 1,
          total: 2,
        ),
      ],
      pending: 1,
      completed: 1,
    );
  }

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
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return MomActivitiesResult(
      items: dummyActivities,
      pending: dummyActivities.where((a) => a.isPending).length,
      completed: dummyActivities.where((a) => a.isSent).length,
      total: dummyActivities.length,
      filteredTotal: dummyActivities.length,
    );
  }

  @override
  Future<List<MomActivityModel>> getSiteMomActivities({required String siteId}) async {
    return dummyActivities.where((a) => a.siteId == siteId).toList();
  }

  @override
  Future<MomActivityModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
    lastSentActivityId = activityId;
    lastSentPayload = payload;
    return dummyActivities.firstWhere((a) => a.id == activityId);
  }

  @override
  Future<MomActivityModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    final act = dummyActivities.firstWhere((a) => a.id == activityId);
    final updatedPoints = act.mom.points.map((p) {
      if (p.id == pointId) {
        return p.copyWith(status: status);
      }
      return p;
    }).toList();
    return act.copyWith(mom: act.mom.copyWith(points: updatedPoints));
  }
}

void main() {
  group('MomActivityModel & MomPointModel Tests', () {
    test('JSON parsing correctly populates status, dates, and points', () {
      final json = {
        'id': 'act-123',
        'siteId': 'site-apple',
        'siteName': 'Apple',
        'role': 'EHS',
        'title': 'EHS Audit Visit',
        'code': 'ACT-001',
        'scheduledDate': '2027-02-24',
        'dueDate': '2027-02-24',
        'status': 'COMPLETED',
        'statusLabel': 'Sent',
        'zoneName': 'Tamil Nadu',
        'clusterName': 'OMR',
        'frequencyLabel': 'Quarterly',
        'mom': {
          'to': ['kishore@digilogy.co'],
          'subject': 'Site walkaround MOM - Apple',
          'sentAt': '2026-11-25T10:49:00.000Z',
          'points': [
            {
              'id': 'pt-1',
              'point': 'Inspection observation',
              'status': 'DONE',
              'department': 'EHS',
              'targetDate': '2026-11-28',
            }
          ]
        }
      };

      final model = MomActivityModel.fromJson(json);
      expect(model.id, 'act-123');
      expect(model.isSent, isTrue);
      expect(model.isPending, isFalse);
      expect(model.totalPoints, 1);
      expect(model.completedPoints, 1);
      expect(model.pendingPoints, 0);
      expect(model.mom.points.first.isDone, isTrue);
      expect(model.formattedSentAt, contains('25 Nov 2026'));
    });
  });

  group('MomBloc Tests', () {
    test('loads activities and manages tab selection properly', () async {
      final mock = MockMomRemoteDataSource();
      final bloc = MomBloc(dataSource: mock);

      bloc.add(const LoadMomBySite());
      await pumpEventQueue();

      expect(bloc.state, isA<MomLoaded>());
      final loaded = bloc.state as MomLoaded;
      expect(loaded.allCount, 2);
      expect(loaded.completedCount, 1);
      expect(loaded.pendingCount, 1);

      // Change tab to Pending
      bloc.add(const ChangeMomTab(1));
      await pumpEventQueue();
      final pendingState = bloc.state as MomLoaded;
      expect(pendingState.selectedTabIndex, 1);
      expect(pendingState.filteredActivities.length, 1);
      expect(pendingState.filteredActivities.first.role, 'CRRM');

      // Change tab to Completed
      bloc.add(const ChangeMomTab(2));
      await pumpEventQueue();
      final completedState = bloc.state as MomLoaded;
      expect(completedState.selectedTabIndex, 2);
      expect(completedState.filteredActivities.length, 1);
      expect(completedState.filteredActivities.first.role, 'EHS');

      bloc.close();
    });

    test('selects activity directly and updates action point status', () async {
      final mock = MockMomRemoteDataSource();
      final bloc = MomBloc(dataSource: mock);

      bloc.add(const LoadMomBySite());
      await pumpEventQueue();

      final act = (bloc.state as MomLoaded).allActivities.first;
      bloc.add(SelectMomActivityDirectly(act));
      await pumpEventQueue();

      final detailState = bloc.state as MomLoaded;
      expect(detailState.selectedSite, isNotNull);
      expect(detailState.selectedActivity?.id, 'act-1');

      // Update action point status to OPEN
      bloc.add(const UpdateMomPointStatusAction(
        activityId: 'act-1',
        pointId: 'pt-1',
        status: 'OPEN',
      ));
      await pumpEventQueue();

      final updatedState = bloc.state as MomLoaded;
      expect(updatedState.selectedActivity?.mom.points.first.isDone, isFalse);

      bloc.close();
    });

    test('when getGovernanceActivities returns empty, site activities are fetched and populated', () async {
      final mock = MockMomRemoteDataSource(activities: []);
      final bloc = MomBloc(dataSource: mock);

      bloc.add(const LoadMomBySite());
      await pumpEventQueue();

      expect(bloc.state, isA<MomLoaded>());
      final loaded = bloc.state as MomLoaded;
      expect(loaded.allCount, 2);
      expect(loaded.allActivities.isNotEmpty, isTrue);

      bloc.close();
    });
  });

  group('MomPage Widget Tests', () {
    testWidgets('renders MOM & Email page with 3 metric cards and activities table',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mock = MockMomRemoteDataSource();
      final bloc = MomBloc(dataSource: mock)..add(const LoadMomBySite());

      await tester.pumpWidget(
        MaterialApp(
          home: MomPage(bloc: bloc),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Header
      expect(find.text('MOM & Email'), findsWidgets);
      expect(find.text('Send MOM Mail For Completed Governance Visits.'), findsOneWidget);

      // Verify 3 Metric Cards: All, Pending, Completed
      expect(find.text('All'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);

      // Verify Activities table items
      expect(find.text('EHS Audit Visit'), findsWidgets);
      expect(find.text('CRRM Review'), findsWidgets);
      expect(find.text('Apple'), findsWidgets);

      // Tap on an activity to open Detail View
      await tester.tap(find.text('EHS Audit Visit').first);
      await tester.pumpAndSettle();

      // Breadcrumb and Detail header
      expect(find.text('All sites'), findsOneWidget);
      expect(find.text('Pick A Visit To Send Or Review MOM.'), findsOneWidget);

      // Visit Selector / Summary / Metric / Status-Role overview is hidden for now
      expect(find.textContaining('Select Visit'), findsNothing);
      expect(find.text('Dropdown'), findsNothing);
      expect(find.text('Badges'), findsNothing);
      expect(find.text('Cards'), findsNothing);
      expect(find.textContaining('SENT ON'), findsNothing);

      // Sub-tabs: MOM and Action Points
      expect(find.text('MOM'), findsWidgets);
      expect(find.textContaining('Action Points'), findsWidgets);

      // Switch to Action Points sub-tab
      await tester.tap(find.textContaining('Action Points').first);
      await tester.pumpAndSettle();

      // Action point observation text and status toggles
      expect(find.text('Ceiling Lights Free From Dust & Cobwebs'), findsOneWidget);

      // Tap Back to return to sites list
      await tester.tap(find.text('All sites'));
      await tester.pumpAndSettle();

      expect(find.text('Send MOM Mail For Completed Governance Visits.'), findsOneWidget);

      bloc.close();
    });

    testWidgets('tapping a MOM status card shows loader until that list loads',
        (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mock = MockMomRemoteDataSource(
        delay: const Duration(milliseconds: 250),
      );
      final bloc = MomBloc(dataSource: mock)..add(const LoadMomBySite());
      addTearDown(bloc.close);

      await tester.pumpWidget(
        MaterialApp(
          home: MomPage(bloc: bloc),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('Loading MOM...'), findsNothing);
      expect(find.text('EHS Audit Visit'), findsWidgets);

      await tester.tap(find.text('Completed'));
      await tester.pump();
      expect(find.text('Loading MOM...'), findsOneWidget);
      expect(find.text('EHS Audit Visit'), findsNothing);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('Loading MOM...'), findsNothing);
      expect(find.text('EHS Audit Visit'), findsWidgets);
    });

    testWidgets(
      'Pending MOM form lets user add Points Discussed (point, department, targetDate) and closing email text, and posts exact payload',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockDataSource = MockMomRemoteDataSource();
        final bloc = MomBloc(dataSource: mockDataSource)
          ..add(const LoadMomBySite());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MomPage(bloc: bloc),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select pending activity ACT-BE8E3 directly to open its MOM form
        await tester.tap(find.text('CRRM Review').first);
        await tester.pumpAndSettle();

        expect(find.text('POINTS DISCUSSED'), findsOneWidget);
        expect(find.text('Add Point'), findsOneWidget);
        expect(find.text('Email'), findsOneWidget);

        // Add one point
        await tester.ensureVisible(find.text('Add Point'));
        await tester.tap(find.text('Add Point'));
        await tester.pumpAndSettle();

        final pointField = find.widgetWithText(TextField, 'Observation / Action');
        expect(pointField, findsOneWidget);
        await tester.enterText(pointField, 'FLoor cleaning not good');

        // Select Department -> EHS
        await tester.tap(find.text('Select Department'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('EHS').last);
        await tester.pumpAndSettle();

        // Send MOM
        await tester.ensureVisible(find.text('Send MOM'));
        await tester.tap(find.text('Send MOM'));
        await tester.pumpAndSettle();

        expect(mockDataSource.lastSentActivityId, equals('act-2'));
        final payload = mockDataSource.lastSentPayload!;
        expect(payload['to'], equals(['kishorekumar@digilogy.co']));
        expect(payload['cc'], isA<List>());
        expect(payload['closing'],
            equals('Next governance visit will follow the scheduled frequency. Action points are tracked in PropCare with owners and TAT.'));
        final pts = List<Map<String, dynamic>>.from(payload['points'] as List);
        expect(pts.length, equals(1));
        expect(pts.first['point'], equals('FLoor cleaning not good'));
        expect(pts.first['department'], equals('EHS'));
        expect((pts.first['targetDate'] as String), isNotEmpty);

        bloc.close();
      },
    );

    testWidgets(
      'Multi-email To/Cc stores all entered emails and always shows top 5 suggestions',
      (tester) async {
        HiveStorage.clearRecipientEmailHistoryForTesting();
        addTearDown(HiveStorage.clearRecipientEmailHistoryForTesting);

        tester.view.physicalSize = const Size(1200, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockDataSource = MockMomRemoteDataSource();
        final bloc = MomBloc(dataSource: mockDataSource)
          ..add(const LoadMomBySite());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MomPage(bloc: bloc),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('CRRM Review').first);
        await tester.pumpAndSettle();

        // Enter 7 emails into To: all 7 must be stored in history
        final allEntered = [
          'u1@digilogy.co',
          'u2@digilogy.co',
          'u3@digilogy.co',
          'u4@digilogy.co',
          'u5@digilogy.co',
          'u6@digilogy.co',
          'u7@digilogy.co',
        ];
        final toInput = find.widgetWithText(TextField, 'Add Email...').first;
        final toAddBtn = find.widgetWithText(OutlinedButton, 'Add').first;
        for (final email in allEntered) {
          await tester.enterText(toInput, email);
          await tester.tap(toAddBtn);
          await tester.pumpAndSettle();
        }

        // All 7 emails persisted without truncation
        expect(HiveStorage.savedRecipientEmails.length, equals(7));

        // Cc (which starts empty) shows ONLY top 5 suggestions always
        expect(find.text('u7@digilogy.co'), findsWidgets);
        expect(find.text('u6@digilogy.co'), findsWidgets);
        expect(find.text('u5@digilogy.co'), findsWidgets);
        expect(find.text('u4@digilogy.co'), findsWidgets);
        expect(find.text('u3@digilogy.co'), findsWidgets);
        final top5 = HiveStorage.topRecipientEmailSuggestions(limit: 5);
        expect(top5, equals(['u7@digilogy.co', 'u6@digilogy.co', 'u5@digilogy.co', 'u4@digilogy.co', 'u3@digilogy.co']));

        // Typing filters stored list beyond top 5 (finds u1@digilogy.co)
        final ccInput = find.widgetWithText(TextField, 'Add Email...').last;
        await tester.enterText(ccInput, 'u1@');
        await tester.pumpAndSettle();
        final filtered = HiveStorage.topRecipientEmailSuggestions(query: 'u1@', limit: 5);
        expect(filtered, equals(['u1@digilogy.co']));

        // Clicking suggestion adds chip cleanly
        await tester.tap(find.text('u1@digilogy.co').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Send MOM'));
        await tester.tap(find.text('Send MOM'));
        await tester.pumpAndSettle();

        final payload = mockDataSource.lastSentPayload!;
        expect(payload['to'], containsAll(allEntered));
        expect(payload['cc'], contains('u1@digilogy.co'));

        bloc.close();
      },
    );
  });
}
