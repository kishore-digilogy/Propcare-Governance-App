import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart'
    as activity_detail;
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/widgets/activity_execution_view.dart';
import 'package:propcare_governance/features/mom/data/datasources/governance_tickets_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/datasources/mom_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';
import 'package:propcare_governance/features/mom/data/models/mom_activity_model.dart';
import 'package:propcare_governance/features/mom/data/models/mom_by_site_model.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_bloc.dart';
import 'package:propcare_governance/features/mom/presentation/widgets/mom_activity_form_view.dart';

class _StubActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTicketsDataSource implements GovernanceTicketsRemoteDataSource {
  _FakeTicketsDataSource(this.tickets);

  final List<GovernanceTicketModel> tickets;

  @override
  Future<List<GovernanceTicketModel>> getActivityTickets({
    required String activityId,
  }) async =>
      tickets;

  @override
  Future<GovernanceTicketModel> saveInternalTicket({
    required String activityUuid,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  }) =>
      throw UnimplementedError();

  @override
  Future<GovernanceTicketModel> raiseAndStoreTicket({
    required String activityUuid,
    required String activityCode,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String pointId,
  }) =>
      throw UnimplementedError();

  @override
  Future<GovernanceTicketModel> updateInternalTicketStatus({
    required String momTicketId,
    required String status,
  }) =>
      throw UnimplementedError();

  @override
  Future<GovernanceTicketModel> saveTransitionInternalTicket({
    required String siteId,
    required String point,
    required String department,
    required String targetDate,
    required String key,
    String? remarks,
  }) =>
      throw UnimplementedError();

  @override
  Future<GovernanceTicketModel> raiseAndStoreTransitionTicket({
    required String siteId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String key,
    String? remarks,
  }) =>
      throw UnimplementedError();

  @override
  Future<GovernanceTicketModel> saveTrainingInternalTicket({
    required String sessionId,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  }) =>
      throw UnimplementedError();

  @override
  Future<GovernanceTicketModel> raiseAndStoreTrainingTicket({
    required String sessionId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String pointId,
  }) =>
      throw UnimplementedError();
}

class _FakeMomDataSource implements MomRemoteDataSource {
  @override
  Future<MomBySiteModel> getMomBySite() async => MomBySiteModel.empty;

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
  }) async =>
      const MomActivitiesResult(items: [], pending: 0, completed: 0, total: 0);

  @override
  Future<List<MomActivityModel>> getSiteMomActivities({
    required String siteId,
  }) async =>
      const [];

  @override
  Future<MomActivityModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) =>
      throw UnimplementedError();

  @override
  Future<MomActivityModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) =>
      throw UnimplementedError();
}

