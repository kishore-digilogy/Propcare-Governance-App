import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/features/sites/data/datasources/sites_remote_datasource.dart';
import 'package:propcare_governance/features/sites/data/models/site_detail_model.dart';
import 'package:propcare_governance/features/sites/data/models/site_model.dart';
import 'package:propcare_governance/features/sites/data/models/transition_detail_model.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/transition_detail_bloc.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/transition_detail_event.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/transition_detail_state.dart';
import 'package:propcare_governance/features/sites/presentation/pages/transition_site_detail_page.dart';

class MockTransitionDetailRemoteDataSource implements SitesRemoteDataSource {
  final TransitionSiteDetailResponseModel detailResponse;

  MockTransitionDetailRemoteDataSource(this.detailResponse);

  @override
  Future<SitesResponseModel> getSites({
    int offset = 0,
    int limit = 20,
    String? zoneId,
    String? clusterId,
    String? clientType,
    String? mode,
    String? status,
    String? search,
    String? tab,
    String? transition,
    String? industryTypeId,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<RenewalSitesResponseModel> getRenewalSites({
    String window = '30',
    int offset = 0,
    int limit = 20,
    String? zoneId,
    String? clusterId,
    String? clientType,
    String? search,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<SiteDetailResponseModel> getSiteDetail(String siteId) async {
    throw UnimplementedError();
  }

  @override
  Future<TransitionSiteDetailResponseModel> getTransitionDetail(String siteId) async {
    return detailResponse;
  }

  @override
  Future<TransitionSiteDetailResponseModel> saveTransitionAction(
    String siteId, {
    required String action,
    required List<Map<String, dynamic>> items,
    required Map<String, dynamic> kickoff,
  }) async {
    return detailResponse;
  }

  @override
  Future<void> raiseTransitionIssue(
    String siteId, {
    required String phase,
    required String key,
    required String issue,
    required String ownerId,
    required String remarks,
  }) async {}

  @override
  Future<void> updateSpecialAttention(
    String siteId, {
    required bool enabled,
    required String fromDate,
    required String toDate,
    required String reason,
  }) async {}

  @override
  Future<void> updateClassification(
    String siteId, {
    required String clientType,
    required String effectiveDate,
    required String reason,
  }) async {}

  @override
  Future<void> updateLifecycle(
    String siteId, {
    required String action,
    required String reason,
  }) async {}

  @override
  Future<void> updateManpower(
    String siteId, {
    required int manpowerRequired,
    required int manpowerDeployed,
  }) async {}
}

void main() {
  const sampleJson = {
    "site": {
      "id": "93130acb-01ba-4883-aef5-baf9e6d7f85e",
      "name": "Space Intel",
      "code": "SPACEI_0001",
      "clientName": "Space Intel",
      "clientEmail": "kishore@gmail.com",
      "contactPersonName": "Kishore",
      "contactPhone": "9087654321",
      "city": "NA",
      "state": "NA",
      "zoneName": "Karnataka",
      "clusterName": "City & ORR",
      "serviceName": "HK",
      "billingPm": "740000.00",
      "clientType": "A",
      "contractAwardDate": "2026-10-30",
      "contractStartDate": "2026-10-31",
      "contractEndDate": "2026-11-30",
      "status": "LIVE",
      "mode": "NEW",
      "manpowerRequired": 32,
      "manpowerDeployed": 0,
      "shortage": 32,
      "ldStatus": "OPEN",
      "ldTransitionComplete": false,
      "ldVerifiedAt": null
    },
    "ldPreview": {
      "kickoff": {
        "withClient": "YES",
        "date": "2026-10-30",
        "participants": ["CRRM", "Ops", "Client"],
        "meeting": "COMPLETED",
        "contractAwardDate": "2026-10-30",
        "contractStartDate": "2026-10-31",
        "contractEndDate": "2026-11-30"
      },
      "review": {
        "status": "OPEN",
        "submittedAt": null,
        "verifiedAt": null,
        "note": ""
      },
      "internal": [
        {
          "phase": "INTERNAL",
          "key": "closing_of_agreement",
          "title": "Closing of Agreement",
          "sortOrder": 0,
          "canRaiseTicket": false,
          "id": "INTERNAL:closing_of_agreement",
          "status": "",
          "done": false,
          "remark": "",
          "startDate": "2026-11-16",
          "endDate": "2026-11-30",
          "targetDate": "2026-11-30"
        }
      ],
      "ldTransition": [
        {
          "phase": "LD_TRANSITION",
          "key": "ld_kickoff",
          "title": "L&D transition kick-off completed",
          "sortOrder": 0,
          "canRaiseTicket": false,
          "id": "LD_TRANSITION:ld_kickoff",
          "status": "",
          "done": false,
          "remark": "",
          "startDate": "2026-11-16",
          "endDate": "2026-11-30",
          "targetDate": "2026-11-30"
        },
        {
          "phase": "LD_TRANSITION",
          "key": "ld_training_plan",
          "title": "Site training plan shared with operations",
          "sortOrder": 1,
          "canRaiseTicket": false,
          "id": "LD_TRANSITION:ld_training_plan",
          "status": "",
          "done": false,
          "remark": "",
          "startDate": "2026-11-16",
          "endDate": "2026-11-30",
          "targetDate": "2026-11-30"
        },
        {
          "phase": "LD_TRANSITION",
          "key": "ld_stability_ready",
          "title": "Site ready for L&D stability check",
          "sortOrder": 2,
          "canRaiseTicket": false,
          "id": "LD_TRANSITION:ld_stability_ready",
          "status": "",
          "done": false,
          "remark": "",
          "startDate": "2026-11-16",
          "endDate": "2026-11-30",
          "targetDate": "2026-11-30"
        }
      ]
    },
    "zoneUsers": [
      {
        "id": "u1",
        "name": "kumar",
        "role": "LD_HEAD",
        "email": "kumar@gmail.com"
      }
    ],
    "canEdit": true,
    "canVerify": false,
    "canSubmit": true,
    "canManageAccess": true
  };

  group('TransitionDetailModel parser tests', () {
    test('parses full transition detail JSON correctly', () {
      final model = TransitionSiteDetailResponseModel.fromJson(sampleJson);

      expect(model.site.name, 'Space Intel');
      expect(model.site.code, 'SPACEI_0001');
      expect(model.site.clientName, 'Space Intel');
      expect(model.site.formattedAwardDate, '30 Oct 2026');
      expect(model.site.formattedStartDate, '31 Oct 2026');
      expect(model.site.formattedEndDate, '30 Nov 2026');

      expect(model.ldPreview.kickoff.isWithClientYes, true);
      expect(model.ldPreview.kickoff.isPreTransitionMeetingYes, true);
      expect(model.ldPreview.kickoff.formattedDate, '30 Oct 2026');
      expect(model.ldPreview.kickoff.participants.length, 3);

      expect(model.ldPreview.internal.length, 1);
      expect(model.ldPreview.internal.first.title, 'Closing of Agreement');
      expect(model.ldPreview.internal.first.formattedStartDate, '16 Nov 2026');
      expect(model.ldPreview.internal.first.formattedTargetDate, '30 Nov 2026');
      expect(model.ldPreview.internal.first.displayStatus, 'Pending');

      expect(model.ldPreview.ldTransition.length, 3);
      expect(model.ldPreview.ldTransition.first.title, 'L&D transition kick-off completed');
    });

    test('resolves participant IDs to user name and department from zoneUsers and users api', () {
      final user = ZoneUserModel(
        id: '9247021a-b3c0-4f9c-b3f3-c86f52fdd8e6',
        name: 'Aijth',
        role: 'FIELD_EXECUTIVE',
        email: 'aijth@example.com',
      );
      expect(user.department, 'Operations');
      expect(user.roleDisplay, 'Field Executive');

      final ldUser = ZoneUserModel(
        id: '5e89d90f-6fef-41bf-9c98-3f1df2fbf2ec',
        name: 'kumar',
        role: 'LD_HEAD',
        email: 'kumar@example.com',
      );
      expect(ldUser.department, 'L&D');
      expect(ldUser.roleDisplay, 'L&D Head');
    });
  });

  group('TransitionDetailBloc tests', () {
    test('loads transition detail successfully and sets default step to 2', () async {
      final model = TransitionSiteDetailResponseModel.fromJson(sampleJson);
      final ds = MockTransitionDetailRemoteDataSource(model);
      final bloc = TransitionDetailBloc(dataSource: ds);

      expect(bloc.state, isA<TransitionDetailInitial>());

      bloc.add(const LoadTransitionDetail(siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<TransitionDetailLoading>(),
          isA<TransitionDetailLoaded>().having(
            (s) => s.selectedStep,
            'selectedStep',
            2,
          ),
        ]),
      );

      bloc.add(const SelectTransitionStep(3));
      await expectLater(
        bloc.stream,
        emits(
          isA<TransitionDetailLoaded>().having((s) => s.selectedStep, 'selectedStep', 3),
        ),
      );
    });
  });

  group('TransitionSiteDetailPage UI widget tests', () {
    testWidgets('renders top nav, header card with dates, 4-step stepper, and step navigation',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      HiveStorage.mockUserRole = 'LD_HEAD';
      addTearDown(() => HiveStorage.mockUserRole = null);

      final model = TransitionSiteDetailResponseModel.fromJson(sampleJson);
      final ds = MockTransitionDetailRemoteDataSource(model);
      final bloc = TransitionDetailBloc(dataSource: ds);

      await tester.pumpWidget(
        MaterialApp(
          home: TransitionSiteDetailPage(
            siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e',
            bloc: bloc,
          ),
        ),
      );

      bloc.add(const LoadTransitionDetail(siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e'));
      await tester.pumpAndSettle();

      // Top back nav
      expect(find.text('All LIVE Sites'), findsOneWidget);

      // Header site info
      expect(find.text('Space Intel'), findsOneWidget);
      expect(find.text('L&D Transition'), findsOneWidget);

      // Contract date boxes
      expect(find.text('Contract Award Date'), findsOneWidget);
      expect(find.text('30 Oct 2026'), findsWidgets);
      expect(find.text('Contract Start Date'), findsOneWidget);
      expect(find.text('31 Oct 2026'), findsOneWidget);
      expect(find.text('Contract End Date'), findsOneWidget);
      expect(find.text('30 Nov 2026'), findsWidgets);

      // 4 steps in stepper
      expect(find.text('Site Creation'), findsOneWidget);
      expect(find.text('Internal Checklist'), findsWidgets);
      expect(find.text('L&D Transition Checklist'), findsWidgets);
      expect(find.text('Stability Verify'), findsOneWidget);

      // Step 2 contents: Client Kick-Off and Internal Checklist
      expect(find.text('Client Kick-Off'), findsOneWidget);
      expect(find.text('Sales + Ops + CRRM'), findsOneWidget);
      expect(find.text('Kick-Off With Client'), findsOneWidget);
      expect(find.text('Pre-Transition Meeting'), findsOneWidget);

      // Internal checklist item card view
      expect(find.text('Closing of Agreement'), findsOneWidget);
      expect(find.text('16 Nov 2026'), findsOneWidget);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Continue To L&D Transition Checklist'), findsOneWidget);

      // Scroll and Tap 'Continue To L&D Transition Checklist' to save and advance to Step 3
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
      await tester.ensureVisible(find.text('Continue To L&D Transition Checklist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue To L&D Transition Checklist'));
      await tester.pumpAndSettle();

      // Clear any floating SnackBar from step 2 save
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
      await tester.pumpAndSettle();

      // Now Step 3 contents should be visible
      expect(find.text('L&D Transition Checklist'), findsWidgets);
      expect(find.text('L&D transition kick-off completed'), findsOneWidget);
      expect(find.text('Work in Progress'), findsOneWidget);
      expect(find.text('Continue To Stability Verify'), findsOneWidget);

      // Advance to Step 4 by tapping Continue To Stability Verify
      await tester.ensureVisible(find.text('Continue To Stability Verify'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue To Stability Verify'));
      await tester.pumpAndSettle();

      // Clear any floating SnackBar from step 3 save
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
      await tester.pumpAndSettle();

      // Now Step 4 contents should be visible
      expect(find.text('Stability Check'), findsWidgets);
      expect(find.text('Finish Internal + L&D checklist, then use Stability Check to send this for L&D Head verify.'), findsOneWidget);

      // Tap 'Stability Check' when not all items completed shows alert
      final stabBtnFinder = find.widgetWithText(ElevatedButton, 'Stability Check');
      await tester.ensureVisible(stabBtnFinder);
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
      await tester.tap(stabBtnFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('All Internal Checklist items must be Completed before Stability Check.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
      await tester.pumpAndSettle();

      // Test Step 1 navigation
      bloc.add(const SelectTransitionStep(1));
      await tester.pumpAndSettle();
      expect(find.text('Site Creation Overview'), findsOneWidget);
      expect(find.text('Continue To Internal Checklist'), findsOneWidget);
      await tester.ensureVisible(find.text('Continue To Internal Checklist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue To Internal Checklist'));
      await tester.pumpAndSettle();
      expect(find.text('Client Kick-Off'), findsOneWidget);
    });

    testWidgets('resolves participant UUIDs to user name and department in kick-off participants',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      HiveStorage.mockUserRole = 'LD_HEAD';
      addTearDown(() => HiveStorage.mockUserRole = null);

      final customJson = Map<String, dynamic>.from(sampleJson);
      customJson['ldPreview'] = {
        ...sampleJson['ldPreview'] as Map<String, dynamic>,
        'kickoff': {
          ...(sampleJson['ldPreview'] as Map<String, dynamic>)['kickoff'] as Map<String, dynamic>,
          'participants': [
            '9247021a-b3c0-4f9c-b3f3-c86f52fdd8e6',
            '821ac904-0846-4f95-b842-214dd96d5cfc',
          ],
        },
      };
      customJson['zoneUsers'] = [
        {
          'id': '9247021a-b3c0-4f9c-b3f3-c86f52fdd8e6',
          'name': 'Aijth',
          'role': 'FIELD_EXECUTIVE',
          'email': 'aijth.ops@import.casagrandepropcare.com',
        },
        {
          'id': '821ac904-0846-4f95-b842-214dd96d5cfc',
          'name': 'Badri',
          'role': 'ZONAL_HEAD',
          'email': 'badri@casagrandepropcare.com',
        },
      ];

      final model = TransitionSiteDetailResponseModel.fromJson(customJson);
      final ds = MockTransitionDetailRemoteDataSource(model);
      final bloc = TransitionDetailBloc(dataSource: ds);

      await tester.pumpWidget(
        MaterialApp(
          home: TransitionSiteDetailPage(
            siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e',
            bloc: bloc,
          ),
        ),
      );

      bloc.add(const LoadTransitionDetail(siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e'));
      await tester.pumpAndSettle();

      // Should display participant names and departments instead of raw UUIDs
      expect(find.textContaining('Aijth'), findsOneWidget);
      expect(find.textContaining('Badri'), findsOneWidget);
      expect(find.textContaining('9247021a-b3c0-4f9c-b3f3-c86f52fdd8e6'), findsNothing);
      expect(find.textContaining('821ac904-0846-4f95-b842-214dd96d5cfc'), findsNothing);
    });

    testWidgets('Step 4 Stability Check button is disabled for CRRM / Super Admin', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      HiveStorage.mockUserRole = 'CRRM';
      addTearDown(() => HiveStorage.mockUserRole = null);

      final model = TransitionSiteDetailResponseModel.fromJson(sampleJson);
      final ds = MockTransitionDetailRemoteDataSource(model);
      final bloc = TransitionDetailBloc(dataSource: ds);

      await tester.pumpWidget(
        MaterialApp(
          home: TransitionSiteDetailPage(
            siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e',
            bloc: bloc,
          ),
        ),
      );

      bloc.add(const LoadTransitionDetail(siteId: '93130acb-01ba-4883-aef5-baf9e6d7f85e'));
      await tester.pumpAndSettle();

      // Navigate to Step 4
      bloc.add(const SelectTransitionStep(4));
      await tester.pumpAndSettle();

      // Verify Stability Check button is present but disabled
      final btnFinder = find.widgetWithText(ElevatedButton, 'Stability Check');
      expect(btnFinder, findsOneWidget);
      final btn = tester.widget<ElevatedButton>(btnFinder);
      expect(btn.onPressed, isNull);
      expect(find.text('Admin does not have access to Stability Check.'), findsOneWidget);
    });

    testWidgets('L&D Pending opens Save / Raise Ticket flow on Transition checklist',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      HiveStorage.mockUserRole = 'LD_HEAD';
      addTearDown(() => HiveStorage.mockUserRole = null);

      final json = Map<String, dynamic>.from(sampleJson);
      json['ldPreview'] = {
        ...Map<String, dynamic>.from(sampleJson['ldPreview'] as Map),
        'ldTransition': [
          {
            'phase': 'LD_TRANSITION',
            'key': 'bgv_pcc_completed_where_applicable',
            'title': 'BGV / PCC completed where applicable',
            'sortOrder': 28,
            'canRaiseTicket': true,
            'id': 'LD_TRANSITION:bgv_pcc_completed_where_applicable',
            'status': '',
            'done': false,
            'remark': '',
            'startDate': null,
            'endDate': null,
          },
        ],
      };

      final model = TransitionSiteDetailResponseModel.fromJson(json);
      final ds = MockTransitionDetailRemoteDataSource(model);
      final bloc = TransitionDetailBloc(dataSource: ds);

      await tester.pumpWidget(
        MaterialApp(
          home: TransitionSiteDetailPage(
            siteId: '67882495-a606-4840-a784-a4d618f3b3f8',
            bloc: bloc,
          ),
        ),
      );
      bloc.add(const LoadTransitionDetail(
        siteId: '67882495-a606-4840-a784-a4d618f3b3f8',
      ));
      await tester.pumpAndSettle();

      bloc.add(const SelectTransitionStep(3));
      await tester.pumpAndSettle();

      expect(find.text('BGV / PCC completed where applicable'), findsOneWidget);
      expect(find.text('Observation / Action'), findsNothing);

      await tester.tap(find.text('Pending'));
      await tester.pumpAndSettle();

      expect(find.text('Observation / Action'), findsOneWidget);
      expect(find.text('Raise Ticket'), findsOneWidget);
      expect(find.text('Pending issue *'), findsNothing);

      await tester.tap(find.text('Select Department'));
      await tester.pumpAndSettle();
      expect(find.text('Select Department'), findsWidgets);

      final searchField = find.widgetWithText(TextField, 'Search name or role...');
      await tester.enterText(searchField, 'Operations');
      await tester.pumpAndSettle();
      expect(find.text('No departments match'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Operations'), findsNothing);

      await tester.enterText(searchField, 'Payroll');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Payroll'), findsOneWidget);
    });

    testWidgets('raised Transition ticket from GET shows PropCare ticket card',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      HiveStorage.mockUserRole = 'LD_HEAD';
      addTearDown(() => HiveStorage.mockUserRole = null);

      final json = Map<String, dynamic>.from(sampleJson);
      json['ldPreview'] = {
        ...Map<String, dynamic>.from(sampleJson['ldPreview'] as Map),
        'ldTransition': [
          {
            'phase': 'LD_TRANSITION',
            'key': 'bgv_pcc_completed_where_applicable',
            'title': 'BGV / PCC completed where applicable',
            'sortOrder': 28,
            'canRaiseTicket': true,
            'id': 'LD_TRANSITION:bgv_pcc_completed_where_applicable',
            'status': 'PENDING',
            'done': false,
            'issue': '123456',
            'department': 'CRRM & Commercials',
            'raiseTicket': true,
            'ticketRaisedAt': '2026-12-19T06:29:40.987Z',
            'ticketStatus': 'COMPANY NOT FOUND',
            'ticketApiStatus': 'OPEN',
            'ticketId': 'fc5a85a8-3969-44fd-96c6-82ac7c9d0942',
            'ticketReason': 'Company not found',
            'momTicketId': '137141e6-3d91-44ce-bea0-68d24b82ec0a',
            'internalSaved': false,
            'ticketTargetDate': '2026-12-19',
          },
        ],
      };

      final model = TransitionSiteDetailResponseModel.fromJson(json);
      expect(model.ldPreview.ldTransition.first.hasTransitionTicket, isTrue);
      expect(model.ldPreview.ldTransition.first.ticketStatus, 'COMPANY NOT FOUND');

      final ds = MockTransitionDetailRemoteDataSource(model);
      final bloc = TransitionDetailBloc(dataSource: ds);

      await tester.pumpWidget(
        MaterialApp(
          home: TransitionSiteDetailPage(
            siteId: '67882495-a606-4840-a784-a4d618f3b3f8',
            bloc: bloc,
          ),
        ),
      );
      bloc.add(const LoadTransitionDetail(
        siteId: '67882495-a606-4840-a784-a4d618f3b3f8',
      ));
      await tester.pumpAndSettle();
      bloc.add(const SelectTransitionStep(3));
      await tester.pumpAndSettle();

      expect(find.text('123456'), findsOneWidget);
      expect(find.text('CRRM & Commercials'), findsOneWidget);
      expect(find.text('COMPANY NOT FOUND'), findsOneWidget);
      expect(find.text('Company not found'), findsOneWidget);
      expect(find.text('Open'), findsWidgets);
      expect(find.text('Raise Ticket'), findsNothing);
    });
  });
}
