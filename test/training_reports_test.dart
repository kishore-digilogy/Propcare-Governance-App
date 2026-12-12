import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/features/training/data/datasources/training_report_remote_datasource.dart';
import 'package:propcare_governance/features/training/data/models/training_report_model.dart';
import 'package:propcare_governance/features/training/data/services/pdf_download_service.dart';
import 'package:propcare_governance/features/training/data/services/training_report_pdf_generator.dart';
import 'package:propcare_governance/features/training/data/services/voice_input_service.dart';
import 'package:propcare_governance/features/training/presentation/pages/training_report_form_page.dart';
import 'package:propcare_governance/features/training/presentation/pages/training_reports_page.dart';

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
  final String textToEmit;

  _FakeVoiceService({this.textToEmit = 'Fire Extinguisher Drill'});

  @override
  bool get isListening => _listening;

  @override
  Future<bool> startListening({
    required ValueChanged<String> onResult,
    ValueChanged<String>? onError,
    VoidCallback? onDone,
  }) async {
    _listening = true;
    onResult(textToEmit);
    _listening = false;
    onDone?.call();
    return true;
  }

  @override
  Future<void> stopListening() async {
    _listening = false;
  }
}

class _FakePdfDownloadService implements PdfDownloadService {
  String? savedFileName;
  Uint8List? savedBytes;
  String? openedFilePath;

  @override
  Future<DownloadedPdfResult> saveAndNotifyPdf({
    required String fileName,
    required Uint8List bytes,
  }) async {
    savedFileName = fileName;
    savedBytes = bytes;
    return DownloadedPdfResult(
      fileName: fileName,
      filePath: '/tmp/$fileName',
      contentUri: 'content://mock/downloads/$fileName',
    );
  }

  @override
  Future<void> openPdf({
    required String filePath,
    String? contentUri,
  }) async {
    openedFilePath = filePath;
  }
}

class _FakeTrainingReportDataSource implements TrainingReportRemoteDataSource {
  List<TrainingReportModel> reports;
  Map<String, dynamic>? lastCreatedPayload;
  Map<String, dynamic>? lastUpdatedPayload;
  String? lastUpdatedId;
  String? lastDeletedId;
  String? lastUploadedFileName;

  _FakeTrainingReportDataSource([List<TrainingReportModel>? initial])
      : reports = initial ?? [];

  @override
  Future<List<TrainingReportModel>> getReports() async =>
      List<TrainingReportModel>.from(reports);

  @override
  Future<TrainingReportModel> createReport(
    Map<String, dynamic> payload,
  ) async {
    lastCreatedPayload = payload;
    final created = TrainingReportModel.fromJson({
      ...payload,
      'id': 'tr-${reports.length + 1}',
    });
    reports = [created, ...reports];
    return created;
  }

  @override
  Future<TrainingReportModel> updateReport(
    String reportId,
    Map<String, dynamic> payload,
  ) async {
    lastUpdatedId = reportId;
    lastUpdatedPayload = payload;
    final updated = TrainingReportModel.fromJson({
      ...payload,
      'id': reportId,
    });
    reports = reports.map((r) => r.id == reportId ? updated : r).toList();
    return updated;
  }

  @override
  Future<void> deleteReport(String reportId) async {
    lastDeletedId = reportId;
    reports = reports.where((r) => r.id != reportId).toList();
  }

