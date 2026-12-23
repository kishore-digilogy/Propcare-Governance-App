import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart';
import 'package:propcare_governance/features/activities/presentation/activity_edit_access.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/widgets/activity_execution_view.dart';

class _StubActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ActivityDetailModel _detail({
  required String role,
  String? assignedToId,
  String? assignedToName,
  String status = 'OPEN',
}) {
  return ActivityDetailModel(
    activity: ActivityItemDetailModel(
      id: 'act_1',
      siteId: 'site_123',
      role: role,
      kind: 'GOVERNANCE',
      title: '$role Visit',
      assignedToId: assignedToId,
      assignedToName: assignedToName,
      status: status,
      statusLabel: status == 'COMPLETED' ? 'Completed' : 'Scheduled',
      clientType: 'A',
      code: 'ACT-09006',
      functionLabel: role,
      roleLabel: role,
      frequencyLabel: 'Monthly',
      priority: 'Medium',
      scheduledDate: '2027-02-15',
      dueDate: '2027-02-15',
      template: const [
        ActivityTemplateItemModel(
          key: 'k_1',
          title: 'Client Meeting',
          sortOrder: 0,
        ),
      ],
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
    HiveStorage.mockUserId = null;
  });

  group('Shared role activity access', () {
    test('any Machine Technician can edit a Machine Technician activity', () {
      HiveStorage.mockUserRole = 'MACHINE_TECHNICIAN';
      HiveStorage.mockUserId = 'tech-b';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'MACHINE_TECHNICIAN',
          assignedToId: 'tech-a',
          assignedToName: 'Tech A',
        ),
        isTrue,
      );
    });

    test('any EHS user can edit an EHS activity', () {
      HiveStorage.mockUserRole = 'EHS';
      HiveStorage.mockUserId = 'ehs-b';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'EHS',
          assignedToId: 'ehs-a',
          assignedToName: 'EHS A',
        ),
        isTrue,
      );
    });

    test('any HR user can edit an HR activity', () {
      HiveStorage.mockUserRole = 'HR';
      HiveStorage.mockUserId = 'hr-b';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'HR',
          assignedToId: 'hr-a',
          assignedToName: 'HR A',
        ),
        isTrue,
      );
    });

    test('other roles stay locked to the assigned SPOC', () {
      HiveStorage.mockUserRole = 'CRRM';
      HiveStorage.mockUserId = 'crrm-b';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'CRRM',
          assignedToId: 'crrm-a',
          assignedToName: 'CRRM A',
        ),
        isFalse,
      );
    });

    test('EHS user cannot edit a Machine Technician activity assigned to someone else',
        () {
      HiveStorage.mockUserRole = 'EHS';
      HiveStorage.mockUserId = 'ehs-b';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'MACHINE_TECHNICIAN',
          assignedToId: 'tech-a',
          assignedToName: 'Tech A',
        ),
        isFalse,
      );
    });

    test('non Machine Technician cannot edit even when assignedToId is empty', () {
      HiveStorage.mockUserRole = 'CRRM';
      HiveStorage.mockUserId = 'crrm-a';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'MACHINE_TECHNICIAN',
          assignedToId: null,
          assignedToName: null,
        ),
        isFalse,
      );
    });

    test('non EHS cannot edit an EHS activity even if assigned to them', () {
      HiveStorage.mockUserRole = 'CRRM';
      HiveStorage.mockUserId = 'ehs-a';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'EHS',
          assignedToId: 'ehs-a',
          assignedToName: 'CRRM A',
        ),
        isFalse,
      );
    });

    test('non HR cannot edit an HR activity', () {
      HiveStorage.mockUserRole = 'EHS';
      HiveStorage.mockUserId = 'hr-a';

      expect(
        canCurrentUserEditActivity(
          activityRole: 'HR',
          assignedToId: 'hr-a',
          assignedToName: 'HR A',
        ),
        isFalse,
      );
    });
  });

  testWidgets(
      'Machine Technician can open checklist and visit details for another technician activity',
      (tester) async {
    HiveStorage.mockUserRole = 'MACHINE_TECHNICIAN';
    HiveStorage.mockUserId = 'tech-b';
    final bloc = ActivitiesBloc(
      remoteDataSource: _StubActivitiesRemoteDataSource(),
    );
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: _detail(
              role: 'MACHINE_TECHNICIAN',
              assignedToId: 'tech-a',
              assignedToName: 'Tech A',
            ),
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Only Tech A can edit'), findsNothing);
    expect(find.text('Visit Details'), findsWidgets);
  });

  testWidgets('CRRM stays locked when activity is assigned to another SPOC',
      (tester) async {
    HiveStorage.mockUserRole = 'CRRM';
    HiveStorage.mockUserId = 'crrm-b';
    final bloc = ActivitiesBloc(
      remoteDataSource: _StubActivitiesRemoteDataSource(),
    );
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: _detail(
              role: 'CRRM',
              assignedToId: 'crrm-a',
              assignedToName: 'CRRM A',
            ),
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Only CRRM A can edit and submit this activity.'),
        findsOneWidget);
  });

  testWidgets('CRRM cannot edit a Machine Technician activity', (tester) async {
    HiveStorage.mockUserRole = 'CRRM';
    HiveStorage.mockUserId = 'crrm-a';
    final bloc = ActivitiesBloc(
      remoteDataSource: _StubActivitiesRemoteDataSource(),
    );
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityExecutionView(
            activityDetail: _detail(
              role: 'MACHINE_TECHNICIAN',
              assignedToId: null,
              assignedToName: 'Machine Technician',
            ),
            isSubmittingVisit: false,
            isSendingMom: false,
            bloc: bloc,
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Only ${HiveStorage.scmEquipmentDisplayLabel} role can edit and submit this activity.',
      ),
      findsOneWidget,
    );
  });
}
