import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/dio_client.dart';
import '../../../activities/data/services/activity_upload_service.dart';
import '../models/site_observation_model.dart';

abstract class SiteObservationRemoteDataSource {
  Future<List<SiteObservationReportModel>> getReports();
  Future<SiteObservationReportModel> createReport(Map<String, dynamic> payload);
  Future<SiteObservationReportModel> updateReport(
    String reportId,
    Map<String, dynamic> payload,
  );
  Future<void> updateItemStatus({
    required String reportId,
    required String itemId,
    required String status,
  });
  Future<void> deleteReport(String reportId);
  Future<String> uploadPhotoUrl({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  });
}

class SiteObservationRemoteDataSourceImpl
    implements SiteObservationRemoteDataSource {
  static const _uuid = Uuid();
  static const Duration _sendTimeout = Duration(seconds: 60);
  static const Duration _receiveTimeout = Duration(seconds: 90);

  final Dio _dio;
  final ActivityUploadService _uploadService;

  SiteObservationRemoteDataSourceImpl({
    Dio? dio,
    ActivityUploadService? uploadService,
  })  : _dio = dio ?? DioClient.instance,
        _uploadService =
            uploadService ?? ActivityUploadService(dio: dio ?? DioClient.instance);

  Options _requestOptions({Map<String, dynamic>? headers}) => Options(
        sendTimeout: _sendTimeout,
        receiveTimeout: _receiveTimeout,
        headers: headers,
      );

  dynamic _decodeJsonIfString(dynamic data) {
    if (data is String && data.trim().isNotEmpty) {
      try {
        return jsonDecode(data);
      } catch (_) {}
    }
    return data;
  }

  /// Ensures every required field exists with exact API types whether optional
  /// observation inputs are empty or fully populated.
  Map<String, dynamic> _normalizeReportPayload(Map<String, dynamic> raw) {
    String str(dynamic v, [String fallback = '']) =>
        v == null ? fallback : v.toString().trim();

    final rawItems = raw['items'] is List ? raw['items'] as List : const [];
    final normalizedItems = <Map<String, dynamic>>[];
    for (final entry in rawItems) {
      if (entry is! Map) continue;
      final id = str(entry['id']);
      normalizedItems.add({
        'id': id.isNotEmpty ? id : _uuid.v4(),
        'area': str(entry['area']),
        'location': str(entry['location']),
        'observation': str(entry['observation']),
        'category': str(entry['category'], 'Safety').isEmpty
            ? 'Safety'
            : str(entry['category'], 'Safety'),
        'severity': str(entry['severity'], 'Medium').isEmpty
            ? 'Medium'
            : str(entry['severity'], 'Medium'),
        'responsible': str(entry['responsible']),
        'status': str(entry['status'], 'Open').isEmpty
            ? 'Open'
            : str(entry['status'], 'Open'),
        'beforePhoto': entry['beforePhoto'],
        'afterPhoto': entry['afterPhoto'],
        'remarks': str(entry['remarks']),
      });
    }

    return {
      'inspectorName': str(raw['inspectorName']),
      'siteId': str(raw['siteId']),
      'siteName': str(raw['siteName']),
      'zoneId': str(raw['zoneId']),
      'zoneName': str(raw['zoneName']),
      'clusterId': str(raw['clusterId']),
      'clusterName': str(raw['clusterName']),
      'items': normalizedItems,
    };
  }

  Exception _mapDioError(DioException e) {
    if (e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.connectionTimeout) {
      return Exception(
        'Server is taking longer than expected. Please check the list or try again.',
      );
    }
    final body = _decodeJsonIfString(e.response?.data);
    if (body is Map) {
      final msg = body['message'] ?? body['error'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return Exception(msg.toString().trim());
      }
    }
    return Exception(e.message ?? 'Request failed');
  }

  @override
  Future<List<SiteObservationReportModel>> getReports() async {
    try {
      final response = await _dio.get(
        '/site-observations',
        queryParameters: {'_t': DateTime.now().millisecondsSinceEpoch},
        options: _requestOptions(
          headers: const {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        ),
      );
      final data = _decodeJsonIfString(response.data);
      final list = <SiteObservationReportModel>[];
      if (data is Map && data['reports'] is List) {
        for (final raw in data['reports'] as List) {
          if (raw is Map) {
            list.add(
              SiteObservationReportModel.fromJson(
                Map<String, dynamic>.from(raw),
              ),
            );
          }
        }
      } else if (data is List) {
        for (final raw in data) {
          if (raw is Map) {
            list.add(
              SiteObservationReportModel.fromJson(
                Map<String, dynamic>.from(raw),
              ),
            );
          }
        }
      }
      return list;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  @override
  Future<SiteObservationReportModel> createReport(
    Map<String, dynamic> payload,
  ) async {
    final normalized = _normalizeReportPayload(payload);
    try {
      final response = await _dio.post(
        '/site-observations',
        data: normalized,
        options: _requestOptions(),
      );
      return _parseReportResponse(response.data, fallbackPayload: normalized);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  @override
  Future<SiteObservationReportModel> updateReport(
    String reportId,
    Map<String, dynamic> payload,
  ) async {
    final normalized = _normalizeReportPayload(payload);
    try {
      final response = await _dio.put(
        '/site-observations/$reportId',
        data: normalized,
        options: _requestOptions(),
      );
      return _parseReportResponse(
        response.data,
        fallbackPayload: {'id': reportId, ...normalized},
      );
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  @override
  Future<void> updateItemStatus({
    required String reportId,
    required String itemId,
    required String status,
  }) async {
    try {
      await _dio.patch(
        '/site-observations/$reportId/items/$itemId',
        data: {'status': status},
        options: _requestOptions(),
      );
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  @override
  Future<void> deleteReport(String reportId) async {
    try {
      await _dio.delete(
        '/site-observations/$reportId',
        options: _requestOptions(),
      );
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  @override
  Future<String> uploadPhotoUrl({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  }) {
    return _uploadService.uploadPhotoUrl(
      fileName: fileName,
      bytes: bytes,
      filePath: filePath,
    );
  }

  SiteObservationReportModel _parseReportResponse(
    dynamic rawData, {
    required Map<String, dynamic> fallbackPayload,
  }) {
    final data = _decodeJsonIfString(rawData);
    if (data is Map && data['report'] is Map) {
      return SiteObservationReportModel.fromJson(
        Map<String, dynamic>.from(data['report'] as Map),
      );
    }
    if (data is Map && data['data'] is Map) {
      return SiteObservationReportModel.fromJson(
        Map<String, dynamic>.from(data['data'] as Map),
      );
    }
    if (data is Map && (data['items'] is List || data['siteId'] != null)) {
      return SiteObservationReportModel.fromJson(
        Map<String, dynamic>.from(data),
      );
    }
    // Some endpoints return minimal {"ok": true, "id": "..."} on 201/200.
    final returnedId = data is Map ? data['id']?.toString() : null;
    return SiteObservationReportModel.fromJson({
      ...fallbackPayload,
      if (returnedId != null && returnedId.isNotEmpty) 'id': returnedId,
    });
  }
}
