import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/features/activities/data/models/site_activity_item_model.dart';
import 'package:propcare_governance/features/tracking/presentation/widgets/activity_picker_bottom_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<SiteActivityItemModel> mockActivities = List.generate(
    12,
    (index) => SiteActivityItemModel(
      id: 'act_$index',
      siteId: 'site_$index',
      role: 'CLUSTER_EXECUTIVE',
      kind: 'GOVERNANCE',
      title: 'Cluster Executive Visit $index',
      scheduledDate: '2026-12-09',
      dueDate: '2026-12-09',
      status: index == 11 ? 'COMPLETED' : 'OPEN',
      clientType: 'A+',
      code: 'ACT-00$index',
      siteName: index % 2 == 0 ? 'Apple Campus $index' : 'Googleplex $index',
      siteCity: 'Chennai',
      zoneName: 'South Zone',
      clusterName: 'South Cluster',
      functionLabel: 'Governance',
      roleLabel: 'Cluster Executive',
      frequencyLabel: 'Bi-Weekly',
      priority: 'High',
      statusLabel: index == 11 ? 'Completed' : 'Assigned',
    ),
  );

  group('ActivityPickerBottomSheet Tests', () {
    testWidgets('renders search field, visit list, and pagination controls', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  await ActivityPickerBottomSheet.show(
                    context,
                    title: 'Select Governance Activity',
                    subtitle: 'Choose your destination site visit',
                    activities: mockActivities,
                    pageSize: 5,
                  );
                },
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      );

      // Open bottom sheet
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      // Verify Header & Count
      expect(find.text('Select Governance Activity'), findsOneWidget);
      expect(find.text('12 visits'), findsOneWidget);

      // Verify Search bar is present
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Search site, activity, code, or role...'), findsOneWidget);

      // Verify Page 1 items (5 items)
      expect(find.text('Showing 1–5 of 12 visits'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('Apple Campus 0 — Cluster Executive Visit 0'), findsOneWidget);
      expect(find.text('Googleplex 1 — Cluster Executive Visit 1'), findsOneWidget);

      // Tap Next page chevron
      final nextBtn = find.byIcon(Icons.chevron_right_rounded);
      expect(nextBtn, findsOneWidget);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      // Page 2 (items 6–10)
      expect(find.text('Showing 6–10 of 12 visits'), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('Apple Campus 6 — Cluster Executive Visit 6'), findsOneWidget);

      // Tap Next page chevron to Page 3
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      // Page 3 (items 11–12)
      expect(find.text('Showing 11–12 of 12 visits'), findsOneWidget);
      expect(find.text('3 / 3'), findsOneWidget);

      // Tap Prev page chevron
      final prevBtn = find.byIcon(Icons.chevron_left_rounded);
      await tester.tap(prevBtn);
      await tester.pumpAndSettle();

      // Back to Page 2
      expect(find.text('Showing 6–10 of 12 visits'), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
    });

    testWidgets('filters activities dynamically using real-time search', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  ActivityPickerBottomSheet.show(
                    context,
                    title: 'Select Governance Activity',
                    subtitle: 'Choose your destination site visit',
                    activities: mockActivities,
                    pageSize: 5,
                  );
                },
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      );

      // Open sheet
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      // Type "Google" into search
      await tester.enterText(find.byType(TextField), 'Google');
      await tester.pumpAndSettle();

      // Matches count badge
      expect(find.text('6 matches'), findsOneWidget);
      expect(find.text('Showing 1–5 of 6 visits'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      // Only Googleplex items visible
      expect(find.text('Googleplex 1 — Cluster Executive Visit 1'), findsOneWidget);
      expect(find.text('Apple Campus 0 — Cluster Executive Visit 0'), findsNothing);

      // Search for code "ACT-005"
      await tester.enterText(find.byType(TextField), 'ACT-005');
      await tester.pumpAndSettle();

      expect(find.text('1 matches'), findsOneWidget);
      expect(find.text('Showing 1–1 of 1 visits'), findsOneWidget);
      expect(find.text('Googleplex 5 — Cluster Executive Visit 5'), findsOneWidget);

      // Tap clear search icon
      await tester.tap(find.byIcon(Icons.cancel_rounded));
      await tester.pumpAndSettle();

      // Restores full list
      expect(find.text('12 visits'), findsOneWidget);
      expect(find.text('Showing 1–5 of 12 visits'), findsOneWidget);
    });

    testWidgets('shows empty state when search finds no matches', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  ActivityPickerBottomSheet.show(
                    context,
                    title: 'Select Governance Activity',
                    subtitle: 'Choose your destination site visit',
                    activities: mockActivities,
                    pageSize: 5,
                  );
                },
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      );

      // Open sheet
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      // Search non-existent
      await tester.enterText(find.byType(TextField), 'NonExistentPlaceXYZ');
      await tester.pumpAndSettle();

      expect(find.text('No governance visits match "nonexistentplacexyz"'), findsOneWidget);
      expect(find.text('Clear Search'), findsOneWidget);

      // Tap Clear Search button
      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();

      expect(find.text('12 visits'), findsOneWidget);
    });
  });
}
