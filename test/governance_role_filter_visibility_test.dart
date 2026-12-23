import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/models/site_activity_item_model.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_bloc.dart';
import 'package:propcare_governance/features/activities/presentation/bloc/activities_state.dart';
import 'package:propcare_governance/features/activities/presentation/pages/activities_page.dart';

class _StubActivitiesRemoteDataSource implements ActivitiesRemoteDataSource {
  @override
  Future<SiteActivitiesResponseModel> getActivities({
    String? view,
    String? siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? statusBucket,
    String? role,
    String? zoneId,
    String? clusterId,
    String? clientType,
    String? dueFrom,
    String? dueTo,
    String? kind,
    bool ops = false,
    bool includeTraining = false,
  }) async {
    return SiteActivitiesResponseModel(
      items: const [],
      total: 0,
      limit: 10,
      offset: 0,
      counts: const SiteActivityCountsModel(
        today: 0,
        upcoming: 0,
        pending: 0,
        overdue: 0,
        all: 0,
        scheduled: 0,
        assigned: 0,
        completed: 0,
        summaryOverdue: 0,
      ),
      view: view ?? 'mine',
      myRole: '',
      myRoleLabel: '',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpFilter(
  WidgetTester tester, {
  required bool isTeam,
  required bool isOverall,
}) async {
  final bloc = ActivitiesBloc(
    remoteDataSource: _StubActivitiesRemoteDataSource(),
  );
  bloc.emit(ActivitiesLoaded(
    view: isOverall ? 'overall' : (isTeam ? 'below' : 'mine'),
  ));
  addTearDown(bloc.close);

  await tester.pumpWidget(
    MaterialApp(
      home: ActivitiesPage(
        isTeam: isTeam,
        isOverall: isOverall,
        bloc: bloc,
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('Filter'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() {
    MetaService.instance.setMockMeta(const MetaDataModel(
      users: [],
      sites: [],
      units: [],
    ));
  });

  testWidgets('My Governance filter has no Role field', (tester) async {
    await _pumpFilter(tester, isTeam: false, isOverall: false);

    expect(find.text('Filter My Governance'), findsOneWidget);
    expect(find.text('Role'), findsNothing);
    expect(find.text('Zone'), findsOneWidget);
  });

  testWidgets('Overall Governance filter keeps Role field', (tester) async {
    await _pumpFilter(tester, isTeam: false, isOverall: true);

    expect(find.text('Filter Overall Governance'), findsOneWidget);
    expect(find.text('Role'), findsOneWidget);
  });

  testWidgets('Team Governance filter keeps Role field', (tester) async {
    await _pumpFilter(tester, isTeam: true, isOverall: false);

    expect(find.text('Filter Team Governance'), findsOneWidget);
    expect(find.text('Role'), findsOneWidget);
  });
}
