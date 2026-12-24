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
import 'package:propcare_governance/features/mom/presentation/checklist_no_mom_points.dart';

class _StubActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyTicketsDataSource implements GovernanceTicketsRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getActivityTickets) {
      return Future.value(const <GovernanceTicketModel>[]);
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  tearDown(() {
    HiveStorage.mockUserRole = null;
  });

  test('checklist No point text matches machine · item - remarks', () {
    expect(
      checklistNoMomPointText(
        title: 'Ride On Scrubber · Unit 1 · Drain Hose Condition',
        remarks: '9808934',
      ),
      'Ride On Scrubber · Drain Hose Condition - 9808934',
    );
    expect(
      checklistNoMomPointText(
        title: 'Ride On Scrubber · Machine Cleaning',
        remarks: '8942389',
      ),
      'Ride On Scrubber · Machine Cleaning - 8942389',
    );
  });

  test('only ISSUE / No answers become MOM points', () {
    final points = checklistNoMomPointsFromAnswers([
      {
        'key': 'hose',
        'title': 'Ride On Scrubber · Drain Hose Condition',
        'status': 'ISSUE',
        'remarks': '9808934',
      },
      {
        'key': 'clean',
        'title': 'Ride On Scrubber · Machine Cleaning',
        'status': 'NO',
        'remarks': '8942389',
      },
      {
        'key': 'battery',
        'title': 'Battery Charger Condition',
        'status': 'OK',
        'remarks': '',
      },
    ]);

    expect(points.map((p) => p.text), [
      'Ride On Scrubber · Drain Hose Condition - 9808934',
      'Ride On Scrubber · Machine Cleaning - 8942389',
    ]);
  });

  testWidgets(
    'pending MOM loads checklist No items into Points Discussed',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await GoogleFonts.pendingFonts([
          GoogleFonts.outfit(),
          GoogleFonts.outfit(fontWeight: FontWeight.w500),
          GoogleFonts.outfit(fontWeight: FontWeight.w600),
          GoogleFonts.outfit(fontWeight: FontWeight.w700),
          GoogleFonts.outfit(fontWeight: FontWeight.w800),
        ]);
      });

      HiveStorage.mockUserRole = 'MACHINE_TECHNICIAN';
      final detail = ActivityDetailModel(
        activity: ActivityItemDetailModel(
          id: 'act_mt_1',
          siteId: 'site_123',
          role: 'MACHINE_TECHNICIAN',
          kind: 'GOVERNANCE',
          title: 'Machine Technician Visit',
          status: 'COMPLETED',
          statusLabel: 'MOM Pending',
          clientType: 'A+',
          code: 'ACT-09007',
          functionLabel: 'MACHINE_TECHNICIAN',
          roleLabel: 'Machine Technician',
          frequencyLabel: 'Weekly',
          priority: 'High',
          scheduledDate: '2026-12-23',
          dueDate: '2026-12-23',
          answers: const [
            ActivityAnswerItemModel(
              key: 'ride-on-scrubber#1:23',
              title: 'Ride On Scrubber · Unit 1 · Drain Hose Condition',
              status: 'ISSUE',
              remarks: '9808934',
            ),
            ActivityAnswerItemModel(
              key: 'ride-on-scrubber#1:24',
              title: 'Ride On Scrubber · Unit 1 · Machine Cleaning',
              status: 'ISSUE',
              remarks: '8942389',
            ),
            ActivityAnswerItemModel(
              key: 'ride-on-scrubber#1:22',
              title: 'Ride On Scrubber · Unit 1 · Battery Charger Condition',
              status: 'OK',
            ),
          ],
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
              ticketsDataSource: _EmptyTicketsDataSource(),
              onBack: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.scrollUntilVisible(
        find.text('Points Discussed'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      expect(
        find.text('Ride On Scrubber · Drain Hose Condition - 9808934'),
        findsOneWidget,
      );
      expect(
        find.text('Ride On Scrubber · Machine Cleaning - 8942389'),
        findsOneWidget,
      );
      expect(find.text('No points yet'), findsNothing);

      await tester.ensureVisible(find.text('Raise Ticket').first);
      await tester.tap(find.text('Raise Ticket').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Select a department.'), findsOneWidget);

      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    },
  );
}
