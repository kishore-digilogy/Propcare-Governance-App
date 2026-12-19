import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/features/training/data/datasources/ld_training_remote_datasource.dart';
import 'package:propcare_governance/features/training/data/models/ld_training_moms_model.dart';
import 'package:propcare_governance/features/training/data/models/ld_training_site_model.dart';
import 'package:propcare_governance/features/training/presentation/pages/ld_training_moms_page.dart';

class _FakeLdTrainingDataSource implements LdTrainingRemoteDataSource {
  LdTrainingMomsResponse response;
  LdTrainingMomsResponse? responseAfterSend;
  String? lastSiteId;
  String? lastSentSessionId;
  int getMomsCalls = 0;

  _FakeLdTrainingDataSource(this.response, {this.responseAfterSend});

  @override
  Future<LdTrainingMomsResponse> getMoms() async {
    getMomsCalls++;
    return response;
  }

  @override
  Future<LdTrainingModuleMomsModel> getModuleMoms() async =>
      const LdTrainingModuleMomsModel();

  @override
  Future<LdTrainingSiteModel> getSite(String siteId) async {
    lastSiteId = siteId;
    return LdTrainingSiteModel(
      id: 'session-1',
      siteId: siteId,
      site: LdTrainingSiteInfo(
        id: siteId,
        name: 'Apple',
        clientEmail: 'apple@example.com',
      ),
    );
  }

  @override
  Future<LdTrainingSiteModel> sendMom({
    required String sessionId,
    required Map<String, dynamic> payload,
  }) async {
    lastSentSessionId = sessionId;
    if (responseAfterSend != null) {
      response = responseAfterSend!;
    }
    return LdTrainingSiteModel(
      id: sessionId,
      siteId: 'site-apple',
      site: const LdTrainingSiteInfo(id: 'site-apple', name: 'Apple'),
    );
  }
}

void main() {
  test('parses GET /ld-training/moms pending and completed rows', () {
    final parsed = LdTrainingMomsResponse.fromJson({
      'pending': 1,
      'completed': 0,
      'items': [
        {
          'siteId': 'site-apple',
          'siteName': 'Apple',
          'siteCode': 'AP01',
          'siteCity': 'Chennai',
          'clientName': 'Apple Client',
          'pending': 1,
          'completed': 0,
          'moms': [],
        },
      ],
    });

    expect(parsed.pending, 1);
    expect(parsed.completed, 0);
    expect(parsed.pendingSites, hasLength(1));
    expect(parsed.pendingSites.first.siteName, 'Apple');
    expect(parsed.completedRows, isEmpty);
  });

  testWidgets('L&D MOM page shows pending count from /ld-training/moms',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ds = _FakeLdTrainingDataSource(
      LdTrainingMomsResponse.fromJson({
        'pending': 1,
        'completed': 0,
        'items': [
          {
            'siteId': 'site-apple',
            'siteName': 'Apple',
            'siteCode': 'AP01',
            'siteCity': 'Chennai',
            'clientName': 'Apple Client',
            'pending': 1,
            'completed': 0,
            'moms': [],
          },
        ],
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LdTrainingMomsPage(dataSource: ds),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Pending MOM'), findsOneWidget);
    expect(find.text('Completed MOM'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('No completed MOM'), findsOneWidget);

    await tester.tap(find.text('Pending MOM'));
    await tester.pump();

    expect(find.text('Apple'), findsOneWidget);
    expect(find.text('L&D Training'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Showing 1–1 of 1'), findsNothing);
    expect(find.text('Page 1 of 1'), findsNothing);
  });

  testWidgets('L&D MOM pending list paginates after the first 10 sites',
      (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final items = List.generate(
      11,
      (i) => {
        'siteId': 'site-$i',
        'siteName': 'Site $i',
        'siteCode': 'S$i',
        'pending': 1,
        'completed': 0,
        'moms': [],
      },
    );
    final ds = _FakeLdTrainingDataSource(
      LdTrainingMomsResponse.fromJson({
        'pending': 11,
        'completed': 0,
        'items': items,
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LdTrainingMomsPage(
          dataSource: ds,
          initialTabIndex: 1,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Site 0'), findsOneWidget);
    expect(find.text('Site 10'), findsNothing);
    expect(find.text('Showing 1–10 of 11'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pump();

    expect(find.text('Site 10'), findsOneWidget);
    expect(find.text('Site 0'), findsNothing);
    expect(find.text('Showing 11–11 of 11'), findsOneWidget);
    expect(find.text('Page 2 of 2'), findsOneWidget);
  });

  testWidgets('sending L&D MOM refreshes pending and completed counts',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ds = _FakeLdTrainingDataSource(
      LdTrainingMomsResponse.fromJson({
        'pending': 1,
        'completed': 0,
        'items': [
          {
            'siteId': 'site-apple',
            'siteName': 'Apple',
            'siteCode': 'AP01',
            'siteCity': 'Chennai',
            'clientName': 'Apple Client',
            'pending': 1,
            'completed': 0,
            'moms': [],
          },
        ],
      }),
      responseAfterSend: LdTrainingMomsResponse.fromJson({
        'pending': 0,
        'completed': 1,
        'items': [
          {
            'siteId': 'site-apple',
            'siteName': 'Apple',
            'siteCode': 'AP01',
            'siteCity': 'Chennai',
            'clientName': 'Apple Client',
            'pending': 0,
            'completed': 1,
            'moms': [
              {
                'id': 'mom-1',
                'subject': 'L&D Training MOM - Apple',
                'sentAt': '2026-12-19T12:30:00.000Z',
                'module': 'L&D Training',
              },
            ],
          },
        ],
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: LdTrainingMomsPage(
          dataSource: ds,
          initialTabIndex: 1,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Apple'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Send MOM'), findsOneWidget);
    final bodyField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'E.G. Dear HR / L&D,',
    );
    await tester.enterText(bodyField, 'Training completed.');
    await tester.ensureVisible(find.text('Send MOM'));
    await tester.tap(find.text('Send MOM'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(ds.lastSentSessionId, 'session-1');
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(ds.getMomsCalls, greaterThan(1));
  });
}
