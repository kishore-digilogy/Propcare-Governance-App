import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/mom/data/datasources/governance_tickets_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';
import 'package:propcare_governance/features/training/data/models/ld_training_site_model.dart';
import 'package:propcare_governance/features/training/presentation/pages/ld_training_mom_compose_page.dart';

class _FakeTicketsDataSource implements GovernanceTicketsRemoteDataSource {
  @override
  Future<List<GovernanceTicketModel>> getActivityTickets({
    required String activityId,
  }) async =>
      const [];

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
  }) {
    throw UnimplementedError();
  }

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
  }) {
    throw UnimplementedError();
  }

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
  }) {
    throw UnimplementedError();
  }

  @override
  Future<GovernanceTicketModel> saveInternalTicket({
    required String activityUuid,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<GovernanceTicketModel> saveTrainingInternalTicket({
    required String sessionId,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<GovernanceTicketModel> saveTransitionInternalTicket({
    required String siteId,
    required String point,
    required String department,
    required String targetDate,
    required String key,
    String? remarks,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<GovernanceTicketModel> updateInternalTicketStatus({
    required String momTicketId,
    required String status,
  }) {
    throw UnimplementedError();
  }
}

void main() {
  testWidgets(
    'L&D MOM point row does not overflow and shows Raise Ticket then Save',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: LdTrainingMomComposePage(
            session: const LdTrainingSiteModel(
              id: 'a1b2c3d4-1111-2222-3333-444444444444',
              siteId: 'site-apple',
              site: LdTrainingSiteInfo(id: 'site-apple', name: 'Apple'),
            ),
            module: 'L&D Training',
            trainingMom: true,
            ticketsDataSource: _FakeTicketsDataSource(),
          ),
        ),
      );
      await tester.pump();

      await tester.ensureVisible(find.text('Add Point'));
      await tester.tap(find.text('Add Point'));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Raise Ticket'), findsOneWidget);
      expect(find.text('Save'), findsNothing);

      await tester.tap(find.text('Select Department'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search name or role...'),
        'Operations',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Operations'));
      await tester.pumpAndSettle();

      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Raise Ticket'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('L&D role Add Point shows Under Discussion alert', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    HiveStorage.mockUserRole = 'LD_HEAD';
    addTearDown(() => HiveStorage.mockUserRole = null);

    await tester.pumpWidget(
      MaterialApp(
        home: LdTrainingMomComposePage(
          session: const LdTrainingSiteModel(
            id: 'a1b2c3d4-1111-2222-3333-444444444444',
            siteId: 'site-apple',
            site: LdTrainingSiteInfo(id: 'site-apple', name: 'Apple'),
          ),
          module: 'L&D Training',
          trainingMom: true,
          ticketsDataSource: _FakeTicketsDataSource(),
        ),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.text('Add Point'));
    await tester.tap(find.text('Add Point'));
    await tester.pumpAndSettle();

    expect(find.text('Under Discussion'), findsOneWidget);
    expect(find.textContaining('Stay tuned!'), findsOneWidget);
    expect(find.text('Raise Ticket'), findsNothing);
    expect(find.text('No Points Yet - Add Manually, Or Seed From Checklist "No" Rows If Filled'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Under Discussion'), findsNothing);
  });
}
