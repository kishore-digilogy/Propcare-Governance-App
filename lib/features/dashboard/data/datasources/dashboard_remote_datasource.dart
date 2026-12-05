import 'dart:developer' as developer;

import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/dashboard_model.dart';

abstract class DashboardRemoteDataSource {
  Future<DashboardModel> getDashboard({
    String? zoneId,
    String? clusterId,
    String? role,
    String? dueFrom,
    String? dueTo,
  });
}

class DashboardRemoteDataSourceImpl implements DashboardRemoteDataSource {
  final Dio _dio;
  DashboardRemoteDataSourceImpl() : _dio = DioClient.instance;

  @override
  Future<DashboardModel> getDashboard({
    String? zoneId,
    String? clusterId,
    String? role,
    String? dueFrom,
    String? dueTo,
  }) async {
    const path = '/dashboard';
    final queryParameters = <String, dynamic>{};

    // Support multi-select: comma-separated or repeated query keys.
    void putMulti(String key, String? raw) {
      if (raw == null || raw.trim().isEmpty) return;
      final parts = raw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (parts.isEmpty) return;
      queryParameters[key] = parts.length == 1 ? parts.first : parts;
    }

    putMulti('zoneId', zoneId);
    putMulti('clusterId', clusterId);
    putMulti('role', role);
    if (dueFrom != null && dueFrom.trim().isNotEmpty) {
      queryParameters['dueFrom'] = dueFrom.trim();
    }
    if (dueTo != null && dueTo.trim().isNotEmpty) {
      queryParameters['dueTo'] = dueTo.trim();
    }

    final fullUrl = '${_dio.options.baseUrl}$path';

    developer.log(
      '🌐 Dashboard API call → $fullUrl with params: $queryParameters',
      name: 'Dashboard',
    );

    final response = await _dio.get(
      path,
      queryParameters: queryParameters.isNotEmpty ? queryParameters : null,
      options: Options(
        // Multi-select → repeated keys: zoneId=a&zoneId=b
        listFormat: ListFormat.multi,
      ),
    );

    developer.log(
      '✅ Dashboard response [${response.statusCode}]\n${response.data}',
      name: 'Dashboard',
    );

    return DashboardModel.fromJson(response.data as Map<String, dynamic>);
  }
}

