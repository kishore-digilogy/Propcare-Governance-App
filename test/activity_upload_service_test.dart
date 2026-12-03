import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/features/activities/data/datasources/activities_remote_datasource.dart';
import 'package:propcare_governance/features/activities/data/services/activity_upload_service.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      handler(options);
}

ResponseBody _json(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  test('ActivityUploadService posts multipart file to /uploads and parses response', () async {
    late RequestOptions captured;
    final dio = Dio(
      BaseOptions(
        headers: const {'Content-Type': 'application/json'},
      ),
    );
    dio.httpClientAdapter = _StubAdapter((options) {
      captured = options;
      return _json({
        'id': '2809eeb6-0f28-477c-af20-8751f0a981a3',
        'name': 'Screenshot 2026-12-03 at 11.00.12 AM.png',
        'size': 249933,
        'mimeType': 'image/png',
        'storage': 's3',
      }, statusCode: 201);
    });

    final service = ActivityUploadService(dio: dio);
    final uploaded = await service.uploadFile(
      fileName: 'Screenshot 2026-12-03 at 11.00.12 AM.png',
      bytes: Uint8List.fromList([1, 2, 3, 4]),
    );

    expect(captured.path, '/uploads');
    expect(captured.data, isA<FormData>());
    expect(
      captured.contentType,
      contains('multipart/form-data'),
    );
    expect(uploaded.id, '2809eeb6-0f28-477c-af20-8751f0a981a3');
    expect(uploaded.mimeType, 'image/png');
    expect(uploaded.size, 249933);
    expect(uploaded.isImage, isTrue);
    expect(uploaded.formattedSize, '244.1 KB');
  });

  test('sendMomEmail parses MIS activity response with attachments and attachmentIds', () async {
    late Map<String, dynamic> sentBody;
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter((options) {
      sentBody = Map<String, dynamic>.from(options.data as Map);
      return _json({
        'id': '5dc77f98-0241-47f1-a647-c8aecea3ff8e',
        'siteId': '6eddc4ad-af36-4540-af65-301d8b451e8f',
        'role': 'CLUSTER_LEAD',
        'kind': 'MIS',
        'title': 'MMR / MIS Activity · Samsung India Electronics Pvt Ltd',
        'status': 'COMPLETED',
        'mom': {
          'to': ['kishorekumar@digilogy.co'],
          'cc': <String>[],
          'subject': 'MMR / MIS Activity - Site - 3 Dec 2026',
          'body': 'Testing',
          'attachments': [
            {
              'id': '2809eeb6-0f28-477c-af20-8751f0a981a3',
              'name': 'Screenshot.png',
              'mimeType': 'image/png',
              'size': 249933,
            },
          ],
          'sentAt': '2026-12-03T06:42:06.979Z',
        },
      });
    });

    final ds = ActivitiesRemoteDataSourceImpl(dio: dio);
    final updated = await ds.sendMomEmail(
      activityId: '5dc77f98-0241-47f1-a647-c8aecea3ff8e',
      payload: {
        'to': ['kishorekumar@digilogy.co'],
        'cc': <String>[],
        'subject': 'MMR / MIS Activity - Site - 3 Dec 2026',
        'body': 'Testing',
        'meetingAttendees': '',
        'clientAttendees': '',
        'points': const <Map<String, dynamic>>[],
        'closing': '',
        'attachmentIds': ['2809eeb6-0f28-477c-af20-8751f0a981a3'],
      },
    );

    expect(sentBody['attachmentIds'], ['2809eeb6-0f28-477c-af20-8751f0a981a3']);
    expect(updated.isEmailOnlyActivity, isTrue);
    expect(updated.isMomSent, isTrue);
    expect(updated.momAttachments.length, 1);
    expect(
      updated.momAttachments.first.id,
      '2809eeb6-0f28-477c-af20-8751f0a981a3',
    );
  });
}
