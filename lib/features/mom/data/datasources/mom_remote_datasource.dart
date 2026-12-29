import 'dart:convert';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/mom_activity_model.dart';
import '../models/mom_by_site_model.dart';

abstract class MomRemoteDataSource {
  Future<MomBySiteModel> getMomBySite();
  Future<MomActivitiesResult> getGovernanceActivities({
    String? zoneId,
    String? clusterId,
    String? siteId,
    String? fromDate,
    String? toDate,
    String? dueFrom,
    String? dueTo,
    /// `pending` | `completed` — matches web `/activities/mom?tab=`
    String? tab,
    bool? ops,
    String? role,
    String? kind,
    int limit = 200,
    int offset = 0,
  });
  Future<List<MomActivityModel>> getSiteMomActivities({required String siteId});
  Future<MomActivityModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  });
  Future<MomActivityModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  });
}

class MomRemoteDataSourceImpl implements MomRemoteDataSource {
  final Dio _dio;

  MomRemoteDataSourceImpl({Dio? dio}) : _dio = dio ?? DioClient.instance;

  List<dynamic> _extractRawItems(dynamic data) {
    if (data == null) return [];
    if (data is List) return data;
    if (data is Map) {
      if (data['items'] is List) return data['items'] as List;
      if (data['data'] is List) return data['data'] as List;
      if (data['data'] is Map && data['data']['items'] is List) {
        return data['data']['items'] as List;
      }
      if (data['activities'] is List) return data['activities'] as List;
      if (data['results'] is List) return data['results'] as List;
    } else if (data is String && data.isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        return _extractRawItems(decoded);
      } catch (_) {}
    }
    return [];
  }

  @override
  Future<MomActivitiesResult> getGovernanceActivities({
    String? zoneId,
    String? clusterId,
    String? siteId,
    String? fromDate,
    String? toDate,
    String? dueFrom,
    String? dueTo,
    String? tab,
    bool? ops,
    String? role,
    String? kind,
    int limit = 200,
    int offset = 0,
  }) async {
    // MOM & Email list must use /activities/mom — same as web.
    // Web This Month: ?fromDate=&toDate=&limit=&offset=  (no dueFrom/dueTo).
    const path = '/activities/mom';
    // Only send due* when callers pass them explicitly — never copy fromDate.
    final dueFromVal =
        (dueFrom != null && dueFrom.trim().isNotEmpty) ? dueFrom.trim() : null;
    final dueToVal =
        (dueTo != null && dueTo.trim().isNotEmpty) ? dueTo.trim() : null;
    // Match web: ops + role can both be sent (Operations MOM).
    // L&D uses kind=TRAINING without role.
    final kindVal =
        (kind != null && kind.trim().isNotEmpty) ? kind.trim() : null;
    final isTrainingKind =
        kindVal != null && kindVal.toUpperCase().contains('TRAINING');
    final roleVal = isTrainingKind
        ? null
        : ((role != null && role.trim().isNotEmpty) ? role.trim() : null);

    final queryParams = <String, dynamic>{
      if (tab != null && tab.trim().isNotEmpty) 'tab': tab.trim(),
      if (zoneId != null && zoneId.trim().isNotEmpty) 'zoneId': zoneId.trim(),
      if (clusterId != null && clusterId.trim().isNotEmpty)
        'clusterId': clusterId.trim(),
      if (siteId != null && siteId.trim().isNotEmpty) 'siteId': siteId.trim(),
      if (fromDate != null && fromDate.trim().isNotEmpty)
        'fromDate': fromDate.trim(),
      if (toDate != null && toDate.trim().isNotEmpty) 'toDate': toDate.trim(),
      if (dueFromVal != null) 'dueFrom': dueFromVal,
      if (dueToVal != null) 'dueTo': dueToVal,
      if (ops == true) 'ops': 1,
      if (roleVal != null) 'role': roleVal,
      if (kindVal != null) 'kind': kindVal,
      'limit': limit,
      'offset': offset,
      '_t': DateTime.now().millisecondsSinceEpoch,
    };
    final options = Options(
      headers: {
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      },
    );

    developer.log(
      '🌐 Fetching MOM activities → $path params=$queryParams',
      name: 'MOM',
    );

    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParams,
        options: options,
      );

      final data = response.data;
      final rawItems = _extractRawItems(data);
      final list = <MomActivityModel>[];
      for (final item in rawItems) {
        if (item is Map) {
          try {
            list.add(
              MomActivityModel.fromJson(Map<String, dynamic>.from(item)),
            );
          } catch (e, st) {
            developer.log(
              'Error parsing MomActivityModel: $e',
              error: e,
              stackTrace: st,
              name: 'MOM',
            );
          }
        }
      }

      int pending = 0;
      int completed = 0;
      int total = 0;
      int filteredTotal = 0;
      if (data is Map) {
        pending = (data['pending'] as num?)?.toInt() ?? 0;
        completed = (data['completed'] as num?)?.toInt() ?? 0;
        total = (data['total'] as num?)?.toInt() ?? 0;
        filteredTotal = (data['filteredTotal'] as num?)?.toInt() ?? 0;
      }

      return MomActivitiesResult(
        items: list,
        pending: pending,
        completed: completed,
        total: total,
        filteredTotal: filteredTotal,
      );
    } on DioException catch (e) {
      developer.log('❌ getGovernanceActivities error: ${e.message}', name: 'MOM');
      return const MomActivitiesResult(items: []);
    } catch (e) {
      developer.log('❌ getGovernanceActivities error: $e', name: 'MOM');
      return const MomActivitiesResult(items: []);
    }
  }

  @override
  Future<MomBySiteModel> getMomBySite() async {
    const path = '/activities/mom-by-site';
    final fullUrl = '${_dio.options.baseUrl}$path';

    developer.log('🌐 MOM By Site API call → $fullUrl', name: 'MOM');

    try {
      final response = await _dio.get(path);

      developer.log(
        '✅ MOM By Site response [${response.statusCode}]\n${response.data}',
        name: 'MOM',
      );

      Map<String, dynamic>? dataMap;
      if (response.data is Map) {
        dataMap = Map<String, dynamic>.from(response.data as Map);
      } else if (response.data is String && (response.data as String).isNotEmpty) {
        final decoded = jsonDecode(response.data as String);
        if (decoded is Map) {
          dataMap = Map<String, dynamic>.from(decoded);
        }
      }

      if (dataMap != null) {
        final model = MomBySiteModel.fromJson(dataMap);
        if (model.items.isNotEmpty) {
          return model;
        }
      }

      // Fallback: aggregate from GET /activities?kind=GOVERNANCE&limit=200
      return await _aggregateFromGovernanceActivities();
    } on DioException catch (e) {
      developer.log('⚠️ MOM By Site primary failed: ${e.message}, trying fallback...', name: 'MOM');
      return await _aggregateFromGovernanceActivities();
    } catch (e) {
      developer.log('⚠️ MOM By Site error: $e, trying fallback...', name: 'MOM');
      return await _aggregateFromGovernanceActivities();
    }
  }

  Future<MomBySiteModel> _aggregateFromGovernanceActivities() async {
    try {
      final page = await getGovernanceActivities();
      final activities = page.items;
      if (activities.isEmpty) return MomBySiteModel.empty;

      // Group activities by siteId
      final siteMap = <String, List<MomActivityModel>>{};
      for (final a in activities) {
        final sid = a.siteId.isNotEmpty ? a.siteId : 'default_site';
        siteMap.putIfAbsent(sid, () => []).add(a);
      }

      final siteItems = <MomSiteItemModel>[];
      int totalPending = 0;
      int totalCompleted = 0;

      for (final entry in siteMap.entries) {
        final acts = entry.value;
        final first = acts.first;
        final pending = acts.where((a) => a.isPending).length;
        final completed = acts.where((a) => a.isSent).length;
        totalPending += pending;
        totalCompleted += completed;

        siteItems.add(
          MomSiteItemModel(
            siteId: entry.key,
            siteName: first.siteName.isNotEmpty ? first.siteName : 'Site',
            siteCode: first.siteCode,
            siteCity: first.siteCity,
            siteClientType: first.clientType,
            zoneName: first.zoneName,
            clusterName: first.clusterName,
            siteStatus: 'LIVE',
            pending: pending,
            completed: completed,
            total: acts.length,
          ),
        );
      }

      return MomBySiteModel(
        items: siteItems,
        pending: totalPending,
        completed: totalCompleted,
      );
    } catch (e) {
      developer.log('Fallback aggregation failed: $e', name: 'MOM');
      return MomBySiteModel.empty;
    }
  }

  @override
  Future<List<MomActivityModel>> getSiteMomActivities({
    required String siteId,
  }) async {
    // Prefer /activities/mom filtered by site — do not use /activities which
    // includes open visits that are not MOM-eligible.
    const path = '/activities/mom';
    final queryParams = {
      'siteId': siteId,
      'limit': 200,
      'offset': 0,
      '_t': DateTime.now().millisecondsSinceEpoch,
    };
    final options = Options(
      headers: {
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      },
    );
    final fullUrl = '${_dio.options.baseUrl}$path?$queryParams';

    developer.log('🌐 Site MOM Activities API call → $fullUrl', name: 'MOM');

    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParams,
        options: options,
      );

      developer.log(
        '✅ Site MOM Activities response [${response.statusCode}]',
        name: 'MOM',
      );

      final rawItems = _extractRawItems(response.data);
      final list = <MomActivityModel>[];
      for (final item in rawItems) {
        if (item is Map) {
          try {
            final act = MomActivityModel.fromJson(
              Map<String, dynamic>.from(item),
            );
            // Some backends ignore siteId on /mom — filter client-side.
            if (act.siteId == siteId || siteId.isEmpty) {
              list.add(act);
            }
          } catch (e, st) {
            developer.log(
              'Error parsing MomActivityModel: $e',
              error: e,
              stackTrace: st,
              name: 'MOM',
            );
          }
        }
      }
      return list;
    } on DioException catch (e) {
      developer.log('❌ Site MOM Activities error: ${e.message}', name: 'MOM');
      return [];
    } catch (e) {
      developer.log('❌ Site MOM Activities unexpected error: $e', name: 'MOM');
      return [];
    }
  }

  @override
  Future<MomActivityModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
    // Same contract as Governance MOM:
    // POST /activities/{id}/mom with
    // { to, cc, subject, body, meetingAttendees, clientAttendees, points, closing }
    developer.log(
      '📧 Sending MOM email for activity $activityId:\n$payload',
      name: 'MOM',
    );

    final primaryPath = '/activities/$activityId/mom';
    Response response;
    try {
      response = await _dio.post(primaryPath, data: payload);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      // Some environments only expose PUT for MOM send.
      if (code == 404 || code == 405) {
        response = await _dio.put(primaryPath, data: payload);
      } else {
        rethrow;
      }
    }

    if (response.statusCode == 200 || response.statusCode == 201) {
      dynamic data = response.data;
      if (data is String && data.trim().startsWith('{')) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      // Web returns the activity object at the root (with mom.sentAt).
      if (data is Map && data['activity'] is Map) {
        return MomActivityModel.fromJson(
          Map<String, dynamic>.from(data['activity'] as Map),
        );
      }
      if (data is Map && data['id'] != null) {
        return MomActivityModel.fromJson(Map<String, dynamic>.from(data));
      }
      throw Exception('Invalid Response Format For Send MOM Email');
    }
    throw Exception('Failed To Send MOM Email (HTTP ${response.statusCode})');
  }

  @override
  Future<MomActivityModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    final path = '/activities/$activityId/mom/points/$pointId';
    developer.log('🔄 Updating MOM point status: $path -> $status', name: 'MOM');

    final response = await _dio.patch(path, data: {'status': status});

    if (response.statusCode == 200 || response.statusCode == 204) {
      final data = response.data;
      if (data is Map && data['activity'] is Map) {
        return MomActivityModel.fromJson(Map<String, dynamic>.from(data['activity'] as Map));
      } else if (data is Map) {
        return MomActivityModel.fromJson(Map<String, dynamic>.from(data));
      }
      throw Exception('Invalid Response Format For Update MOM Point Status');
    } else {
      throw Exception('Failed To Update Action Point (HTTP ${response.statusCode})');
    }
  }
}
