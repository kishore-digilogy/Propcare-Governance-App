import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/core/widgets/connected_nodes_loader.dart';
import 'package:propcare_governance/features/activities/data/models/activity_site_summary_model.dart';
import 'package:propcare_governance/features/activities/data/models/site_activity_item_model.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/pages/activities_page.dart';
import 'package:propcare_governance/features/activities/presentation/pages/activity_execution_page.dart';

import 'activities_test.dart';

void main() {
  testWidgets('ConnectedNodesLoader renders centered CustomPaint and default message on white background', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ConnectedNodesLoader(),
        ),
      ),
    );

    expect(find.byType(ConnectedNodesLoader), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.byType(RepaintBoundary), findsWidgets);
    expect(find.text('Connecting your workspace...'), findsOneWidget);

    final coloredBox = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(ConnectedNodesLoader),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(coloredBox.color, const Color(0xFFFFFFFF));

    // Advance smoothly across the 1.5s cycle without errors.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('ConnectedNodesLoader supports custom message, inline mode, and lifecycle pause/resume', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            height: 120,
            child: ConnectedNodesLoader(
              fullScreen: false,
              message: 'Loading governance data...',
              nodeCount: 5,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Loading governance data...'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 100));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 200));

    // Clean disposal when removed from tree.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
  });

  testWidgets('ConnectedNodesLoader omits message when null or empty and adapts to narrow width', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 140,
            height: 100,
            child: ConnectedNodesLoader(
              fullScreen: false,
              message: '',
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Governance screens (ActivitiesPage & ActivityExecutionPage) use ConnectedNodesLoader while loading', (tester) async {
    MetaService.instance.setMockMeta(const MetaDataModel(
      users: [],
      sites: [MetaSiteModel(id: 's1', name: 'Site 1')],
      units: [],
    ));
    final mockDs = MockActivitiesRemoteDataSource(
      bySiteResponse: const ActivitiesBySiteResponseModel(
        items: [],
        pending: 0,
        completed: 0,
        total: 0,
        view: 'mine',
        myRoleLabel: 'CRRM / Super Admin',
      ),
      siteActivitiesResponse: const SiteActivitiesResponseModel(
        items: [],
        total: 0,
        limit: 10,
        offset: 0,
        counts: SiteActivityCountsModel(
          today: 0,
          upcoming: 0,
          pending: 0,
          overdue: 0,
          all: 0,
          scheduled: 0,
          assigned: 0,
          completed: 0,
          summaryOverdue: 0,
          summaryPending: 0,
        ),
        view: 'mine',
        myRole: 'CRRM',
        myRoleLabel: 'CRRM / Super Admin',
      ),
    );
    final bloc = ActivitiesBloc(remoteDataSource: mockDs);

    await tester.pumpWidget(
      MaterialApp(
        home: ActivitiesPage(isTeam: false, bloc: bloc),
      ),
    );
    // Initial frame while bloc is loading uses ConnectedNodesLoader.
    expect(find.byType(ConnectedNodesLoader), findsOneWidget);
    expect(find.text('Connecting your workspace...'), findsOneWidget);

    final executionBloc = ActivitiesBloc(remoteDataSource: mockDs);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityExecutionPage(
          activityId: '09006f56-0127-43ab-98d2-d6b5ee528b16',
          bloc: executionBloc,
        ),
      ),
    );
    expect(find.byType(ConnectedNodesLoader), findsOneWidget);
    expect(find.text('Connecting your workspace...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    executionBloc.close();
    bloc.close();
  });
}
