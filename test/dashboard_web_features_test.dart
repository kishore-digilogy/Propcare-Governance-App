import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/features/dashboard/data/models/dashboard_model.dart';
import 'package:propcare_governance/features/dashboard/presentation/pages/dashboard_page.dart';

void main() {
  final sampleDashboard = DashboardModel(
    date: '2026-11-17',
    drillZoneId: '533c4cbd-cce8-480f-a447-96a60f3a39f2',
    counts: const DashboardCountsModel(
      sites: 15,
      active: 9,
      inactive: 6,
      live: 9,
      transition: 0,
      pending: 9,
      completed: 2,
      overdue: 0,
      openIssues: 0,
      openActions: 0,
      tatAlerts: 0,
      approvals: 0,
      dueToday: 0,
      special: 0,
    ),
    renewals: const RenewalCountsModel(
      d30: 2,
      d60: 2,
      d90: 0,
      pending: 1,
      items30: [],
      items60: [],
      items90: [],
    ),
    geography: [],
    spocPerformance: [],
    chart: [],
    groups: [],
    overview: const OverviewModel(
      sites: 15,
      live: 9,
      inactive: 6,
      special: 0,
      transition: 0,
      users: 87,
      governancePending: 9,
      governanceCompleted: 2,
      governanceDue: 0,
      compliancePct: 18.0,
      surveys: SurveysSummaryModel(assigned: 0, completed: 0, pending: 0),
      governanceParams: [
        GovernanceParamModel(
          key: 'siteVisits',
          label: 'Site Visits',
          icon: 'visit',
          target: 11,
          completed: 2,
          pending: 9,
          due: 0,
          momCompleted: 2,
          momPending: 0,
        ),
        GovernanceParamModel(
          key: 'misMmr',
          label: 'MIS / MMR Submission',
          icon: 'mis',
          target: 14,
          completed: 0,
          pending: 14,
          due: 0,
          momCompleted: 0,
          momPending: 0,
        ),
        GovernanceParamModel(
          key: 'ehs',
          label: 'EHS Activities',
          icon: 'ehs',
          target: 9,
          completed: 0,
          pending: 9,
          due: 0,
          momCompleted: 0,
          momPending: 0,
        ),
        GovernanceParamModel(
          key: 'hr',
          label: 'HR Activities',
          icon: 'hr',
          target: 9,
          completed: 0,
          pending: 9,
          due: 0,
          momCompleted: 0,
          momPending: 0,
        ),
        GovernanceParamModel(
          key: 'rr',
          label: 'R&R Activities',
          icon: 'rr',
          target: 0,
          completed: 0,
          pending: 0,
          due: 0,
          momCompleted: 0,
          momPending: 0,
        ),
      ],
      selectedRole: 'CRRM',
      roleFilterRoles: [
        RoleOptionModel(role: 'CRRM', label: 'CRRM / Super Admin'),
        RoleOptionModel(role: 'ZONAL_HEAD', label: 'Zonal Head'),
        RoleOptionModel(role: 'CLUSTER_EXECUTIVE', label: 'Cluster Executive'),
      ],
      alerts: [
        KeyAlertModel(
          tone: 'red',
          title: 'Governance overdue',
          detail: '2 team activities past due in your allocation.',
          href: '/activities/team?statusBucket=due',
          count: 2,
        ),
      ],
      upcoming: [
        UpcomingActivityModel(
          id: 'act-sample-1',
          title: 'Cluster Executive Visit',
          siteName: 'Orange',
          dueDate: '2026-11-18',
          daysUntil: 1,
          state: 'Upcoming',
        ),
      ],
      governanceList: [],
    ),
    workspace: const WorkspaceModel(
      viewer: WorkspaceViewerModel(
        id: 'viewer-1',
        name: 'PropCare Admin',
        role: 'CRRM',
        roleLabel: 'CRRM / Super Admin',
      ),
      pan: true,
      zones: [
        ZoneModel(
          id: '533c4cbd-cce8-480f-a447-96a60f3a39f2',
          name: 'Andra Pradesh',
          sites: 5,
          live: 3,
          transition: 0,
          clusters: 1,
        ),
        ZoneModel(
          id: 'zone-tn',
          name: 'Tamil Nadu',
          sites: 10,
          live: 6,
          transition: 0,
          clusters: 6,
        ),
      ],
      clusters: [
        ClusterModel(
          id: 'cluster-1',
          name: 'Bhopur',
          zoneName: 'Andra Pradesh',
          sites: 5,
          live: 3,
          transition: 0,
        ),
      ],
      sites: [],
      roles: [
        RoleOptionModel(role: 'CRRM', label: 'CRRM / Super Admin'),
        RoleOptionModel(role: 'ZONAL_HEAD', label: 'Zonal Head'),
      ],
      siteCount: 15,
    ),
  );

  testWidgets('Dashboard renders top 4 stat cards with values matching web', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WebTopStatCards(data: sampleDashboard),
          ),
        ),
      ),
    );

    expect(find.text('Total Sites'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('Live Sites'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('Lost Sites'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('Special Attention'), findsOneWidget);
  });

  testWidgets(
    'Dashboard filter bar, governance parameters, surveys, and alerts render properly',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DashboardFilterBar(
                    data: sampleDashboard,
                    selectedZoneId: null,
                    selectedClusterId: null,
                    selectedRole: null,
                    onFilterChanged: (_, __, ___, [____, _____, ______ = false]) {},
                  ),
                  WebTopStatCards(data: sampleDashboard),
                  WebSurveysCard(surveys: sampleDashboard.overview.surveys),
                  WebGovernanceParamsGrid(
                    params: sampleDashboard.overview.governanceParams,
                  ),
                  WebAlertsAndUpcomingCard(
                    alerts: sampleDashboard.overview.alerts,
                    upcoming: sampleDashboard.overview.upcoming,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Verify 4 Stat Cards
      expect(find.text('Total Sites'), findsOneWidget);
      expect(find.text('15'), findsOneWidget);
      expect(find.text('Live Sites'), findsOneWidget);
      expect(find.text('9'), findsWidgets);
      expect(find.text('Lost Sites'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('Special Attention'), findsOneWidget);
      expect(find.text('0'), findsWidgets);

      // Verify Surveys card (without View All button)
      expect(find.text('Surveys'), findsOneWidget);
      expect(find.text('Assigned'), findsOneWidget);

      // Verify 5 Governance Parameter cards
      expect(find.text('Site Visits'), findsOneWidget);
      expect(find.text('MIS / MMR Submission'), findsOneWidget);
      expect(find.text('EHS Activities'), findsOneWidget);
      expect(find.text('HR Activities'), findsOneWidget);
      expect(find.text('R&R Activities'), findsOneWidget);

      // Verify Completed and Pending in governance cards (Target & MOM removed)
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Target'), findsNothing);
      expect(find.text('MOM'), findsNothing);

      // Verify Alerts & Upcoming
      expect(find.text('Key Alerts'), findsOneWidget);
      expect(find.text('Governance overdue'), findsOneWidget);
      expect(
        find.text('2 team activities past due in your allocation.'),
        findsOneWidget,
      );
      expect(find.text('DUE'), findsOneWidget);

      expect(find.text('Upcoming Activities'), findsOneWidget);
      expect(find.text('Cluster Executive Visit'), findsOneWidget);
      expect(find.text('Orange'), findsOneWidget);
      expect(find.text('Tomorrow'), findsOneWidget);

      // Tapping any Governance Parameter card opens Under Discussion notice
      await tester.ensureVisible(find.text('Site Visits'));
      await tester.tap(find.text('Site Visits'));
      await tester.pumpAndSettle();

      expect(find.text('Under Discussion'), findsOneWidget);
      expect(find.textContaining('Stay tuned!'), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Under Discussion'), findsNothing);
    },
  );

  testWidgets(
    'Upcoming activities card shows 5 preview items without pagination details and View All opens UpcomingActivitiesPage with min page size 10',
    (tester) async {
      final twelveActivities = List.generate(
        12,
        (index) => UpcomingActivityModel(
          id: 'act-$index',
          title: 'Activity #$index',
          siteName: 'Site $index',
          dueDate: '2026-11-20',
          daysUntil: index + 1,
          state: 'Upcoming',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WebAlertsAndUpcomingCard(
                alerts: const [],
                upcoming: twelveActivities,
              ),
            ),
          ),
        ),
      );

      // Dashboard card shows 5 items and View All without pagination details
      expect(find.text('Activity #0'), findsOneWidget);
      expect(find.text('Activity #4'), findsOneWidget);
      expect(find.text('Activity #5'), findsNothing);
      expect(find.textContaining('Showing '), findsNothing);
      expect(find.textContaining('Page '), findsNothing);
      expect(find.text('View All'), findsOneWidget);

      // Tap View All -> opens dedicated UpcomingActivitiesPage with page size 10
      await tester.ensureVisible(find.text('View All'));
      await tester.tap(find.text('View All'));
      await tester.pumpAndSettle();

      expect(find.text('10 / pg'), findsOneWidget);
      expect(find.text('Showing 1–10 of 12'), findsOneWidget);
      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(find.text('Activity #0'), findsOneWidget);

      // Advance to Page 2 on dedicated page
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Showing 11–12 of 12'), findsOneWidget);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      expect(find.text('Activity #10'), findsOneWidget);
      expect(find.text('Activity #11'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('DashboardFilterBar renders without overflow on narrow 360px and 320px mobile screens with active role filter', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DashboardFilterBar(
              data: sampleDashboard,
              selectedZoneId: null,
              selectedClusterId: null,
              selectedRole: 'COO',
              onFilterChanged: (_, __, ___, [____, _____, ______ = false]) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dashboard Filters'), findsOneWidget);
    expect(find.text('1 active'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Hide'), findsOneWidget);
    expect(find.text('COO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DashboardBelowFilterShimmer renders properly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: DashboardBelowFilterShimmer()),
        ),
      ),
    );

    expect(find.byType(DashboardBelowFilterShimmer), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('GovernanceCard renders styled header, Total pill, and status containers without overflow on 360px screen', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: GovernanceCard(overview: sampleDashboard.overview),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Governance Visit Performance'), findsOneWidget);
    expect(find.text('Planned · Upcoming · Completed · Overdue'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    // Upcoming 9 + Completed 2 + Overdue 0 = Planned 11
    expect(find.text('11'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);

    // Tapping empty header area does NOT navigate away from GovernanceCard
    await tester.tap(find.text('Governance Visit Performance'));
    await tester.pumpAndSettle();
    expect(find.text('Governance Visit Performance'), findsOneWidget);

    // Tapping the chart highlights the tapped segment and shows status/count hint
    final customPaintFinder = find.descendant(
      of: find.byType(GovernanceCard),
      matching: find.byType(CustomPaint),
    );
    final tapPoint = tester.getCenter(customPaintFinder) + const Offset(25, 0);
    await tester.tapAt(tapPoint);
    await tester.pumpAndSettle();
    expect(find.textContaining('· 9'), findsOneWidget);
    expect(find.textContaining('%'), findsWidgets);

    // Tapping the same segment again clears the highlight without navigating
    await tester.tapAt(tapPoint);
    await tester.pumpAndSettle();
    expect(find.textContaining('· 9'), findsNothing);
    expect(find.text('Governance Visit Performance'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('KeyAlertModel.fromJson parses optional time and dates cleanly', () {
    final withClockTime = KeyAlertModel.fromJson({
      'tone': 'red',
      'title': 'SOS alert',
      'detail': 'Help needed',
      'time': '10:30',
    });
    expect(withClockTime.time, '10:30');

    final withDateOnly = KeyAlertModel.fromJson({
      'tone': 'orange',
      'title': 'Renewal Watch',
      'detail': 'Expiring soon',
      'dueDate': '2026-12-04',
    });
    expect(withDateOnly.time, '4 Dec');

    final withoutTime = KeyAlertModel.fromJson({
      'tone': 'blue',
      'title': 'Open tickets',
      'detail': '2 active issues',
    });
    expect(withoutTime.time, isNull);
  });

  testWidgets(
    'Key Alerts and Upcoming Activities render without outer containers, use muted squircle avatars, and cut top-right notch only on Upcoming Activities',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.white,
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: WebAlertsAndUpcomingCard(
                alerts: const [
                  KeyAlertModel(
                    tone: 'red',
                    title: 'Governance overdue',
                    detail: '1 activity past due for your role.',
                    href: '/activities/team?statusBucket=due',
                    count: 1,
                    time: '10:30',
                  ),
                  KeyAlertModel(
                    tone: 'orange',
                    title: 'Renewal Watch (30d)',
                    detail: '2 sites due for renewal.',
                    href: '/sites/renewals',
                    count: 2,
                  ),
                  KeyAlertModel(
                    tone: 'blue',
                    title: 'Open Issues',
                    detail: '3 issues assigned.',
                    href: '/issues',
                    count: 3,
                  ),
                ],
                upcoming: const [
                  UpcomingActivityModel(
                    id: 'act-today',
                    title: 'Cluster Lead Visit',
                    siteName: 'Hero Motocorp Limited HK',
                    dueDate: '2026-12-04',
                    daysUntil: 0,
                    state: 'Today',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Headers and item text render directly without outer card containers
      expect(find.text('Key Alerts'), findsOneWidget);
      expect(find.text('Upcoming Activities'), findsOneWidget);
      expect(find.text('Governance overdue'), findsOneWidget);
      expect(find.text('10:30'), findsOneWidget);
      expect(find.text('DUE'), findsOneWidget);
      expect(find.text('30D'), findsOneWidget);
      expect(find.text('OPEN'), findsOneWidget);
      expect(find.text('Cluster Lead Visit'), findsOneWidget);
      expect(find.text('Hero Motocorp Limited HK'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);

      // Verify avatar squircle colors match the muted coral-red / warm amber / slate-blue palette
      final containers = tester.widgetList<Container>(find.byType(Container));
      final avatarDecorations = containers
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .toList();
      expect(avatarDecorations, contains(const Color(0xFFDC6B6B)));
      expect(avatarDecorations, contains(const Color(0xFFE59A4C)));
      expect(avatarDecorations, contains(const Color(0xFF5B9BD5)));

      // Only Upcoming Activities card has the top-right cutout notch (none on Key Alerts)
      final clippedPaths = tester
          .widgetList<ClipPath>(find.byType(ClipPath))
          .where((cp) => cp.clipper != null)
          .toList();
      expect(clippedPaths.length, 1);

      // Due label sits in top-right notch with black-with-opacity styling
      final todayWidget = tester.widget<Text>(find.text('Today'));
      expect(todayWidget.style?.color, Colors.black.withValues(alpha: 0.65));

      // Both Key Alerts cards and Upcoming Activity cards use soft grey #F3F4F6 fill
      final cardMaterials = tester
          .widgetList<Material>(find.byType(Material))
          .where((m) => m.color == const Color(0xFFF3F4F6))
          .toList();
      expect(cardMaterials.length, 4);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Dashboard Reset stays disabled until a filter is applied', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    String api(DateTime d) {
      final y = d.year.toString().padLeft(4, '0');
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      return '$y-$m-$day';
    }

    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts([
        GoogleFonts.outfit(),
        GoogleFonts.outfit(fontWeight: FontWeight.w500),
        GoogleFonts.outfit(fontWeight: FontWeight.w600),
        GoogleFonts.outfit(fontWeight: FontWeight.w700),
      ]);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardFilterBar(
            data: sampleDashboard,
            selectedZoneId: null,
            selectedClusterId: null,
            selectedRole: 'OVERALL',
            selectedDueFrom: api(DateTime(now.year, now.month, 1)),
            selectedDueTo: api(DateTime(now.year, now.month + 1, 0)),
            onFilterChanged: (_, __, ___, [____, _____, ______ = false]) {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Dashboard Filters'), findsOneWidget);
    final resetButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Reset'),
    );
    expect(resetButton.onPressed, isNull);

    await tester.tap(find.text('Andra Pradesh'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final enabledReset = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Reset'),
    );
    expect(enabledReset.onPressed, isNotNull);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
