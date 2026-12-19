import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/core/storage/storage_keys.dart';
import 'package:propcare_governance/features/dashboard/data/datasources/dashboard_remote_datasource.dart';
import 'package:propcare_governance/features/dashboard/data/models/dashboard_model.dart';
import 'package:propcare_governance/features/dashboard/presentation/bloc/dashboard_bloc.dart';
import 'package:propcare_governance/features/dashboard/presentation/pages/app_shell.dart';
import 'package:propcare_governance/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:propcare_governance/features/issues/presentation/pages/issues_page.dart';

class _IdleDashboardDataSource implements DashboardRemoteDataSource {
  @override
  Future<DashboardModel> getDashboard({
    String? zoneId,
    String? clusterId,
    String? role,
    String? dueFrom,
    String? dueTo,
  }) {
    throw UnimplementedError();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tempDir = Directory.systemTemp.createTempSync('ld_issues_nav_test_');

  setUpAll(() async {
    Hive.init(tempDir.path);
    HiveStorage.box = await Hive.openBox(StorageKeys.appBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    HiveStorage.mockUserRole = 'LD_HEAD';
    await HiveStorage.saveLdAccess(
      allowed: true,
      transition: true,
      training: true,
    );
  });

  tearDown(() {
    HiveStorage.mockUserRole = null;
  });

  testWidgets('L&D Quick Actions shows Issues and hides Checklist Report',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final bloc = DashboardBloc(dataSource: _IdleDashboardDataSource());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: bloc,
          child: const Scaffold(
            body: SingleChildScrollView(child: QuickActionsGridView()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Issues'), findsOneWidget);
    expect(find.text('Checklist Report'), findsNothing);

    await tester.tap(find.text('Issues'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(IssuesPage), findsOneWidget);
  });

  testWidgets('L&D tablet sidebar shows Issues and hides Checklist Report',
      (tester) async {
    tester.view.physicalSize = const Size(834 * 2, 1194 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final testPages =
        List.generate(29, (i) => Scaffold(body: Text('Tablet Page $i')));

    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(pages: testPages),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Issues'), findsOneWidget);
    expect(find.text('Checklist Report'), findsNothing);

    await tester.tap(find.text('Issues'));
    await tester.pumpAndSettle();
    expect(find.text('Tablet Page 15'), findsOneWidget);
  });
}
