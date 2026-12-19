import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/dashboard/data/datasources/dashboard_remote_datasource.dart';
import 'package:propcare_governance/features/dashboard/data/models/dashboard_model.dart';
import 'package:propcare_governance/features/dashboard/presentation/bloc/dashboard_bloc.dart';
import 'package:propcare_governance/features/dashboard/presentation/bloc/dashboard_event.dart';
import 'package:propcare_governance/features/dashboard/presentation/bloc/dashboard_state.dart';
import 'package:propcare_governance/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:propcare_governance/features/tracking/data/db/app_database.dart';
import 'package:propcare_governance/features/tracking/services/tracking/simulated_tracking_platform.dart';
import 'package:propcare_governance/features/tracking/services/tracking_controller.dart';
import 'package:propcare_governance/injection_container.dart';

class _FakeDashboardDataSource implements DashboardRemoteDataSource {
  final DashboardModel model;
  _FakeDashboardDataSource(this.model);

  @override
  Future<DashboardModel> getDashboard({
    String? zoneId,
    String? clusterId,
    String? role,
    String? dueFrom,
    String? dueTo,
  }) async {
    return model;
  }
}

DashboardModel _buildDashboard({
  String selectedRole = 'OVERALL',
  int governanceCompleted = 0,
  int governancePending = 18,
  int governanceDue = 0,
  int governanceOpen = 0,
}) {
  return DashboardModel(
    date: '2026-12-12',
    counts: const DashboardCountsModel(
      sites: 15,
      active: 9,
      inactive: 6,
      live: 9,
      transition: 0,
      pending: 18,
      completed: 0,
      overdue: 0,
      openIssues: 0,
      openActions: 0,
      tatAlerts: 0,
      approvals: 0,
      dueToday: 0,
      special: 0,
    ),
    renewals: const RenewalCountsModel(
      d30: 6,
      d60: 0,
      d90: 0,
      pending: 6,
      items30: [],
      items60: [],
      items90: [],
    ),
    geography: const [],
    spocPerformance: const [],
    chart: const [],
    groups: const [],
    overview: OverviewModel(
      sites: 15,
      live: 9,
      inactive: 6,
      special: 0,
      transition: 0,
      users: 87,
      governancePending: governancePending,
      governanceCompleted: governanceCompleted,
      governanceDue: governanceDue,
      governanceOpen: governanceOpen,
      compliancePct: 0.0,
      surveys: const SurveysSummaryModel(assigned: 6, completed: 4, pending: 2),
      selectedRole: selectedRole,
      governanceList: const [],
    ),
    workspace: const WorkspaceModel(
      viewer: WorkspaceViewerModel(
        id: 'viewer-1',
        name: 'Test User',
        role: 'MACHINE_TECHNICIAN',
        roleLabel: 'Machine Technician',
      ),
      pan: false,
      zones: [],
      clusters: [],
      sites: [],
      siteCount: 15,
    ),
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('HiveStorage.isMachineTechnicianRole', () {
    test('matches Machine Technician and Equipment PPM variants', () {
      expect(HiveStorage.isMachineTechnicianRole('MACHINE_TECHNICIAN'), isTrue);
      expect(HiveStorage.isMachineTechnicianRole('machine_technician'), isTrue);
      expect(HiveStorage.isMachineTechnicianRole('Machine Technician'), isTrue);
      expect(HiveStorage.isMachineTechnicianRole('EQUIPMENT_PPM'), isTrue);
      expect(HiveStorage.isMachineTechnicianRole('Equipment PPM'), isTrue);

      expect(HiveStorage.isMachineTechnicianRole('CRRM'), isFalse);
      expect(HiveStorage.isMachineTechnicianRole('CLUSTER_HEAD'), isFalse);
      expect(HiveStorage.isMachineTechnicianRole('OVERALL'), isFalse);
      expect(HiveStorage.isMachineTechnicianRole(null), isFalse);
      expect(HiveStorage.isMachineTechnicianRole(''), isFalse);
    });
  });

  group('DashboardPage Machine Technician / Equipment PPM visibility', () {
    late AppDatabase database;
    late AppController controller;

    setUp(() {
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
      if (sl.isRegistered<AppController>()) {
        sl.unregister<AppController>();
      }
      controller.dispose();
      await database.close();
    });

    Future<void> pumpWithRole(
      WidgetTester tester, {
      required String role,
      int governanceCompleted = 0,
      int governancePending = 18,
      int governanceDue = 0,
      int governanceOpen = 0,
    }) async {
      tester.view.physicalSize = const Size(480, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final ds = _FakeDashboardDataSource(
        _buildDashboard(
          selectedRole: role,
          governanceCompleted: governanceCompleted,
          governancePending: governancePending,
          governanceDue: governanceDue,
          governanceOpen: governanceOpen,
        ),
      );
      final bloc = DashboardBloc(dataSource: ds)
        ..add(LoadDashboard(role: role));
      await bloc.stream.firstWhere((s) => s is DashboardLoaded);
      addTearDown(bloc.close);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardPage(bloc: bloc),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets(
      'hides Clients under Renewal and Surveys when role is MACHINE_TECHNICIAN and computes Planned = Upcoming + Completed + Overdue',
      (tester) async {
        await pumpWithRole(tester, role: 'MACHINE_TECHNICIAN');

        expect(find.text('Governance Visit Performance'), findsOneWidget);
        expect(find.text('Clients under Renewal'), findsNothing);
        expect(find.text('Surveys'), findsNothing);
        // Upcoming = 18, Completed = 0, Overdue = 0 -> Planned = 18 and Total = 18
        expect(find.text('Upcoming'), findsOneWidget);
        expect(find.text('Overdue'), findsOneWidget);
        expect(find.text('Pending'), findsNothing);
        expect(find.text('18'), findsNWidgets(3));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'hides Clients under Renewal and Surveys when role is EQUIPMENT_PPM',
      (tester) async {
        await pumpWithRole(tester, role: 'EQUIPMENT_PPM');

        expect(find.text('Governance Visit Performance'), findsOneWidget);
        expect(find.text('Clients under Renewal'), findsNothing);
        expect(find.text('Surveys'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'shows Clients under Renewal and Surveys for OVERALL role and Planned = Upcoming + Completed + Overdue',
      (tester) async {
        await pumpWithRole(
          tester,
          role: 'OVERALL',
          governanceCompleted: 15,
          governancePending: 60,
          governanceDue: 8,
          governanceOpen: 10, // intentionally mismatched
        );

        expect(find.text('Clients under Renewal'), findsOneWidget);
        expect(find.text('Governance Visit Performance'), findsOneWidget);
        expect(find.text('Surveys'), findsOneWidget);
        // Upcoming 60 + Completed 15 + Overdue 8 = Planned 83
        expect(find.text('83'), findsNWidgets(2)); // Planned tile + Total pill
        expect(find.text('60'), findsOneWidget); // Upcoming
        expect(find.text('15'), findsWidgets); // Completed
        expect(find.text('8'), findsOneWidget); // Overdue
        expect(find.text('Pending'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
