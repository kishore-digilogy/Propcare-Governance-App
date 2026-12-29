import 'dart:convert';
import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/services/location_service.dart';
import '../models/activity_detail_model.dart';
import '../models/activity_site_summary_model.dart';
import '../models/checklist_report_model.dart';
import '../models/site_activity_item_model.dart';

abstract class ActivitiesRemoteDataSource {
  Future<SiteActivitiesResponseModel> getActivities({
    String? view, // 'mine' | 'below' | 'overall'
    String? siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? statusBucket,
    String? role,
    String? zoneId,
    String? clusterId,
    String? clientType,
    String? dueFrom,
    String? dueTo,
    String? kind,
    /// Web Overall Governance flag for Operations / Site Visits (`ops=1`).
    bool ops = false,
    /// Web Overall Governance Compliance taps (`includeTraining=1`).
    bool includeTraining = false,
  });

  Future<ActivitiesBySiteResponseModel> getActivitiesBySite({
    required String view, // 'mine' or 'below'
    String? zoneId,
    String? clusterId,
    String? status,
    String? role,
  });

  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String view, // 'mine' or 'below'
    required String siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? role,
  });

  Future<ActivityDetailModel> getActivityDetail(String activityId);

  Future<ActivityItemDetailModel> completeActivity({
    required String activityId,
    required String visitDate,
    required bool clientMet,
    String? note,
    List<dynamic>? answers,
    List<dynamic>? findings,
    LocationResult? geo,
  });

  Future<ActivityItemDetailModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  });

  Future<ActivityItemDetailModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  });

  Future<ChecklistReportResponseModel> getChecklistBySite({
    int offset = 0,
    int limit = 10,
  });

  Future<SiteChecklistDetailResponseModel> getChecklistDetailBySite(String siteId);

  Future<bool> saveChecklistAnswers({
    required String activityId,
    required List<Map<String, dynamic>> answers,
  });

  Future<bool> sendLocationPing({
    required String activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  });

  Future<List<Map<String, dynamic>>> getLocationTrail(String activityId);

  Future<Map<String, dynamic>> getLocationTrailFull(String activityId);

  Future<List<Map<String, dynamic>>> getMyTracking({bool activeOnly = false});

  Future<List<Map<String, dynamic>>> getLiveTracking({
    bool activeOnly = true,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  });

  Future<Map<String, dynamic>> getLiveTrackingFull({
    bool activeOnly = false,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  });
}

class ActivitiesRemoteDataSourceImpl implements ActivitiesRemoteDataSource {
  final Dio _dio;

  ActivitiesRemoteDataSourceImpl({Dio? dio}) : _dio = dio ?? DioClient.instance;

