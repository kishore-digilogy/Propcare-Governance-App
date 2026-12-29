import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';
import 'package:propcare_governance/features/mom/presentation/widgets/mom_ticket_widgets.dart';

Future<void> _disposeFonts(WidgetTester tester) async {
  await tester.runAsync(() => GoogleFonts.pendingFonts());
  await tester.pump();
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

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

    await _disposeFonts(tester);
  });

  testWidgets('completed ticket shows COMPLETED even if MOM status is open',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MomPointTicketStatusCell(
            momStatus: 'OPEN',
            ticket: GovernanceTicketModel(
              id: 't-2',
              activityId: 'act-1',
              company: '',
              zone: '',
              cluster: '',
              department: 'FINANCE',
              issueDescription: '123456',
              targetDate: '2026-12-17',
              ticketStatus: 'CREATED',
              status: 'COMPLETED',
            ),
          ),
        ),
      ),
    );

    expect(find.text('COMPLETED'), findsOneWidget);
    expect(find.text('OPEN'), findsNothing);

    await _disposeFonts(tester);
  });
}
