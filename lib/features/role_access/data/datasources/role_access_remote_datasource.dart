import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/access_user_model.dart';

class LdModuleAccess {
  final bool allowed;
  final bool transition;
  final bool training;

  const LdModuleAccess({
    required this.allowed,
    required this.transition,
    required this.training,
  });

  factory LdModuleAccess.fromJson(Map<String, dynamic> json) {
    return LdModuleAccess(
      allowed: json['allowed'] == true,
      transition: json['transition'] == true,
      training: json['training'] == true,
    );
  }
}

abstract class RoleAccessRemoteDataSource {
  /// Current user's Transition / Training module gates.
  Future<LdModuleAccess> getMyAccess();

  Future<List<AccessUserModel>> getAccessUsers();

  Future<AccessUserModel> updateAccessUser({
    required String userId,
    bool? transition,
    bool? training,
  });
}

class RoleAccessRemoteDataSourceImpl implements RoleAccessRemoteDataSource {
  final Dio _dio;

  RoleAccessRemoteDataSourceImpl({Dio? dio}) : _dio = dio ?? DioClient.instance;

  @override
  Future<LdModuleAccess> getMyAccess() async {
    final response = await _dio.get('/ld-transition/access');
    final data = response.data;
    if (data is Map) {
      return LdModuleAccess.fromJson(Map<String, dynamic>.from(data));
    }
    return const LdModuleAccess(
      allowed: false,
      transition: false,
      training: false,
    );
  }

  @override
  Future<List<AccessUserModel>> getAccessUsers() async {
    final response = await _dio.get('/ld-transition/access-users');
    final data = response.data;
    final rawItems = data is Map ? data['items'] : null;
    if (rawItems is! List) return const [];
    return rawItems
        .whereType<Map>()
        .map((e) => AccessUserModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<AccessUserModel> updateAccessUser({
    required String userId,
    bool? transition,
    bool? training,
  }) async {
    final body = <String, dynamic>{};
    if (transition != null) body['transition'] = transition;
    if (training != null) body['training'] = training;

    final response = await _dio.put(
      '/ld-transition/access-users/$userId',
      data: body,
    );
    final data = response.data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      // PUT response is partial — merge onto identity fields when present.
      return AccessUserModel(
        id: (map['userId'] ?? map['id'] ?? userId).toString(),
        name: (map['name'] ?? '').toString(),
        email: (map['email'] ?? '').toString(),
        role: (map['role'] ?? '').toString(),
        roleLabel: (map['roleLabel'] ?? map['role'] ?? '').toString(),
        isHead: map['isHead'] == true,
        canGrant: map['canGrant'] != false,
        enabled: map['enabled'] == true,
        transitionEnabled: map['transitionEnabled'] == true,
        trainingEnabled: map['trainingEnabled'] == true,
        zoneKey: (map['zoneKey'] ?? '').toString(),
        zoneLabel: (map['zoneLabel'] ?? '').toString(),
        zoneIds: const [],
      );
    }
    throw DioException(
      requestOptions: response.requestOptions,
      message: 'Unexpected update response',
    );
  }
}