  @override
  Future<ActivitiesBySiteResponseModel> getActivitiesBySite({
    required String view,
    String? zoneId,
    String? clusterId,
    String? status,
    String? role,
  }) async {
    const path = '/activities/by-site';
    final queryParams = <String, dynamic>{
      'view': view,
    };

    if (zoneId != null && zoneId.isNotEmpty && zoneId != 'ALL') {
      queryParams['zoneId'] = zoneId;
    }
    if (clusterId != null && clusterId.isNotEmpty && clusterId != 'ALL') {
      queryParams['clusterId'] = clusterId;
    }
    if (status != null && status.isNotEmpty && status != 'ALL') {
      queryParams['status'] = status;
    }
    if (role != null && role.isNotEmpty && role != 'ALL') {
      queryParams['role'] = role;
    }

    final response = await _dio.get(
      path,
      queryParameters: queryParams,
    );

    if (response.statusCode == 200 || response.statusCode == 304) {
      final data = response.data;
      if (data is Map<String, dynamic>) {
        return ActivitiesBySiteResponseModel.fromJson(data);
      }
      return const ActivitiesBySiteResponseModel(
        items: [],
        pending: 0,
        completed: 0,
        total: 0,
        view: 'mine',
        myRoleLabel: 'CRRM / Super Admin',
      );
    } else {
      throw Exception('Failed To Load Activities By Site (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<SiteActivitiesResponseModel> getActivities({
    String? view,
    String? siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? statusBucket,
    String? role,
    String? zoneId,
    String? clusterId,
    String? clientType,
    String? dueFrom,
    String? dueTo,
    String? kind,
    bool ops = false,
    bool includeTraining = false,
  }) async {
    const path = '/activities';
    final queryParams = <String, dynamic>{
      'offset': offset,
      'limit': limit,
    };
    if (view != null && view.isNotEmpty) {
      queryParams['view'] = view;
    }
    if (kind != null && kind.isNotEmpty) {
      queryParams['kind'] = kind;
    }
    if (ops) {
      queryParams['ops'] = 1;
    }
    if (includeTraining) {
      queryParams['includeTraining'] = 1;
    }

    if (siteId != null && siteId.isNotEmpty && siteId != 'ALL') {
      queryParams['siteId'] = siteId;
    }
    if (statusBucket != null && statusBucket.isNotEmpty && statusBucket != 'ALL') {
      final bucket = statusBucket.toLowerCase();
      // Governance "Upcoming" label → API statusBucket=pending (all views).
      // Compliance Pending → pending,due (pass through comma buckets).
      queryParams['statusBucket'] =
          (bucket == 'upcoming') ? 'pending' : bucket;
    } else if (status != null && status.isNotEmpty && status != 'ALL') {
      final s = status.toLowerCase();
      // UI-only "Planned" (Compliance) — same as no statusBucket on web.
      if (s == 'planned') {
        // intentionally omit status / statusBucket
      } else {
        final isCommaBucket = s.contains(',');
        final isBucket = isCommaBucket ||
            s == 'pending' ||
            s == 'upcoming' ||
            s == 'completed' ||
            s == 'due' ||
            s == 'overdue' ||
            (kind != null &&
                (kind.contains('MIS') ||
                    kind.contains('MMR') ||
                    kind.contains('RR')));
        if (isBucket) {
          if (s == 'overdue') {
            queryParams['statusBucket'] = 'due';
          } else if (s == 'upcoming') {
            // Web overall Upcoming → statusBucket=pending
            queryParams['statusBucket'] = 'pending';
          } else {
            queryParams['statusBucket'] = s;
          }
        } else {
          queryParams['status'] = status;
        }
      }
    } else if (view == 'overall' && !includeTraining) {
      // Overall Total (no status chip) → pending,completed,due (match web Overall).
      // My / Team Governance (view=mine|below): web omits statusBucket — do not add it.
      // Compliance Planned (includeTraining=1 / status=planned) omits statusBucket.
      queryParams['statusBucket'] = 'pending,completed,due';
    }
    if (role != null && role.isNotEmpty && role != 'ALL') {
      queryParams['role'] = role;
    }
    if (zoneId != null && zoneId.isNotEmpty && zoneId != 'ALL') {
      queryParams['zoneId'] = zoneId;
    }
    if (clusterId != null && clusterId.isNotEmpty && clusterId != 'ALL') {
      queryParams['clusterId'] = clusterId;
    }
    if (clientType != null && clientType.isNotEmpty && clientType != 'ALL') {
      queryParams['clientType'] = clientType;
    }
    if (dueFrom != null && dueFrom.isNotEmpty) {
      queryParams['dueFrom'] = dueFrom;
    }
    if (dueTo != null && dueTo.isNotEmpty) {
      queryParams['dueTo'] = dueTo;
    }

    final response = await _dio.get(
      path,
      queryParameters: queryParams,
    );

    if (response.statusCode == 200 || response.statusCode == 304) {
      final data = response.data;
      if (data is Map<String, dynamic>) {
        return SiteActivitiesResponseModel.fromJson(data);
      }
      return const SiteActivitiesResponseModel(
        items: [],
        total: 0,
        limit: 10,
        offset: 0,
        counts: SiteActivityCountsModel(
          today: 0,
          upcoming: 0,
          pending: 0,
          overdue: 0,
          all: 0,
          scheduled: 0,
          assigned: 0,
          completed: 0,
          summaryOverdue: 0,
          summaryPending: 0,
        ),
        view: 'mine',
        myRole: '',
        myRoleLabel: '',
      );
    } else {
      throw Exception('Failed To Load Activities (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String view,
    required String siteId,
    int offset = 0,
    int limit = 10,
    String? status,
    String? role,
  }) {
    return getActivities(
      view: view,
      siteId: siteId,
      offset: offset,
      limit: limit,
      status: status,
      role: role,
    );
  }

  @override
  Future<ActivityDetailModel> getActivityDetail(String activityId) async {
    final path = '/activities/$activityId';
    final response = await _dio.get(path);

    if (response.statusCode == 200 || response.statusCode == 304) {
      final data = response.data;
      if (data is Map<String, dynamic>) {
        return ActivityDetailModel.fromJson(data);
      } else if (data is Map) {
        return ActivityDetailModel.fromJson(Map<String, dynamic>.from(data));
      }
      throw Exception('Invalid Response Format For Activity Detail');
    } else {
      throw Exception('Failed To Load Activity Detail (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<ActivityItemDetailModel> completeActivity({
    required String activityId,
    required String visitDate,
    required bool clientMet,
    String? note,
    List<dynamic>? answers,
    List<dynamic>? findings,
    LocationResult? geo,
  }) async {
    final path = '/activities/$activityId/complete';

    // Match web complete body:
    // Non-checklist: answers [], findings []
    // Checklist (Cluster Lead): answers[{key,status,remarks}] + findings for ISSUE rows
    // note: "Visit date: …\nClient met: Yes|No\n[Note: …]\nMOM required"
    final userNote =
        (note != null && note.trim().isNotEmpty) ? note.trim() : '';
    final noteLines = <String>[
      'Visit date: $visitDate',
      'Client met: ${clientMet ? 'Yes' : 'No'}',
      if (userNote.isNotEmpty) 'Note: $userNote',
      'MOM required',
    ];

    final payload = <String, dynamic>{
      'answers': answers ?? const <dynamic>[],
      'visitDate': visitDate,
      'note': noteLines.join('\n'),
      'findings': findings ?? const <dynamic>[],
    };

    if (geo != null) {
      payload['geo'] = geo.toJson();
    }

    try {
      final response = await _dio.post(path, data: payload);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = response.data;
        // Server returns { activity, next } — only parse `activity`.
        if (data is Map && data['activity'] is Map) {
          return ActivityItemDetailModel.fromJson(
            Map<String, dynamic>.from(data['activity'] as Map),
          );
        }
        if (data is Map && data['id'] != null) {
          return ActivityItemDetailModel.fromJson(
            Map<String, dynamic>.from(data),
          );
        }
        throw Exception('Invalid Response Format For Activity Complete');
      } else {
        throw Exception(
          'Failed To Complete Activity (HTTP ${response.statusCode})',
        );
      }
    } on DioException {
      // Preserve DioException so UI can show backend `error` / `message` (e.g. 422 geofence).
      rethrow;
    }
  }

  @override
  Future<ActivityItemDetailModel> sendMomEmail({
    required String activityId,
    required Map<String, dynamic> payload,
  }) async {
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
        // Preserve DioException so UI can show backend validation text/details.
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
        return ActivityItemDetailModel.fromJson(
          Map<String, dynamic>.from(data['activity'] as Map),
        );
      }
      if (data is Map && data['id'] != null) {
        return ActivityItemDetailModel.fromJson(
          Map<String, dynamic>.from(data),
        );
      }
      throw Exception('Invalid Response Format For Send MOM Email');
    } else {
      throw Exception('Failed To Send MOM Email (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<ActivityItemDetailModel> updateMomPointStatus({
    required String activityId,
    required String pointId,
    required String status,
  }) async {
    final path = '/activities/$activityId/mom/points/$pointId';
    final response = await _dio.patch(path, data: {'status': status});

    if (response.statusCode == 200 || response.statusCode == 204) {
      final data = response.data;
      if (data is Map && data['activity'] is Map) {
        return ActivityItemDetailModel.fromJson(Map<String, dynamic>.from(data['activity'] as Map));
      } else if (data is Map) {
        return ActivityItemDetailModel.fromJson(Map<String, dynamic>.from(data));
      }
      throw Exception('Invalid Response Format For Update MOM Point Status');
    } else {
      throw Exception('Failed To Update Action Point (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<ChecklistReportResponseModel> getChecklistBySite({
    int offset = 0,
    int limit = 10,
  }) async {
    const path = '/activities/checklist-by-site';
    final response = await _dio.get(
      path,
      queryParameters: {
        'offset': offset,
        'limit': limit,
      },
    );

    if (response.statusCode == 200 || response.statusCode == 304) {
      final data = response.data;
      if (data is Map<String, dynamic>) {
        return ChecklistReportResponseModel.fromJson(data);
      } else if (data is Map) {
        return ChecklistReportResponseModel.fromJson(Map<String, dynamic>.from(data));
      }
      throw Exception('Invalid Response Format For Checklist-By-Site');
    } else {
      throw Exception('Failed To Load Checklist-By-Site (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<SiteChecklistDetailResponseModel> getChecklistDetailBySite(String siteId) async {
    final path = '/activities/checklist-by-site/$siteId';
    final response = await _dio.get(path);

    if (response.statusCode == 200 || response.statusCode == 304) {
      final data = response.data;
      if (data is Map<String, dynamic>) {
        return SiteChecklistDetailResponseModel.fromJson(data);
      } else if (data is Map) {
        return SiteChecklistDetailResponseModel.fromJson(Map<String, dynamic>.from(data));
      }
      throw Exception('Invalid Response Format For Site Checklist Detail');
    } else {
      throw Exception('Failed To Load Site Checklist Detail (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<bool> saveChecklistAnswers({
    required String activityId,
    required List<Map<String, dynamic>> answers,
  }) async {
    final path = '/activities/$activityId/checklist-answers';
    final response = await _dio.patch(
      path,
      data: {
        'answers': answers,
      },
    );

    if (response.statusCode == 200 || response.statusCode == 204) {
      return true;
    } else {
      throw Exception('Failed To Save Checklist Answers (HTTP ${response.statusCode})');
    }
  }

  @override
  Future<bool> sendLocationPing({
    required String activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async {
    final path = '/activities/$activityId/location-pings';
    final freshCapturedAt = (capturedAt.isNotEmpty &&
            DateTime.tryParse(capturedAt) != null &&
            DateTime.now().toUtc().difference(DateTime.parse(capturedAt).toUtc()).inMinutes.abs() < 2)
        ? capturedAt
        : DateTime.now().toUtc().toIso8601String();
    final payload = {
      'geo': {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'capturedAt': freshCapturedAt,
        if (batteryPercent != null) 'batteryPercent': batteryPercent,
      },
    };
    final response = await _dio.post(path, data: payload);
    return response.statusCode == 200 || response.statusCode == 201;
  }

  @override
  Future<List<Map<String, dynamic>>> getLocationTrail(String activityId) async {
    final path = '/activities/$activityId/location-trail';
    final response = await _dio.get(path);
    if (response.data is List) {
      return List<Map<String, dynamic>>.from(
        (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
    } else if (response.data is Map && response.data['trail'] is List) {
      return List<Map<String, dynamic>>.from(
        (response.data['trail'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
    } else if (response.data is Map && response.data['items'] is List) {
      return List<Map<String, dynamic>>.from(
        (response.data['items'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
    }
    return [];
  }

  @override
  Future<Map<String, dynamic>> getLocationTrailFull(String activityId) async {
    final path = '/activities/$activityId/location-trail';
    final response = await _dio.get(path);
    if (response.data is Map) {
      return Map<String, dynamic>.from(response.data as Map);
    }
    return {};
  }

  @override
  Future<List<Map<String, dynamic>>> getMyTracking({bool activeOnly = false}) async {
    final path = '/activities/tracking/mine';
    final response = await _dio.get(
      path,
      queryParameters: activeOnly ? {'active': 'true'} : null,
    );
    if (response.data is List) {
      return List<Map<String, dynamic>>.from(
        (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
    } else if (response.data is Map) {
      final map = Map<String, dynamic>.from(response.data as Map);
      if (map['items'] is List) {
        return List<Map<String, dynamic>>.from(
          (map['items'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
        );
      } else if (map['sessions'] is List) {
        return List<Map<String, dynamic>>.from(
          (map['sessions'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
        );
      } else if (map.containsKey('activity') ||
          map.containsKey('tracking') ||
          map.containsKey('status') ||
          map.containsKey('active') ||
          map.containsKey('type')) {
        return [map];
      }
    }
    return [];
  }

  @override
  Future<List<Map<String, dynamic>>> getLiveTracking({
    bool activeOnly = true,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async {
    final full = await getLiveTrackingFull(
      activeOnly: activeOnly,
      siteId: siteId,
      limit: limit,
      offset: offset,
      date: date,
    );
    if (full['items'] is List) {
      return List<Map<String, dynamic>>.from(
        (full['items'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
    } else if (full['users'] is List) {
      return List<Map<String, dynamic>>.from(
        (full['users'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
    }
    return [];
  }

  @override
  Future<Map<String, dynamic>> getLiveTrackingFull({
    bool activeOnly = false,
    String? siteId,
    int? limit,
    int? offset,
    String? date,
  }) async {
    const path = '/activities/tracking/live';
    final queryParams = <String, dynamic>{
      'active': activeOnly ? 'true' : 'false',
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
      if (date != null && date.isNotEmpty) 'date': date,
      if (siteId != null && siteId.isNotEmpty) 'siteId': siteId,
    };
    final response = await _dio.get(path, queryParameters: queryParams);
    if (response.data is Map<String, dynamic>) {
      return response.data as Map<String, dynamic>;
    } else if (response.data is Map) {
      return Map<String, dynamic>.from(response.data as Map);
    } else if (response.data is List) {
      return {
        'items': List<Map<String, dynamic>>.from(
          (response.data as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
        ),
      };
    }
    return {};
  }
}

