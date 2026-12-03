import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:propcare_governance/features/tracking/data/db/app_database.dart';
import 'package:propcare_governance/features/tracking/presentation/widgets/dashboard_tracking_header.dart';
import 'package:propcare_governance/features/tracking/services/tracking/simulated_tracking_platform.dart';
import 'package:propcare_governance/features/tracking/services/tracking_controller.dart';
import 'package:propcare_governance/injection_container.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late AppController controller;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    database = AppDatabase.forTesting();
    controller = AppController(
      database: database,
      platform: SimulatedTrackingPlatform(batteryProvider: () async => 87),
    );

    if (sl.isRegistered<AppController>()) {
      sl.unregister<AppController>();
    }
    sl.registerSingleton<AppController>(controller);
  });

  tearDown(() async {
    controller.dispose();
    await database.close();
  });

  testWidgets('Check in button does not switch to loading state on mount or scroll', (tester) async {
    await tester.runAsync(() async {
      await controller.bootstrap();
    });

    final scrollOffset = ValueNotifier<double>(0.0);
    addTearDown(scrollOffset.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ValueListenableBuilder<double>(
                valueListenable: scrollOffset,
                builder: (context, offset, child) {
                  final progress = (offset / 180.0).clamp(0.0, 1.0);
                  final heightFactor = (1.0 - progress).clamp(0.001, 1.0);
                  return IgnorePointer(
                    ignoring: heightFactor < 0.2,
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: heightFactor,
                        child: Opacity(
                          opacity: heightFactor <= 0.01 ? 0.0 : heightFactor,
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
                child: const DashboardTrackingHeader(),
              ),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.axis == Axis.vertical) {
                      scrollOffset.value = n.metrics.pixels.clamp(0.0, 180.0);
                    }
                    return false;
                  },
                  child: ListView.builder(
                    itemCount: 30,
                    itemBuilder: (_, i) => SizedBox(height: 80, child: Text('Item $i')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Immediately after first pump (before background sync finishes), Check in is shown without spinner
    expect(find.text('Check in'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // Scroll down past collapse threshold and back up
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump();

    expect(find.text('Check in'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);

    // Let background Dio test request timer complete cleanly before test teardown.
    await tester.pump(const Duration(milliseconds: 100));
  });
}
