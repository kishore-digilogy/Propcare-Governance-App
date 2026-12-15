import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/core/widgets/custom_dropdown_button2.dart';
import 'package:propcare_governance/features/activities/data/services/activity_upload_service.dart';
import 'package:propcare_governance/features/training/data/datasources/site_observation_remote_datasource.dart';
import 'package:propcare_governance/features/training/data/models/site_observation_model.dart';
import 'package:propcare_governance/features/training/data/services/voice_input_service.dart';
import 'package:propcare_governance/features/training/presentation/pages/training_observation_detail_page.dart';
import 'package:propcare_governance/features/training/presentation/pages/training_observation_form_page.dart';
import 'package:propcare_governance/features/training/presentation/pages/training_observation_page.dart';

class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;
  Map<String, dynamic> Function(RequestOptions)? responseBuilder;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    final body = responseBuilder?.call(options) ?? {'ok': true};
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeVoiceService implements VoiceInputService {
  bool _listening = false;
  final String simulatedSpeech;

  _FakeVoiceService({this.simulatedSpeech = 'Water leakage near lobby entrance'});

  @override
  bool get isListening => _listening;

  @override
  Future<bool> startListening({
    required ValueChanged<String> onResult,
    ValueChanged<String>? onError,
    VoidCallback? onDone,
  }) async {
    _listening = true;
    onResult(simulatedSpeech);
    _listening = false;
    onDone?.call();
    return true;
  }

  @override
  Future<void> stopListening() async {
    _listening = false;
  }
}

