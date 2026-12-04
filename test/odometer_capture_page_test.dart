import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/services/location_service.dart';
import 'package:propcare_governance/features/tracking/presentation/pages/odometer_capture_page.dart';
import 'package:propcare_governance/features/tracking/presentation/widgets/gps_guard_dialog.dart';

void main() {
  group('OdometerCapturePage unified flow', () {
    testWidgets(
      'shows message banner, odometer TextField, camera area, and action button without Skip button',
      (tester) async {
        OdometerCaptureResult? result;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<OdometerCaptureResult>(
                    MaterialPageRoute(
                      builder: (_) => const OdometerCapturePage(
                        actionLabel: 'Check In',
                        enableCameraOnInit: false,
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Check In · Odometer'), findsOneWidget);
        expect(find.text('Skip'), findsNothing);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.textContaining('Check In'), findsWidgets);

        await tester.enterText(find.byType(TextField), '45230.5');
        await tester.tap(find.text('Check In (Without Photo)'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.readingKm, closeTo(45230.5, 0.001));
        expect(result!.skippedPhoto, isTrue);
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
      expect(find.text('Turn On GPS'), findsOneWidget);
    });

    testWidgets('showDutyActionErrorDialog shows failure alert for server checkout errors', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showDutyActionErrorDialog(
                  context,
                  title: 'Check-Out Failed',
                  error: Exception('Server unavailable (502)'),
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

      expect(find.text('Check-Out Failed'), findsOneWidget);
      expect(find.text('Server unavailable (502)'), findsOneWidget);
    });
  });
}
