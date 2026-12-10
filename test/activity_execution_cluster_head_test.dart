import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/widgets/activity_execution_view.dart';

class _StubActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ActivityDetailModel _makeDetail({
  required String role,
  required List<ActivityTemplateItemModel> template,
}) {
  return ActivityDetailModel(
    activity: ActivityItemDetailModel(
      id: 'act_1',
      siteId: 'site_123',
      role: role,
      kind: 'GOVERNANCE',
      title: '$role Visit',
      status: 'OPEN',
      statusLabel: 'Scheduled',
      clientType: 'A+',
      code: 'ACT-09006',
      functionLabel: role,
      roleLabel: role,
      frequencyLabel: 'Weekly',
      priority: 'High',
      scheduledDate: '2026-12-10',
      dueDate: '2026-12-10',
      template: template,
    ),
    site: const ActivitySiteDetailModel(
      id: 'site_123',
      name: 'Apple',
      code: 'apple1126001',
      clientName: 'Apple',
      clientEmail: 'client@apple.com',
      contactPersonName: 'Ramajayam',
      city: 'Chennai',
      state: 'TN',
      zoneId: 'z_1',
      status: 'LIVE',
    ),
  );
}

void main() {
  tearDown(() {
    HiveStorage.mockUserRole = null;
  });

  const templateItems = [
    ActivityTemplateItemModel(
      key: 'k_1',
      title: 'Client Meeting',
      sortOrder: 0,
    ),
  ];

  testWidgets('Shows Walk Around Checklist for non-Cluster Head role (EHS)', (tester) async {
    HiveStorage.mockUserRole = 'EHS';
    final detail = _makeDetail(role: 'EHS', template: templateItems);
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: detail,
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Walk Around Checklist · EHS'), findsOneWidget);
    expect(find.text('Client Meeting'), findsOneWidget);
    expect(find.text('Visit Details'), findsWidgets);
  });

  testWidgets('Hides Walk Around Checklist container when activity role is CLUSTER_HEAD', (tester) async {
    HiveStorage.mockUserRole = 'CRRM';
    final detail = _makeDetail(role: 'CLUSTER_HEAD', template: templateItems);
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: detail,
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Walk Around Checklist'), findsNothing);
    expect(find.text('Client Meeting'), findsNothing);
    expect(find.text('Visit Details'), findsWidgets);
  });

  testWidgets('Hides Walk Around Checklist container when logged-in user role is CLUSTER_HEAD', (tester) async {
    HiveStorage.mockUserRole = 'CLUSTER_HEAD';
    final detail = _makeDetail(role: 'EHS', template: templateItems);
    final bloc = ActivitiesBloc(remoteDataSource: _StubActivitiesRemoteDataSource());
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: detail,
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Walk Around Checklist'), findsNothing);
    expect(find.text('Client Meeting'), findsNothing);
    expect(find.text('Visit Details'), findsWidgets);
  });
}