class _FakeSiteObservationDataSource
    implements SiteObservationRemoteDataSource {
  List<SiteObservationReportModel> reports;
  Map<String, dynamic>? lastCreatedPayload;
  Map<String, dynamic>? lastUpdatedPayload;
  String? lastUpdatedReportId;
  ({String reportId, String itemId, String status})? lastStatusPatch;
  String? lastDeletedReportId;

  _FakeSiteObservationDataSource([List<SiteObservationReportModel>? initial])
      : reports = initial ??
            [
              const SiteObservationReportModel(
                id: 'rep-1',
                inspectorName: 'Ganga Ganesh',
                siteId: 'site-apple',
                siteName: 'Apple',
                zoneId: 'zone-tn',
                zoneName: 'TamilNadu',
                clusterId: 'cluster-omr',
                clusterName: 'OMR',
                createdById: 'user-1',
                createdAt: '2026-12-11T05:14:52.467Z',
                updatedAt: '2026-12-11T05:14:52.467Z',
                items: [
                  SiteObservationItemModel(
                    id: 'item-1',
                    area: 'Ground Floor',
                    location: 'Reception',
                    observation: 'Loose cable near entrance',
                    category: 'Safety',
                    severity: 'Medium',
                    responsible: 'Facilities Team',
                    status: 'Open',
                  ),
                ],
              ),
            ];

  @override
  Future<List<SiteObservationReportModel>> getReports() async =>
      List<SiteObservationReportModel>.from(reports);

  @override
  Future<SiteObservationReportModel> createReport(
    Map<String, dynamic> payload,
  ) async {
    lastCreatedPayload = payload;
    final created = SiteObservationReportModel.fromJson({
      ...payload,
      'id': 'rep-new',
      'createdAt': '2026-12-12T06:00:00.000Z',
      'updatedAt': '2026-12-12T06:00:00.000Z',
    });
    reports = [created, ...reports];
    return created;
  }

  @override
  Future<SiteObservationReportModel> updateReport(
    String reportId,
    Map<String, dynamic> payload,
  ) async {
    lastUpdatedReportId = reportId;
    lastUpdatedPayload = payload;
    final updated = SiteObservationReportModel.fromJson({
      ...payload,
      'id': reportId,
      'updatedAt': '2026-12-12T06:30:00.000Z',
    });
    reports = reports.map((r) => r.id == reportId ? updated : r).toList();
    return updated;
  }

  @override
  Future<void> updateItemStatus({
    required String reportId,
    required String itemId,
    required String status,
  }) async {
    lastStatusPatch = (reportId: reportId, itemId: itemId, status: status);
    reports = reports.map((r) {
      if (r.id != reportId) return r;
      return r.copyWith(
        items: r.items
            .map((i) => i.id == itemId ? i.copyWith(status: status) : i)
            .toList(),
      );
    }).toList();
  }

  @override
  Future<void> deleteReport(String reportId) async {
    lastDeletedReportId = reportId;
    reports = reports.where((r) => r.id != reportId).toList();
  }

  @override
  Future<String> uploadPhotoUrl({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) async {
    return 'https://stagegovernance.digilogy.dev/api/uploads/mock-photo-1?view=1';
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('SiteObservationRemoteDataSourceImpl & uploadPhotoUrl', () {
    test('GET, POST, PUT, PATCH, DELETE hit exact routes and payloads',
        () async {
      final adapter = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'))
        ..httpClientAdapter = adapter;
      final ds = SiteObservationRemoteDataSourceImpl(dio: dio);

      // GET
      adapter.responseBuilder = (_) => {
            'reports': [
              {
                'id': 'rep-1',
                'inspectorName': 'Ganga Ganesh',
                'siteId': 'site-apple',
                'siteName': 'Apple',
                'zoneId': 'zone-tn',
                'zoneName': 'TamilNadu',
                'clusterId': 'cluster-omr',
                'clusterName': 'OMR',
                'items': [
                  {
                    'id': 'item-1',
                    'observation': 'Test finding',
                    'category': 'Safety',
                    'severity': 'Medium',
                    'status': 'Open',
                  }
                ],
              }
            ],
          };
      final list = await ds.getReports();
      expect(adapter.lastRequest?.method, 'GET');
      expect(adapter.lastRequest?.path, '/site-observations');
      expect(list.length, 1);
      expect(list.first.overallStatus, 'Open');

      // PATCH item status
      adapter.responseBuilder = (_) => {'status': 'Pending'};
      await ds.updateItemStatus(
        reportId: 'rep-1',
        itemId: 'item-1',
        status: 'Pending',
      );
      expect(adapter.lastRequest?.method, 'PATCH');
      expect(adapter.lastRequest?.path, '/site-observations/rep-1/items/item-1');
      expect(adapter.lastRequest?.data, {'status': 'Pending'});

      // PUT update report
      adapter.responseBuilder = (_) => {
            'id': 'rep-1',
            'inspectorName': 'Ganga Ganesh',
            'siteName': 'Apple',
            'items': [],
          };
      await ds.updateReport('rep-1', {'inspectorName': 'Ganga Ganesh'});
      expect(adapter.lastRequest?.method, 'PUT');
      expect(adapter.lastRequest?.path, '/site-observations/rep-1');

      // POST create report with empty optional fields & verify extended timeout
      adapter.responseBuilder = (_) => {'ok': true, 'id': 'rep-minimal'};
      final createdMinimal = await ds.createReport({
        'inspectorName': 'Ganga Ganesh',
        'siteId': 'site-apple',
        'siteName': 'Apple',
        'zoneId': 'zone-tn',
        'zoneName': 'TamilNadu',
        'clusterId': 'cluster-omr',
        'clusterName': 'OMR',
        'items': [
          {
            'id': 'item-empty',
            'observation': '123456789',
            'category': 'Safety',
            'severity': 'Medium',
            'status': 'Open',
            'beforePhoto': null,
            'afterPhoto': null,
          }
        ],
      });
      expect(adapter.lastRequest?.method, 'POST');
      expect(adapter.lastRequest?.path, '/site-observations');
      expect(adapter.lastRequest?.receiveTimeout, const Duration(seconds: 90));
      expect(adapter.lastRequest?.sendTimeout, const Duration(seconds: 60));
      final minItem = (adapter.lastRequest?.data['items'] as List).first as Map;
      expect(minItem['area'], '');
      expect(minItem['location'], '');
      expect(minItem['responsible'], '');
      expect(minItem['remarks'], '');
      expect(minItem['beforePhoto'], isNull);
      expect(minItem['afterPhoto'], isNull);
      expect(createdMinimal.id, 'rep-minimal');
      expect(createdMinimal.items.first.observation, '123456789');

      // POST create report with all optional fields populated
      await ds.createReport({
        'inspectorName': 'Ganga Ganesh',
        'siteId': 'site-apple',
        'siteName': 'Apple',
        'zoneId': 'zone-tn',
        'zoneName': 'TamilNadu',
        'clusterId': 'cluster-omr',
        'clusterName': 'OMR',
        'items': [
          {
            'id': 'item-full',
            'area': '12345',
            'location': '345678',
            'observation': '34567',
            'category': 'Safety',
            'severity': 'Medium',
            'responsible': 'e34567',
            'status': 'Open',
            'beforePhoto': null,
            'afterPhoto': null,
            'remarks': '456789',
          }
        ],
      });
      final fullItem = (adapter.lastRequest?.data['items'] as List).first as Map;
      expect(fullItem['area'], '12345');
      expect(fullItem['location'], '345678');
      expect(fullItem['observation'], '34567');
      expect(fullItem['responsible'], 'e34567');
      expect(fullItem['remarks'], '456789');

      // DELETE report
      adapter.responseBuilder = (_) => {'ok': true};
      await ds.deleteReport('rep-1');
      expect(adapter.lastRequest?.method, 'DELETE');
      expect(adapter.lastRequest?.path, '/site-observations/rep-1');
    });

    test('SiteObservationItemModel parses {id} photos and payload sends {id}', () {
      final item = SiteObservationItemModel.fromJson({
        'id': 'item-1',
        'observation': 'Leak',
        'category': 'Safety',
        'severity': 'Medium',
        'status': 'Open',
        'beforePhoto': {'id': '4d15d3d3-f49b-4f32-86ff-6b95c2ad6ecb'},
        'afterPhoto': {'id': '397a9afb-1313-475b-ba7e-d4d9d100bf16'},
      });
      expect(
        item.beforePhoto,
        '/uploads/4d15d3d3-f49b-4f32-86ff-6b95c2ad6ecb?view=1',
      );
      expect(
        item.afterPhoto,
        '/uploads/397a9afb-1313-475b-ba7e-d4d9d100bf16?view=1',
      );

      final withUrl = item.copyWith(
        beforePhoto: () =>
            'https://cdn.example/uploads/aaa-bbb-ccc?view=1',
        afterPhoto: () => null,
      );
      final payload = withUrl.toPayloadJson();
      expect(payload['beforePhoto'], {'id': 'aaa-bbb-ccc'});
      expect(payload['afterPhoto'], isNull);
    });

    test('ActivityUploadService.uploadPhotoUrl returns server URL or fallback upload URL',
        () async {
      final adapter = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'))
        ..httpClientAdapter = adapter;
      final uploadService = ActivityUploadService(dio: dio);

      adapter.responseBuilder = (_) => {
            'upload': {
              'id': 'up-123',
              'url': 'https://cdn.digilogy.dev/obs/up-123.jpg',
            },
          };
      final directUrl = await uploadService.uploadPhotoUrl(
        fileName: 'before.jpg',
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      expect(directUrl, 'https://cdn.digilogy.dev/obs/up-123.jpg');

      adapter.responseBuilder = (_) => {
            'upload': {'id': 'up-456'},
          };
      final derivedUrl = await uploadService.uploadPhotoUrl(
        fileName: 'after.jpg',
        bytes: Uint8List.fromList([4, 5, 6]),
      );
      expect(
        derivedUrl,
        'https://stagegovernance.digilogy.dev/api/uploads/up-456?view=1',
      );
    });
  });

  group('Site Observation UI Widget Tests', () {
    setUp(() {
      MetaService.instance.setMockMeta(
        const MetaDataModel(
          units: [
            MetaUnitModel(
              id: 'zone-tn',
              name: 'TamilNadu',
              code: 'TN',
              kind: 'ZONE',
            ),
            MetaUnitModel(
              id: 'cluster-omr',
              name: 'OMR',
              code: 'OMR',
              kind: 'CLUSTER',
              parentId: 'zone-tn',
              zoneId: 'zone-tn',
            ),
          ],
          sites: [
            MetaSiteModel(
              id: 'site-apple',
              name: 'Apple',
              zoneId: 'zone-tn',
              zoneName: 'TamilNadu',
              clusterId: 'cluster-omr',
              clusterName: 'OMR',
            ),
          ],
        ),
      );
    });

    testWidgets(
      'List -> Detail status PATCH -> Export CSV -> Delete report flow on 390x844 mobile',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ds = _FakeSiteObservationDataSource();

        await tester.pumpWidget(
          MaterialApp(
            home: TrainingObservationPage(
              dataSource: ds,
              voiceInputService: _FakeVoiceService(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Site Observation Report'), findsOneWidget);
        expect(find.text('Add Report'), findsOneWidget);
        expect(find.text('Apple'), findsOneWidget);
        expect(find.text('Open'), findsWidgets);

        // Open Detail via Eye icon
        await tester.tap(find.byIcon(Icons.visibility_outlined).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('OBSERVATION 1'), findsOneWidget);
        expect(find.text('Loose cable near entrance'), findsOneWidget);
        expect(find.text('No Before Photo'), findsOneWidget);
        expect(find.text('No After Photo'), findsOneWidget);
        // Header still has Export / Edit / Delete, while card removes redundant item Edit/Delete icons.
        expect(find.text('Export'), findsOneWidget);
        expect(find.text('Edit'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TrainingObservationDetailPage),
            matching: find.byIcon(Icons.edit_outlined),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(TrainingObservationDetailPage),
            matching: find.byIcon(Icons.delete_outline_rounded),
          ),
          findsOneWidget,
        );

        // Change item status from Open to Pending
        await tester.tap(
          find.descendant(
            of: find.byType(CustomDropdownButton2<String>),
            matching: find.text('Open'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Pending').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(ds.lastStatusPatch?.reportId, 'rep-1');
        expect(ds.lastStatusPatch?.itemId, 'item-1');
        expect(ds.lastStatusPatch?.status, 'Pending');

        // Tap Export -> CSV Preview dialog opens
        await tester.tap(find.text('Export'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Apple Observation Report'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.close_rounded).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Return to list and test Delete report
        await tester.tap(find.text('All reports'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Delete').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(ds.lastDeletedReportId, 'rep-1');
        expect(find.text('No Observation Reports'), findsOneWidget);
      },
    );

    testWidgets(
      'New Observation Report uses Voice Input speech-to-text, cascades Zone/Cluster, and POSTs',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ds = _FakeSiteObservationDataSource([]);
        final voice = _FakeVoiceService(
          simulatedSpeech: 'Broken handrail on staircase',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: TrainingObservationFormPage(
              dataSource: ds,
              voiceInputService: voice,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('New Observation Report'), findsOneWidget);

        // Fill Inspector Name
        await tester.enterText(
          find.widgetWithText(TextField, 'Enter inspector name'),
          'Ganga Ganesh',
        );

        // Pick Site -> Apple (auto-fills TamilNadu / OMR)
        await tester.tap(find.text('Select Site'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Apple').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('TamilNadu'), findsOneWidget);
        expect(find.text('OMR'), findsOneWidget);

        // Scroll to Start Voice Input and tap it
        await tester.scrollUntilVisible(
          find.text('Start Voice Input'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Start Voice Input'));
        await tester.pump();
        await tester.tap(find.text('Start Voice Input'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Broken handrail on staircase'), findsOneWidget);

        // Scroll to Submit Observation and tap it
        await tester.scrollUntilVisible(
          find.text('Submit Observation'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Submit Observation'));
        await tester.pump();
        await tester.tap(find.text('Submit Observation'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(ds.lastCreatedPayload?['inspectorName'], 'Ganga Ganesh');
        expect(ds.lastCreatedPayload?['siteId'], 'site-apple');
        expect(ds.lastCreatedPayload?['zoneName'], 'TamilNadu');
        expect(ds.lastCreatedPayload?['clusterName'], 'OMR');
        final items = ds.lastCreatedPayload?['items'] as List;
        expect(items.length, 1);
        expect(items.first['observation'], 'Broken handrail on staircase');
        expect(items.first['category'], 'Safety');
        expect(items.first['severity'], 'Medium');
        expect(items.first.containsKey('beforePhoto'), isTrue);
        expect(items.first['beforePhoto'], isNull);
        expect(items.first.containsKey('afterPhoto'), isTrue);
        expect(items.first['afterPhoto'], isNull);
      },
    );
  });
}
