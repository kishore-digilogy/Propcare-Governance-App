import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/features/tracking/presentation/pages/location_tracking_page.dart';

void main() {
  testWidgets(
    'Shows only Timeline view (no Live tracking tab) and displays both live and completed sessions together',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LocationTrackingPage(
            loadSessions: (date) async => {
              'date': date,
              'total': 2,
              'items': [
                {
                  'sessionId': 'sess-live-1',
                  'activityId': null,
                  'title': 'Daily site check-in',
                  'status': 'OPEN',
                  'role': 'CLUSTER_EXECUTIVE',
                  'siteId': 'site-1',
                  'siteName': 'Apple',
                  'siteCode': 'apple1126001',
                  'userId': 'u-live',
                  'userName': 'Live User',
                  'userRole': 'CLUSTER_EXECUTIVE',
                  'checkInAt': '2026-12-10T09:04:47.346Z',
                  'checkOutAt': null,
                  'trackingActive': true,
                  'pingCount': 5,
                },
                {
                  'sessionId': 'sess-done-1',
                  'activityId': null,
                  'title': 'Daily site check-in',
                  'status': 'CHECKED_OUT',
                  'role': 'LD_HEAD',
                  'siteId': 'site-2',
                  'siteName': 'Casagrande propcare',
                  'siteCode': 'casa21',
                  'userId': 'u-done',
                  'userName': 'Ganga Ganesh',
                  'userRole': 'LD_HEAD',
                  'checkInAt': '2026-12-10T09:31:10.179Z',
                  'checkOutAt': '2026-12-10T10:14:20.456Z',
                  'trackingActive': false,
                  'pingCount': 79,
                },
              ],
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      // Mode switcher is removed: no "Live tracking" tab or "Field users now".
      expect(find.text('Live tracking'), findsNothing);
      expect(find.text('Field users now'), findsNothing);
      expect(find.text('Field operations'), findsOneWidget);

      // Both live and completed sessions render on the timeline.
      expect(find.text('Live User'), findsOneWidget);
      expect(find.text('Ganga Ganesh'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);

      // Summary shows total Users / Sessions / Sites for the day.
      expect(find.text('Users'), findsOneWidget);
      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('Sites'), findsOneWidget);
    },
  );
}
