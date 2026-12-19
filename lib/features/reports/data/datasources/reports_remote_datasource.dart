import 'dart:convert';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/report_catalog_model.dart';
import '../models/report_filter_config.dart';

abstract class ReportsRemoteDataSource {
  Future<ReportCatalogResponseModel> getReportCatalog({
    ReportFilterValues filters = ReportFilterValues.defaults,
    String? forExportKind,
  });

  Future<String> downloadReportCsv({
    required String exportKind,
    ReportFilterValues filters = ReportFilterValues.defaults,
  });
}

class ReportsRemoteDataSourceImpl implements ReportsRemoteDataSource {
  final Dio _dio;

  ReportsRemoteDataSourceImpl({Dio? dio}) : _dio = dio ?? DioClient.instance;

  Map<String, dynamic> _queryFor({
    required String exportKind,
    required ReportFilterValues filters,
  }) {
    final config = ReportFilterConfig.forExportKind(exportKind);
    return filters.toQueryParams(config);
  }

  @override
  Future<ReportCatalogResponseModel> getReportCatalog({
    ReportFilterValues filters = ReportFilterValues.defaults,
    String? forExportKind,
  }) async {
    const path = '/reports/catalog';
    // Catalog is shared; when tied to a report, omit dateRange for sites etc.
    final kind = forExportKind ?? 'governance';
    final queryParams = _queryFor(exportKind: kind, filters: filters);

    final fullUrl = '${_dio.options.baseUrl}$path?$queryParams';
    developer.log('🌐 Reports Catalog API call → $fullUrl', name: 'Reports');

    try {
      final response = await _dio.get(path, queryParameters: queryParams);

      developer.log(
        '✅ Reports Catalog response [${response.statusCode}]\n${response.data}',
        name: 'Reports',
      );

      if (response.data is Map) {
        return ReportCatalogResponseModel.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
      } else if (response.data is String &&
          (response.data as String).isNotEmpty) {
        final decoded = jsonDecode(response.data as String);
        if (decoded is Map) {
          return ReportCatalogResponseModel.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }

      return ReportCatalogResponseModel.empty;
    } on DioException catch (e) {
      developer.log('❌ Reports Catalog API error: ${e.message}', name: 'Reports');
      rethrow;
    } catch (e) {
      developer.log('❌ Reports Catalog unexpected error: $e', name: 'Reports');
      rethrow;
    }
  }

  @override
  Future<String> downloadReportCsv({
    required String exportKind,
    ReportFilterValues filters = ReportFilterValues.defaults,
  }) async {
    final path = '/reports/$exportKind.csv';
    final queryParams = _queryFor(exportKind: exportKind, filters: filters);

    final fullUrl = '${_dio.options.baseUrl}$path?$queryParams';
    developer.log('🌐 Download CSV API call → $fullUrl', name: 'Reports');

    try {
      final response = await _dio.get<String>(
        path,
        queryParameters: queryParams,
        options: Options(responseType: ResponseType.plain),
      );

      developer.log(
        '✅ Download CSV response [${response.statusCode}], length: ${response.data?.length}',
        name: 'Reports',
      );

      return response.data ?? '';
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        developer.log(
          '🔒 Download CSV forbidden (403) — no permission for $exportKind',
          name: 'Reports',
        );
      } else {
        developer.log('❌ Download CSV API error: ${e.message}', name: 'Reports');
      }
      rethrow;
    } catch (e) {
      developer.log('❌ Download CSV unexpected error: $e', name: 'Reports');
      rethrow;
    }
  }
}