  @override
  Future<String> uploadPhotoUrl({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) async {
    lastUploadedFileName = fileName;
    return 'https://stagegovernance.digilogy.dev/api/uploads/tr-mock-1?view=1';
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('TrainingReportRemoteDataSourceImpl', () {
    test('GET, POST, PUT, DELETE hit /training-reports with timeouts',
        () async {
      final adapter = _RecordingAdapter();
      final dio = Dio(
        BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'),
      )..httpClientAdapter = adapter;
      final ds = TrainingReportRemoteDataSourceImpl(dio: dio);

      adapter.responseBuilder = (_) => {
            'reports': [
              {
                'id': '3229bd4a-de86-43e8-8f7e-758f5b1d1fba',
                'siteId': 'site-apple',
                'siteName': 'Apple',
                'zoneId': 'zone-tn',
                'zoneName': 'TamilNadu',
                'clusterId': 'cluster-omr',
                'clusterName': 'OMR',
                'trainingDate': '2026-12-12',
                'trainerName': 'Ganga Ganesh',
                'designation': 'Manager L&D / Trainer',
                'remarks': '',
                'objective': 'To strengthen team capability on 123456 and 23.',
                'approvedHc': 14,
                'coveredHc': 4,
                'sessions': [
                  {
                    'id': 's1',
                    'type': 'Classroom',
                    'photos': [
                      {'id': '9b80b7d9-9621-4587-a317-dc6e36da4b2d'}
                    ],
                    'topics': ['123456', '23'],
                    'attendance': [
                      {'id': 'b7b55adb-50a4-4891-9315-6faff75c5bbd'}
                    ],
                    'attendedHc': 4,
                    'availableHc': 14,
                    'durationMins': 11,
                  }
                ],
                'updatedAt': '2026-12-12T06:34:04.668Z',
              }
            ],
          };

      final list = await ds.getReports();
      expect(adapter.lastRequest?.method, 'GET');
      expect(adapter.lastRequest?.path, '/training-reports');
      expect(list.length, 1);
      expect(list.first.overallApprovedHc, 14);
      expect(list.first.overallHcCoverage, 4);
      expect(list.first.overallPendingHc, 10);
      expect(list.first.overallCoveragePercent, 29);
      expect(list.first.objective, 'To strengthen team capability on 123456 and 23.');
      expect(list.first.sessions.first.trainingType, 'Classroom');
      expect(list.first.sessions.first.durationMinutes, 11);
      expect(
        list.first.sessions.first.trainingPhotos,
        ['/uploads/9b80b7d9-9621-4587-a317-dc6e36da4b2d?view=1'],
      );
      expect(
        list.first.sessions.first.attendanceSheets,
        ['/uploads/b7b55adb-50a4-4891-9315-6faff75c5bbd?view=1'],
      );
      expect(list.first.sessions.first.pendingHc, 10);
      expect(list.first.sessions.first.coveragePercent, 29);
      expect(list.first.sessionTopicPercent(list.first.sessions.first), 100);
      final sent = list.first.toPayloadJson();
      expect(sent['approvedHc'], 14);
      expect(sent['coveredHc'], 4);
      expect((sent['sessions'] as List).first['type'], 'Classroom');
      expect((sent['sessions'] as List).first['durationMins'], 11);
      expect(
        ((sent['sessions'] as List).first['photos'] as List).first,
        {'id': '9b80b7d9-9621-4587-a317-dc6e36da4b2d'},
      );
      expect(
        ((sent['sessions'] as List).first['attendance'] as List).first,
        {'id': 'b7b55adb-50a4-4891-9315-6faff75c5bbd'},
      );

      // POST
      adapter.responseBuilder = (_) => {'id': 'tr-2', 'siteName': 'Apple'};
      final created = await ds.createReport({
        'siteId': 'site-apple',
        'siteName': 'Apple',
        'trainerName': 'Ganga Ganesh',
      });
      expect(adapter.lastRequest?.method, 'POST');
      expect(adapter.lastRequest?.path, '/training-reports');
      expect(adapter.lastRequest?.sendTimeout, const Duration(seconds: 25));
      expect(adapter.lastRequest?.receiveTimeout, const Duration(seconds: 45));
      expect(
        adapter.lastRequest?.extra['retried_fallback'],
        isTrue,
      );
      expect(created.id, 'tr-2');

      // PUT
      await ds.updateReport('tr-2', {'siteName': 'Apple Updated'});
      expect(adapter.lastRequest?.method, 'PUT');
      expect(adapter.lastRequest?.path, '/training-reports/tr-2');

      // DELETE
      await ds.deleteReport('tr-2');
      expect(adapter.lastRequest?.method, 'DELETE');
      expect(adapter.lastRequest?.path, '/training-reports/tr-2');
    });
  });

  group('TrainingReportPdfGenerator', () {
    test('generates valid multi-page PDF bytes matching slide structure', () {
      const report = TrainingReportModel(
        id: 'tr-1',
        siteId: 'site-apple',
        siteName: 'Apple',
        zoneName: 'TamilNadu',
        clusterName: 'OMR',
        trainingDate: '2026-12-12',
        trainerName: 'Ganga Ganesh',
        designation: 'Manager L&D / Trainer',
        remarks: 'Site safety induction and OJT evaluation',
        overallApprovedHc: 10,
        overallHcCoverage: 3,
        sessions: [
          TrainingSessionModel(
            id: 's1',
            trainingType: 'OJT',
            durationMinutes: 50,
            availableHc: 7,
            attendedHc: 3,
            topics: ['Testing', 'Testing 2', 'Testing 3'],
          ),
          TrainingSessionModel(
            id: 's2',
            trainingType: 'Classroom',
            durationMinutes: 40,
            availableHc: 3,
            attendedHc: 2,
            topics: ['Safety Drill'],
          ),
        ],
      );

      final titles = TrainingReportPdfGenerator.buildSlideTitles(report);
      expect(titles.length, 10); // 6 + 2 * 2 sessions
      expect(titles[0], 'Training Report');
      expect(titles[3], 'Session 1 - Overview');
      expect(titles[4], 'Session 1 - Training Summary');
      expect(report.sessionTopicPercent(report.sessions[0]), 75);
      expect(report.sessionTopicPercent(report.sessions[1]), 25);

      const overAchieved = TrainingReportModel(
        id: 'tr-over',
        overallApprovedHc: 5,
        overallHcCoverage: 10,
        sessions: [
          TrainingSessionModel(
            id: 's-over',
            availableHc: 5,
            attendedHc: 10,
          ),
        ],
      );
      expect(overAchieved.overallCoveragePercent, 200);
      expect(overAchieved.sessions.first.coveragePercent, 200);

      final bytes = TrainingReportPdfGenerator.generatePdfBytes(report);
      final pdfText = latin1.decode(bytes);
      expect(pdfText.startsWith('%PDF-1.4'), isTrue);
      expect(pdfText.contains('/Count 10'), isTrue);
      expect(pdfText.contains('xref'), isTrue);
      expect(pdfText.trimRight().endsWith('%%EOF'), isTrue);
      expect(pdfText.contains('Apple'), isTrue);
      expect(pdfText.contains('Session Topic Percentage: 75%'), isTrue);
    });
  });

  group('Training Report Generator UI Widget Tests', () {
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
      'Create training report with HC metrics, voice topic, slide preview, PDF download, and Save on 390x844',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeDs = _FakeTrainingReportDataSource();
        final fakeVoice = _FakeVoiceService(textToEmit: 'Speak Fire Drill');
        final fakePdf = _FakePdfDownloadService();

        await tester.pumpWidget(
          MaterialApp(
            home: TrainingReportsPage(
              dataSource: fakeDs,
              voiceInputService: fakeVoice,
              pdfDownloadService: fakePdf,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Training Report Generator'), findsOneWidget);
        expect(find.text('No Training Reports'), findsOneWidget);
        expect(find.text('Sites Covered'), findsOneWidget);

        // Open form
        await tester.tap(find.text('Add Report').first);
        await tester.pumpAndSettle();

        expect(find.text('New Training Report'), findsOneWidget);
        expect(find.text('1. Report Details'), findsOneWidget);

        // Select Site -> auto-fills TamilNadu & OMR
        await tester.tap(find.text('Select Site'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apple').last);
        await tester.pumpAndSettle();
        expect(find.text('TamilNadu'), findsWidgets);
        expect(find.text('OMR'), findsWidgets);

        // Enter Trainer Name if empty (HiveStorage.userName is null in unit tests)
        final trainerFinder = find.widgetWithText(TextField, 'Enter trainer name');
        await tester.enterText(trainerFinder, 'Ganga Ganesh');
        await tester.pump();

        // Scroll to Session HC fields & set Available = 7, Attended = 3
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('session_0_duration')),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('session_0_duration')),
          '50',
        );
        await tester.enterText(
          find.byKey(const ValueKey('session_0_available')),
          '7',
        );
        await tester.enterText(
          find.byKey(const ValueKey('session_0_attended')),
          '3',
        );
        await tester.pump();

        // Scroll to Topics & use Speak button + Add Topic
        await tester.scrollUntilVisible(
          find.text('Training Topics *'),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('topic_0_0')),
          'Testing 1',
        );
        await tester.tap(find.text('Add Topic'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('speak_0_1')));
        await tester.pump();
        expect(find.text('Speak Fire Drill'), findsOneWidget);

        // Session live metrics -> Pending HC 4, Coverage 43%, Topics 2
        expect(find.text('4'), findsWidgets);
        expect(find.text('43%'), findsOneWidget);

        // Section 3: Overall Approved HC = 10, Overall HC Coverage = 3
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('overall_approved_hc')),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('overall_approved_hc')),
          '10abc😀',
        );
        await tester.enterText(
          find.byKey(const ValueKey('overall_hc_coverage')),
          '03',
        );
        await tester.pump();

        expect(find.text('10'), findsWidgets);
        expect(find.text('7'), findsWidgets); // Pending HC · AUTO
        expect(find.text('30%'), findsOneWidget); // Percentage · AUTO
        expect(
          find.textContaining('2 Topic(S)'),
          findsWidgets,
        );

        // Section 4: Navigate slides
        await tester.scrollUntilVisible(
          find.text('4. Report Structure Preview'),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(find.text('Slide 1 Of 8'), findsOneWidget);

        // Tap Next > to move to Slide 2 (INDEX), then select Slide 5 (Session 1 - Training Summary)
        await tester.tap(find.text('Next >'));
        await tester.pump();
        expect(find.text('Slide 2 Of 8'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('slide_nav_4')),
          120,
          scrollable: scrollable,
        );
        await tester.tap(find.byKey(const ValueKey('slide_nav_4')));
        await tester.pump();
        expect(find.text('Slide 5 Of 8'), findsOneWidget);
        expect(find.text('Topic %: 100%'), findsOneWidget);

        // Slide 6 (Overall Head Count Summary)
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('slide_nav_5')),
          120,
          scrollable: scrollable,
        );
        await tester.tap(find.byKey(const ValueKey('slide_nav_5')));
        await tester.pump();
        expect(find.text('Slide 6 Of 8'), findsOneWidget);
        expect(find.text('OVERALL HEAD COUNT SUMMARY'), findsOneWidget);

        // Slide 7 (L&D Reach-Out Matrix) & Slide 8 (Thank You)
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('slide_nav_7')),
          120,
          scrollable: scrollable,
        );
        await tester.tap(find.byKey(const ValueKey('slide_nav_6')));
        await tester.pump();
        expect(find.text('Slide 7 Of 8'), findsOneWidget);
        expect(find.text('L&D REACH-OUT MATRIX'), findsOneWidget);
        expect(
          find.text(
            'Reach-Out Matrix Contacts Will Appear Here When Configured For The Trainer.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('slide_nav_7')));
        await tester.pump();
        expect(find.text('Slide 8 Of 8'), findsOneWidget);
        expect(find.text('THANK YOU'), findsOneWidget);

        // Section 5: Generate PDF -> Download PDF -> Open
        await tester.scrollUntilVisible(
          find.text('Generate PDF'),
          200,
          scrollable: scrollable,
        );
        await tester.tap(find.text('Generate PDF'));
        await tester.pumpAndSettle();

        expect(find.text('PDF Report Preview'), findsOneWidget);
        await tester.tap(find.text('Download PDF'));
        await tester.pumpAndSettle();

        expect(fakePdf.savedFileName, 'Training_Report_Apple_2026-12-12.pdf');
        expect(fakePdf.savedBytes, isNotNull);
        expect(
          find.textContaining('Downloaded & Notification Sent'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('pdf_modal_open_btn')));
        await tester.pump();
        expect(fakePdf.openedFilePath, '/tmp/Training_Report_Apple_2026-12-12.pdf');

        // Close modal and Save & Return
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Save & Return'));
        await tester.drag(scrollable, const Offset(0, -80));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save & Return'));
        await tester.pumpAndSettle();

        expect(fakeDs.lastCreatedPayload?['siteId'], 'site-apple');
        expect(fakeDs.lastCreatedPayload?['approvedHc'], 10);
        expect(fakeDs.lastCreatedPayload?['coveredHc'], 3);
        expect(fakeDs.lastCreatedPayload?.containsKey('pendingHc'), isFalse);
        expect(
          fakeDs.lastCreatedPayload?.containsKey('coveragePercent'),
          isFalse,
        );

        // Returned to list with 1 report visible
        expect(find.text('Training Report Generator'), findsOneWidget);
        expect(find.text('Apple'), findsOneWidget);
        expect(find.text('3/10 (30%)'), findsOneWidget);

        // Verify Zone & Cluster filters work accurately
        await tester.tap(find.text('Zone'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('TamilNadu').last);
        await tester.pumpAndSettle();
        expect(find.text('Apple'), findsOneWidget);

        await tester.tap(find.text('Cluster'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OMR').last);
        await tester.pumpAndSettle();
        expect(find.text('Apple'), findsOneWidget);

        // Tap card -> opens TrainingReportDetailPage
        await tester.tap(find.text('Apple'));
        await tester.pumpAndSettle();
        expect(find.text('3/10 (30%) · Pending 7'), findsOneWidget);
        expect(find.text('Session 1 · Classroom'), findsOneWidget);
        expect(find.text('50 Mins'), findsOneWidget);
        expect(find.text('No Photos'), findsOneWidget);
        expect(find.text('No Sheets'), findsOneWidget);
        expect(find.text('Testing 1'), findsOneWidget);
        expect(find.text('Speak Fire Drill'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Select & upload document (PDF) to /uploads and preview document modal on 390x844',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeDs = _FakeTrainingReportDataSource();
        final fakeVoice = _FakeVoiceService();
        final fakePdf = _FakePdfDownloadService();

        await tester.pumpWidget(
          MaterialApp(
            home: TrainingReportFormPage(
              dataSource: fakeDs,
              voiceInputService: fakeVoice,
              pdfDownloadService: fakePdf,
              pickDocumentOverride: () async => (
                fileName: 'attendance_sheet.pdf',
                bytes: Uint8List.fromList(latin1.encode('%PDF-1.4\n')),
                filePath: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Add Sheet'),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        // Tap Add Sheet -> Choose Document -> verify upload + preview tile + modal
        await tester.tap(find.text('Add Sheet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose Document (PDF, Excel, Word, CSV)'));
        await tester.pumpAndSettle();

        expect(fakeDs.lastUploadedFileName, 'attendance_sheet.pdf');
        expect(find.text('PDF'), findsWidgets);
        expect(find.text('attendance_sheet.pdf'), findsOneWidget);

        // Tap document tile to open Document Preview modal
        await tester.tap(find.text('attendance_sheet.pdf'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Document Preview'), findsOneWidget);
        expect(find.text('Close'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
