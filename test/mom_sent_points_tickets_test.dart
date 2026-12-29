import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/features/mom/data/datasources/governance_tickets_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/datasources/mom_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';
import 'package:propcare_governance/features/mom/data/models/mom_activity_model.dart';
import 'package:propcare_governance/features/mom/data/models/mom_by_site_model.dart';
import 'package:propcare_governance/features/mom/presentation/bloc/mom_bloc.dart';
import 'package:propcare_governance/features/mom/presentation/widgets/mom_activity_form_view.dart';

class _FakeTicketsDataSource implements GovernanceTicketsRemoteDataSource {
  _FakeTicketsDataSource(this.tickets, {this.delay = Duration.zero});

  final List<GovernanceTicketModel> tickets;
  final Duration delay;

  @override
  Future<List<GovernanceTicketModel>> getActivityTickets({
    required String activityId,
  }) async {
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return tickets;
  }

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

MomActivityModel _sentActivity() {
  return const MomActivityModel(
    id: '9f87eb4b-70c0-44e0-bc08-803b30f0fcf6',
    siteId: 'site-apple',
    siteName: 'Apple',
    role: 'CRRM',
    roleLabel: 'CRRM',
    kind: 'GOVERNANCE',
    title: 'CRRM Visit',
    code: 'ACT-9F87E',
    scheduledDate: '2026-12-16',
    dueDate: '2026-12-16',
    status: 'COMPLETED',
    statusLabel: 'Sent',
    mom: MomDetailInfoModel(
      to: ['kishorekumar@digilogy.co'],
      subject: 'Site walkaround MOM - Apple',
      sentAt: '2026-12-16T05:32:57.308Z',
      points: [
        MomPointModel(
          id: 'pt-cleaning',
          point: 'Cleaning not done',
          status: 'OPEN',
          department: 'CRRM & Commercials',
          targetDate: '2026-12-23',
          raiseTicket: true,
        ),
      ],
    ),
  );
}

GovernanceTicketModel _cleaningTicket() {
  return GovernanceTicketModel.fromJson({
    'id': '86c2bfff-0811-4d2d-a45e-61e1fb748f75',
    'activity_id': 'ACT-9F87E',
    'company': 'Apple',
    'zone': 'TamilNadu',
    'cluster': 'OMR',
    'department': 'CRRM & Commercials',
    'issue_description': 'Cleaning not done',
    'target_date': '2026-12-23',
    'ticket_status': 'Company not found',
    'status': 'OPEN',
    'ticket_number': null,
    'ticket_id': null,
    'reason': 'Company not found',
    'priority': null,
    'created_at': '2026-12-16T05:32:57.308Z',
  });
}

void main() {
  test('tickets payload with one record stays one unique row', () {
    final ticket = _cleaningTicket();
    expect(ticket.issueDescription, 'Cleaning not done');
    expect(ticket.pointId, isNull);
    expect(uniqueGovernanceTickets([ticket, ticket]), hasLength(1));
  });

  testWidgets(
    'sent MOM shows the tickets API row once, not MOM point plus ticket',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final activity = _sentActivity();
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
                  pending: 0,
                  completed: 1,
                  total: 1,
                ),
                activities: [activity],
                activity: activity,
                ticketsDataSource: _FakeTicketsDataSource(
                  [_cleaningTicket()],
                  delay: const Duration(milliseconds: 40),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Points Discussed'),
        240,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Cleaning not done'), findsOneWidget);
      expect(find.text('Raised Tickets'), findsOneWidget);
      expect(find.text('1 Recorded Point'), findsOneWidget);
      expect(find.text('2 Recorded Points'), findsNothing);
      expect(find.text('Completed 0 · Pending 1'), findsOneWidget);

      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    },
  );
}
