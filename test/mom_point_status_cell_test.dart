import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';
import 'package:propcare_governance/features/mom/presentation/widgets/mom_ticket_widgets.dart';

void main() {
  testWidgets('open MOM point shows status without Mark done', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MomPointTicketStatusCell(
            momStatus: 'OPEN',
            ticket: GovernanceTicketModel(
              id: 't-1',
              activityId: 'act-1',
              company: '',
              zone: '',
              cluster: '',
              department: 'FINANCE',
              issueDescription: '123456',
              targetDate: '2026-12-17',
              ticketStatus: 'CREATED',
              status: 'OPEN',
            ),
          ),
        ),
      ),
    );

    expect(find.text('OPEN'), findsOneWidget);
    expect(find.text('Mark done'), findsNothing);
    expect(find.text('Reopen'), findsNothing);
  });
}