void main() {
  tearDown(() {
    HiveStorage.mockUserRole = null;
    HiveStorage.mockUserId = null;
  });

  test('MOM point payload keeps internal ticket id and status for viewers', () {
    final point = MomPointModel.fromJson({
      'id': 'ticket-6cd3271d-63af-477a-aca7-0ac3610bad14',
      'point': 'active points',
      'status': 'DONE',
      'issueId': null,
      'department': 'OPERATIONS',
      'targetDate': '2026-12-23',
      'momTicketId': '6cd3271d-63af-477a-aca7-0ac3610bad14',
      'raiseTicket': false,
      'ticketStatus': 'INTERNAL',
      'internalSaved': true,
      'ticketApiStatus': 'COMPLETED',
    });

    expect(point.hasRaisedTicket, isTrue);
    expect(point.resolvedTicketId, '6cd3271d-63af-477a-aca7-0ac3610bad14');
    expect(point.ticketApiStatus, 'COMPLETED');
  });

  test('tickets payload can use point text when issue description is missing', () {
    final ticket = GovernanceTicketModel.fromJson({
      'id': 't-1',
      'point': 'pro delay',
      'department': 'LD',
      'targetDate': '2026-12-23',
      'ticketStatus': 'CREATED',
      'status': 'OPEN',
    });
    expect(ticket.issueDescription, 'pro delay');
  });

  testWidgets(
    'admin can view tickets and status on another SPOC activity without edit access',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      HiveStorage.mockUserRole = 'CRRM';
      HiveStorage.mockUserId = 'admin-1';

      final detail = activity_detail.ActivityDetailModel(
        activity: activity_detail.ActivityItemDetailModel(
          id: 'act-view',
          siteId: 'site_123',
          role: 'CLUSTER_LEAD',
          kind: 'GOVERNANCE',
          title: 'Cluster Lead Visit',
          assignedToId: 'lead-1',
          assignedToName: 'qaclusterlead',
          status: 'COMPLETED',
          statusLabel: 'Completed',
          clientType: 'A',
          code: 'ACT-VIEW1',
          functionLabel: 'Operations',
          roleLabel: 'Cluster Lead',
          frequencyLabel: 'Monthly',
          priority: 'Medium',
          scheduledDate: '2027-01-15',
          dueDate: '2027-01-15',
          mom: {
            'sentAt': '2026-12-23T05:44:30.238Z',
            'messageId': 'msg-1',
            'points': [
              {
                'id': 'p-tools',
                'point': 'Equipments not available',
                'status': 'DONE',
                'department': 'OPERATIONS',
                'targetDate': '2026-12-23',
                'momTicketId': 'mom-t-1',
                'internalSaved': true,
                'ticketStatus': 'INTERNAL',
                'ticketApiStatus': 'COMPLETED',
              },
            ],
          },
          momPoints: [
            activity_detail.MomPointModel.fromJson({
              'id': 'p-tools',
              'point': 'Equipments not available',
              'status': 'DONE',
              'department': 'OPERATIONS',
              'targetDate': '2026-12-23',
              'momTicketId': 'mom-t-1',
              'internalSaved': true,
              'ticketStatus': 'INTERNAL',
              'ticketApiStatus': 'COMPLETED',
            }),
          ],
        ),
        site: const activity_detail.ActivitySiteDetailModel(
          id: 'site_123',
          name: 'Apple',
          code: 'apple1126001',
          clientName: 'Apple',
          clientEmail: 'client@apple.com',
          contactPersonName: 'Ramajayam',
          city: 'Chennai',
          state: 'TN',
          zoneId: 'z_1',
          status: 'LIVE',
        ),
      );

      final bloc = ActivitiesBloc(
        remoteDataSource: _StubActivitiesRemoteDataSource(),
      );
      addTearDown(bloc.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityExecutionView(
              activityDetail: detail,
              isSubmittingVisit: false,
              isSendingMom: false,
              bloc: bloc,
              onBack: () {},
              ticketsDataSource: _FakeTicketsDataSource([
                GovernanceTicketModel.fromJson({
                  'id': 'mom-t-1',
                  'momTicketId': 'mom-t-1',
                  'pointId': 'p-tools',
                  'issue_description': 'Equipments not available',
                  'department': 'OPERATIONS',
                  'target_date': '2026-12-23',
                  'ticket_status': 'INTERNAL',
                  'status': 'COMPLETED',
                  'internalSaved': true,
                }),
              ]),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.scrollUntilVisible(
        find.text('Points Discussed'),
        240,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Equipments not available'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('COMPLETED'), findsWidgets);
      expect(find.text('Completed 1 · Pending 0'), findsOneWidget);
      expect(find.text('Add Point'), findsNothing);
      expect(find.text('Raise Ticket'), findsNothing);

      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    },
  );

  testWidgets(
    'MOM page lets admin view pending tickets and status without edit access',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      HiveStorage.mockUserRole = 'CRRM';
      HiveStorage.mockUserId = 'admin-1';

      const activity = MomActivityModel(
        id: 'act-mom-view',
        siteId: 'site-apple',
        siteName: 'Apple',
        role: 'CLUSTER_LEAD',
        roleLabel: 'Cluster Lead',
        kind: 'GOVERNANCE',
        title: 'Cluster Lead Visit',
        code: 'ACT-MOM1',
        scheduledDate: '2027-01-15',
        dueDate: '2027-01-15',
        status: 'COMPLETED',
        statusLabel: 'MOM Pending',
        assignedToId: 'lead-1',
        assignedToName: 'qaclusterlead',
        mom: MomDetailInfoModel(
          points: [
            MomPointModel(
              id: 'p-delay',
              point: 'pro delay',
              status: 'OPEN',
              department: 'LD',
              targetDate: '2026-12-23',
              raiseTicket: true,
              momTicketId: 'mom-t-2',
              ticketStatus: 'CREATED',
              ticketApiStatus: 'OPEN',
              ticketRaisedAt: '2026-12-23T05:39:47.703Z',
            ),
          ],
        ),
      );

      final bloc = MomBloc(dataSource: _FakeMomDataSource());
      addTearDown(bloc.close);

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: bloc,
            child: Scaffold(
              body: MomActivityFormView(
                site: const MomSiteItemModel(
                  siteId: 'site-apple',
                  siteName: 'Apple',
                  siteCode: 'apple',
                  siteCity: 'Chennai',
                  siteClientType: 'A',
                  zoneName: 'TamilNadu',
                  clusterName: 'OMR',
                  siteStatus: 'LIVE',
                  pending: 1,
                  completed: 0,
                  total: 1,
                ),
                activities: const [activity],
                activity: activity,
                ticketsDataSource: _FakeTicketsDataSource([
                  GovernanceTicketModel.fromJson({
                    'id': 'mom-t-2',
                    'momTicketId': 'mom-t-2',
                    'pointId': 'p-delay',
                    'issue_description': 'pro delay',
                    'department': 'LD',
                    'target_date': '2026-12-23',
                    'ticket_status': 'CREATED',
                    'status': 'OPEN',
                    'ticket_number': 'PC-1001',
                  }),
                ]),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.scrollUntilVisible(
        find.text('Points Discussed'),
        240,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('pro delay'), findsOneWidget);
      expect(find.text('Raised Tickets'), findsOneWidget);
      expect(find.text('OPEN'), findsWidgets);
      expect(find.text('Completed 0 · Pending 1'), findsOneWidget);
      expect(find.text('Add Point'), findsNothing);
      expect(find.text('Raise Ticket'), findsNothing);
      expect(find.text('Send MOM'), findsNothing);

      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    },
  );
}
