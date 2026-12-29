import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/ld_training_moms_model.dart';
import '../models/ld_training_site_model.dart';

abstract class LdTrainingRemoteDataSource {
  /// GET /ld-training/moms — L&D MOM & Email list (pending / completed by site).
  Future<LdTrainingMomsResponse> getMoms();

  /// GET /ld-training/module-moms
  Future<LdTrainingModuleMomsModel> getModuleMoms();

  /// GET /ld-training/sites/{siteId}
  Future<LdTrainingSiteModel> getSite(String siteId);

  /// POST /ld-training/sessions/{sessionId}/mom
  Future<LdTrainingSiteModel> sendMom({
    required String sessionId,
    required Map<String, dynamic> payload,
  });
}

class LdTrainingRemoteDataSourceImpl implements LdTrainingRemoteDataSource {
  final Dio _dio;

  LdTrainingRemoteDataSourceImpl({Dio? dio}) : _dio = dio ?? DioClient.instance;

  @override
  Future<LdTrainingMomsResponse> getMoms() async {
    final res = await _dio.get(
      '/ld-training/moms',
      queryParameters: {'_t': DateTime.now().millisecondsSinceEpoch},
      options: Options(
        headers: const {
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
        },
      ),
    );
    final data = res.data;
    if (data is Map<String, dynamic>) {
      return LdTrainingMomsResponse.fromJson(data);
    }
    if (data is Map) {
      return LdTrainingMomsResponse.fromJson(Map<String, dynamic>.from(data));
    }
    return const LdTrainingMomsResponse();
  }

  @override
  Future<LdTrainingModuleMomsModel> getModuleMoms() async {
    final res = await _dio.get(
      '/ld-training/module-moms',
      queryParameters: {'_t': DateTime.now().millisecondsSinceEpoch},
      options: Options(
        headers: const {
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
        },
      ),
    );
    final data = res.data;
    if (data is Map<String, dynamic>) {
      return LdTrainingModuleMomsModel.fromJson(data);
    }
    if (data is Map) {
      return LdTrainingModuleMomsModel.fromJson(
        Map<String, dynamic>.from(data),
      );
    }
    return const LdTrainingModuleMomsModel();
  }

  @override
  Future<LdTrainingSiteModel> getSite(String siteId) async {
    final id = siteId.trim();
    if (id.isEmpty) throw Exception('Missing Site Id');
    final res = await _dio.get(
      '/ld-training/sites/$id',
      queryParameters: {'_t': DateTime.now().millisecondsSinceEpoch},
      options: Options(
        headers: const {
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
        },
      ),
    );
    final data = res.data;
    if (data is Map<String, dynamic>) {
      return LdTrainingSiteModel.fromJson(data);
    }
    if (data is Map) {
      return LdTrainingSiteModel.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Invalid L&D Training Site Response');
  }

  @override
  Future<LdTrainingSiteModel> sendMom({
    required String sessionId,
    required Map<String, dynamic> payload,
  }) async {
    final id = sessionId.trim();
    if (id.isEmpty) throw Exception('Missing Session Id');
    final res = await _dio.post(
      '/ld-training/sessions/$id/mom',
      data: payload,
    );
    final data = res.data;
    if (data is Map<String, dynamic>) {
      return LdTrainingSiteModel.fromJson(data);
    }
    if (data is Map) {
      return LdTrainingSiteModel.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Invalid Send MOM Response');
  }
}
