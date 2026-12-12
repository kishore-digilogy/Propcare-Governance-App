import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../../../activities/data/services/activity_upload_service.dart';
import '../models/training_report_model.dart';

abstract class TrainingReportRemoteDataSource {
  Future<List<TrainingReportModel>> getReports();
  Future<TrainingReportModel> createReport(Map<String, dynamic> payload);
  Future<TrainingReportModel> updateReport(
    String reportId,
    Map<String, dynamic> payload,
  );
  Future<void> deleteReport(String reportId);
  Future<String> uploadPhotoUrl({
    required String fileName,
    Uint8List? bytes,
    String? filePath,
  });
}

class TrainingReportRemoteDataSourceImpl
    implements TrainingReportRemoteDataSource {
  static const Duration _sendTimeout = Duration(seconds: 25);
  static const Duration _receiveTimeout = Duration(seconds: 45);

  final Dio _dio;
  final ActivityUploadService _uploadService;

  TrainingReportRemoteDataSourceImpl({
    Dio? dio,
    ActivityUploadService? uploadService,
  })  : _dio = dio ?? DioClient.instance,
        _uploadService =
            uploadService ?? ActivityUploadService(dio: dio ?? DioClient.instance);

  Options _options({
    Map<String, dynamic>? headers,
    bool disableRetry = false,
  }) =>
      Options(
        sendTimeout: _sendTimeout,
        receiveTimeout: _receiveTimeout,
        headers: headers,
        extra: disableRetry
            ? const {'retried_fallback': true, 'retry_count': 2}
            : null,
      );

  dynamic _decodeIfString(dynamic raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        return jsonDecode(raw);
      } catch (_) {}
    }
    return raw;
  }

  @override
  Future<List<TrainingReportModel>> getReports() async {
    final res = await _dio.get(
      '/training-reports',
      queryParameters: {'_t': DateTime.now().millisecondsSinceEpoch},
      options: _options(
        headers: const {
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
        },
      ),
    );
    final data = _decodeIfString(res.data);
    final list = <TrainingReportModel>[];
    if (data is Map && data['reports'] is List) {
      for (final raw in data['reports'] as List) {
        if (raw is Map) {
          list.add(TrainingReportModel.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    } else if (data is List) {
      for (final raw in data) {
        if (raw is Map) {
          list.add(TrainingReportModel.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    }
    return list;
  }

  @override
  Future<TrainingReportModel> createReport(Map<String, dynamic> payload) async {
    final res = await _dio.post(
      '/training-reports',
      data: payload,
      options: _options(disableRetry: true),
    );
    return _parseReport(res.data, fallbackPayload: payload);
  }

  @override
  Future<TrainingReportModel> updateReport(
    String reportId,
    Map<String, dynamic> payload,
  ) async {
    final res = await _dio.put(
      '/training-reports/$reportId',
      data: payload,
      options: _options(disableRetry: true),
    );
    return _parseReport(
      res.data,
      fallbackPayload: {'id': reportId, ...payload},
    );
  }

  @override
  Future<void> deleteReport(String reportId) async {
    await _dio.delete(
      '/training-reports/$reportId',
      options: _options(disableRetry: true),
    );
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

  TrainingReportModel _parseReport(
    dynamic rawData, {
    required Map<String, dynamic> fallbackPayload,
  }) {
    final data = _decodeIfString(rawData);
    if (data is Map && data['report'] is Map) {
      return TrainingReportModel.fromJson(
        Map<String, dynamic>.from(data['report'] as Map),
      );
    }
    if (data is Map && data['data'] is Map) {
      return TrainingReportModel.fromJson(
        Map<String, dynamic>.from(data['data'] as Map),
      );
    }
    if (data is Map && (data['sessions'] is List || data['siteId'] != null)) {
      return TrainingReportModel.fromJson(Map<String, dynamic>.from(data));
    }
    final id = data is Map ? data['id']?.toString() : null;
    return TrainingReportModel.fromJson({
      ...fallbackPayload,
      if (id != null && id.isNotEmpty) 'id': id,
    });
  }
}
