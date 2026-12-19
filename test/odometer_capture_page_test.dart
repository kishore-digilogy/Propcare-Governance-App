import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/services/location_service.dart';
import 'package:propcare_governance/features/tracking/presentation/pages/odometer_capture_page.dart';
import 'package:propcare_governance/features/tracking/presentation/widgets/gps_guard_dialog.dart';

void main() {
  group('OdometerCapturePage unified flow', () {
    testWidgets(
      'shows friendly banner, odometer, remarks, camera area, and action button',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: OdometerCapturePage(
              actionLabel: 'Check In',
              enableCameraOnInit: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Check In'), findsWidgets);
        expect(find.textContaining('Quick check in'), findsOneWidget);
        expect(find.text('Skip'), findsNothing);
        expect(find.byType(TextField), findsNWidgets(2));
        expect(find.textContaining('Odometer reading'), findsOneWidget);
        expect(find.textContaining('Remarks'), findsWidgets);
        expect(find.text('Check In (Without Photo)'), findsOneWidget);
        expect(
          find.textContaining('explain why'),
          findsOneWidget,
        );
      },
    );

  });

  group('GPS & duty checkout error alerts', () {
    test('isGpsDisabledError detects disabled GPS messages cleanly', () {
      expect(
        LocationService.isGpsDisabledError(
          Exception('Location services are disabled on your device. Please turn on GPS.'),
        ),
        isTrue,
      );
      expect(
        LocationService.isGpsDisabledError(Exception('Network timeout')),
        isFalse,
      );
    });

    testWidgets('showDutyActionErrorDialog shows Please Turn On GPS alert for GPS-off errors', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showDutyActionErrorDialog(
                  context,
                  title: 'Check-Out Failed',
                  error: Exception('Location services are disabled on your device. Please turn on GPS.'),
                  actionLabel: 'check out',
                );
              },
              child: const Text('Trigger'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();

      expect(find.text('Please Turn On GPS'), findsOneWidget);
    });
  });
}
