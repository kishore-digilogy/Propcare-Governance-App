import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/widgets/activity_execution_view.dart';
import 'package:propcare_governance/features/mom/data/datasources/governance_tickets_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';

class _EmptyTicketsDataSource implements GovernanceTicketsRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getActivityTickets) {
      return Future.value(const <GovernanceTicketModel>[]);
    }
    return super.noSuchMethod(invocation);
  }
}

class _StubActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ActivityDetailModel _makeDetail({
  required String role,
  required List<ActivityTemplateItemModel> template,
  String status = 'OPEN',
}) {
  return ActivityDetailModel(
    activity: ActivityItemDetailModel(
      id: 'act_1',
      siteId: 'site_123',
      role: role,
      kind: 'GOVERNANCE',
      title: '$role Visit',
      status: status,
      statusLabel: status == 'COMPLETED' ? 'Completed' : 'Scheduled',
      clientType: 'A+',
      code: 'ACT-09006',
      functionLabel: role,
      roleLabel: role,
      frequencyLabel: 'Weekly',
      priority: 'High',
      scheduledDate: '2026-12-10',
      dueDate: '2026-12-10',
      template: template,
    ),
    site: const ActivitySiteDetailModel(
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
}

void main() {
  tearDown(() {
    HiveStorage.mockUserRole = null;
  });

  const templateItems = [
    ActivityTemplateItemModel(
      key: 'k_1',
      title: 'Client Meeting',
      sortOrder: 0,
    ),
  ];

  testWidgets('Shows Walk Around Checklist for non-Cluster Head role (EHS)', (tester) async {
    HiveStorage.mockUserRole = 'EHS';
    final detail = _makeDetail(role: 'EHS', template: templateItems);
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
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
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Walk Around Checklist · EHS'), findsOneWidget);
    expect(find.text('Client Meeting'), findsOneWidget);
    expect(find.text('Visit Details'), findsWidgets);
  });

  testWidgets('Hides Walk Around Checklist container when activity role is CLUSTER_HEAD', (tester) async {
    HiveStorage.mockUserRole = 'CRRM';
    final detail = _makeDetail(role: 'CLUSTER_HEAD', template: templateItems);
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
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
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Walk Around Checklist'), findsNothing);
    expect(find.text('Client Meeting'), findsNothing);
    expect(find.text('Visit Details'), findsWidgets);
  });

  testWidgets('Hides Walk Around Checklist container when logged-in user role is CLUSTER_HEAD', (tester) async {
    HiveStorage.mockUserRole = 'CLUSTER_HEAD';
    final detail = _makeDetail(role: 'EHS', template: templateItems);
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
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
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Walk Around Checklist'), findsNothing);
    expect(find.text('Client Meeting'), findsNothing);
    expect(find.text('Visit Details'), findsWidgets);
  });

  testWidgets('Governance MOM uses Points Discussed card UI with Add Point and Raise Ticket', (tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    HiveStorage.mockUserRole = 'EHS';
    final detail = _makeDetail(role: 'EHS', template: templateItems, status: 'COMPLETED');
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: detail,
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            ticketsDataSource: _EmptyTicketsDataSource(),
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Add Point'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Add Point'));
    await tester.pumpAndSettle();

    expect(find.text('PropCare Attendees', skipOffstage: false), findsOneWidget);
    expect(find.text('Meeting Attendees', skipOffstage: false), findsNothing);
    expect(find.text('Points Discussed'), findsOneWidget);
    expect(find.text('Capture Actions, Owners & Target Dates'), findsOneWidget);
    expect(find.text('No Points Yet'), findsOneWidget);

    await tester.tap(find.text('Add Point'));
    await tester.pumpAndSettle();

    expect(find.text('No Points Yet'), findsNothing);
    expect(find.text('1'), findsWidgets);
    expect(find.text('Observation / Action'), findsOneWidget);
    expect(find.text('Select Department'), findsOneWidget);
    expect(find.text('Raise Ticket'), findsOneWidget);

    await tester.ensureVisible(find.text('Select Department'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select Department'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Operations');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Operations').last);
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Raise Ticket'), findsNothing);

    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  });
}
