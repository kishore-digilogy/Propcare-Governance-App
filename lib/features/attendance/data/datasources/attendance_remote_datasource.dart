import 'dart:convert';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';

import '../../../../core/network/dio_client.dart';
import '../models/attendance_site_model.dart';
import '../models/site_activity_model.dart';

/// Result of site-based attendance check-in / check-out.
class AttendanceDutyResult {
  final String? sessionId;
  final String? siteId;
  final Map<String, dynamic> raw;

  const AttendanceDutyResult({
    this.sessionId,
    this.siteId,
    this.raw = const {},
  });
}

abstract class AttendanceRemoteDataSource {
  Future<AttendanceBySiteModel> getAttendanceBySite();
  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String siteId,
    int limit = 100,
    int offset = 0,
  });
  Future<ActivityVisitModel> markAttendance({
    required String activityId,
    required String type, // 'checkin' | 'checkout'
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  });

  /// POST /attendance/checkin — `{ geo, siteId? }` (siteId optional UUID).
  Future<AttendanceDutyResult> dutyCheckIn({
    String? siteId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  });

  /// POST /attendance/checkout — `{ geo }` only.
  Future<AttendanceDutyResult> dutyCheckOut({
    String? siteId,
    String? sessionId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  });

  /// POST /attendance/pings — `{ geo }` only.
  Future<void> dutyPing({
    String? siteId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  });

  /// GET /attendance/active — current open daily-duty session(s).
  Future<Map<String, dynamic>> getActiveAttendance();

  /// GET /attendance/mine/trail — optional `?date=yyyy-MM-dd`.
  Future<Map<String, dynamic>> getMineTrail({String? date});
}

class AttendanceRemoteDataSourceImpl implements AttendanceRemoteDataSource {
  final Dio _dio;

  AttendanceRemoteDataSourceImpl({Dio? dio}) : _dio = dio ?? DioClient.instance;

  @override
  Future<AttendanceBySiteModel> getAttendanceBySite() async {
    const path = '/activities/attendance-by-site';
    final fullUrl = '${_dio.options.baseUrl}$path';

    developer.log('🌐 Attendance API call → $fullUrl', name: 'Attendance');

    try {
      final response = await _dio.get(
        path,
        options: Options(
          headers: const {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        ),
      );

      developer.log(
        '✅ Attendance response [${response.statusCode}]\n${response.data}',
        name: 'Attendance',
      );

      if (response.data is Map<String, dynamic>) {
        return AttendanceBySiteModel.fromJson(
          response.data as Map<String, dynamic>,
        );
      }

      return AttendanceBySiteModel.empty;
    } on DioException catch (e) {
      developer.log('❌ Attendance API error: ${e.message}', name: 'Attendance');
      rethrow;
    } catch (e) {
      developer.log('❌ Attendance unexpected error: $e', name: 'Attendance');
      rethrow;
    }
  }

  @override
  Future<SiteActivitiesResponseModel> getSiteActivities({
    required String siteId,
    int limit = 100,
    int offset = 0,
  }) async {
    const path = '/activities';
    final queryParams = {
      'kind': 'GOVERNANCE',
      'siteId': siteId,
      'limit': limit,
      'offset': offset,
    };
    final fullUrl = '${_dio.options.baseUrl}$path?$queryParams';

    developer.log('🌐 Site Activities API call → $fullUrl', name: 'Attendance');

    try {
      final response = await _dio.get(
        path,
        queryParameters: queryParams,
        options: Options(
          headers: const {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        ),
      );

      developer.log(
        '✅ Site Activities response [${response.statusCode}]\n${response.data}',
        name: 'Attendance',
      );

      if (response.data is Map) {
        return SiteActivitiesResponseModel.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
      } else if (response.data is String && (response.data as String).isNotEmpty) {
        final decoded = jsonDecode(response.data as String);
        if (decoded is Map) {
          return SiteActivitiesResponseModel.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }

      return SiteActivitiesResponseModel.empty;
    } on DioException catch (e) {
      developer.log(
        '❌ Site Activities API error: ${e.message}',
        name: 'Attendance',
      );
      rethrow;
    } catch (e) {
      developer.log(
        '❌ Site Activities unexpected error: $e',
        name: 'Attendance',
      );
      rethrow;
    }
  }

  @override
  Future<ActivityVisitModel> markAttendance({
    required String activityId,
    required String type,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async {
    final path = '/activities/$activityId/attendance';
    // Ensure capturedAt is strictly fresh (now) so the server never returns "GPS position is stale; capture a new position"
    final freshCapturedAt = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'type': type,
      'geo': {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'capturedAt': freshCapturedAt,
        if (batteryPercent != null) 'batteryPercent': batteryPercent,
      },
    };

    final fullUrl = '${_dio.options.baseUrl}$path';
    developer.log(
      '🌐 Mark Attendance API call → $fullUrl with payload: $payload',
      name: 'Attendance',
    );

    try {
      final isCheckInType = type.toLowerCase() == 'checkin';
      final response = await _dio.post(
        path,
        data: payload,
        options: Options(
          headers: const {
            'Content-Type': 'application/json',
          },
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 400) || (isCheckInType && status == 409)),
        ),
      );

      developer.log(
        '✅ Mark Attendance response [${response.statusCode}]\n${response.data}',
        name: 'Attendance',
      );

      // If server returned 409 Conflict, extract the server error message and throw
      if (response.statusCode == 409 ||
          (response.data is Map && (response.data as Map)['error'] != null)) {
        final errorMsg = (response.data as Map)['error']?.toString() ??
            (type.toLowerCase() == 'checkin' ? 'Already checked in' : 'Already checked out');
        developer.log('⚠️ Attendance 409 Conflict: $errorMsg', name: 'Attendance');
        throw Exception(errorMsg);
      }

      if (response.data is Map) {
        final map = Map<String, dynamic>.from(response.data as Map);
        final activityData = map['activity'] is Map
            ? Map<String, dynamic>.from(map['activity'] as Map)
            : (map['item'] is Map
                ? Map<String, dynamic>.from(map['item'] as Map)
                : map);
        return ActivityVisitModel.fromJson(activityData);
      }

      throw Exception('Invalid response format from attendance API');
    } on DioException catch (e) {
      developer.log('❌ Mark Attendance API error: ${e.message}', name: 'Attendance');
      final respData = e.response?.data;
      final msg = respData is Map && respData['error'] != null
          ? respData['error'].toString()
          : (respData is Map && respData['message'] != null
              ? respData['message'].toString()
              : (e.message ?? 'Failed to submit attendance'));
      throw Exception(msg);
    } catch (e) {
      developer.log('❌ Mark Attendance unexpected error: $e', name: 'Attendance');
      rethrow;
    }
  }

  Map<String, dynamic> _geoPayload({
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) {
    final at = capturedAt.trim().isNotEmpty
        ? capturedAt
        : DateTime.now().toUtc().toIso8601String();
    return {
      'latitude': latitude,
      'longitude': longitude,
      'accuracy': accuracy,
      'capturedAt': at,
      if (batteryPercent != null) 'batteryPercent': batteryPercent,
    };
  }

  AttendanceDutyResult _parseDutyResult(
    dynamic data, {
    String? fallbackSiteId,
  }) {
    if (data is! Map) {
      return AttendanceDutyResult(siteId: fallbackSiteId);
    }
    final map = Map<String, dynamic>.from(data);
    final nested = map['session'] is Map
        ? Map<String, dynamic>.from(map['session'] as Map)
        : (map['item'] is Map
            ? Map<String, dynamic>.from(map['item'] as Map)
            : (map['attendance'] is Map
                ? Map<String, dynamic>.from(map['attendance'] as Map)
                : map));
    final sessionId = nested['sessionId']?.toString() ??
        map['sessionId']?.toString() ??
        nested['id']?.toString() ??
        map['id']?.toString();
    final siteId = nested['siteId']?.toString() ??
        map['siteId']?.toString() ??
        fallbackSiteId;
    return AttendanceDutyResult(
      sessionId: (sessionId != null && sessionId.isNotEmpty) ? sessionId : null,
      siteId: (siteId != null && siteId.isNotEmpty) ? siteId : null,
      raw: map,
    );
  }

  @override
  Future<AttendanceDutyResult> dutyCheckIn({
    String? siteId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async {
    const path = '/attendance/checkin';
    final payload = <String, dynamic>{
      if (siteId != null && siteId.isNotEmpty) 'siteId': siteId,
      'geo': _geoPayload(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        capturedAt: capturedAt,
        batteryPercent: batteryPercent,
      ),
    };

    developer.log(
      '🌐 Duty Check-In → ${_dio.options.baseUrl}$path payload: $payload',
      name: 'Attendance',
    );

    try {
      final response = await _dio.post(
        path,
        data: payload,
        options: Options(
          headers: const {'Content-Type': 'application/json'},
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 400) || status == 409),
        ),
      );

      if (response.statusCode == 409 ||
          (response.data is Map && (response.data as Map)['error'] != null)) {
        final errorMsg = (response.data as Map)['error']?.toString() ??
            'Already checked in';
        throw Exception(errorMsg);
      }

      return _parseDutyResult(response.data, fallbackSiteId: siteId);
    } on DioException catch (e) {
      final respData = e.response?.data;
      final msg = respData is Map && respData['error'] != null
          ? respData['error'].toString()
          : (respData is Map && respData['message'] != null
              ? respData['message'].toString()
              : (e.message ?? 'Failed to check in'));
      throw Exception(msg);
    }
  }

  @override
  Future<AttendanceDutyResult> dutyCheckOut({
    String? siteId,
    String? sessionId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async {
    const path = '/attendance/checkout';
    // New API: checkout body is `{ geo }` only (session resolved server-side).
    final payload = <String, dynamic>{
      'geo': _geoPayload(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        capturedAt: capturedAt,
        batteryPercent: batteryPercent,
      ),
    };

    developer.log(
      '🌐 Duty Check-Out → ${_dio.options.baseUrl}$path payload: $payload',
      name: 'Attendance',
    );

    try {
      final response = await _dio.post(
        path,
        data: payload,
        options: Options(
          headers: const {'Content-Type': 'application/json'},
        ),
      );
      return _parseDutyResult(response.data, fallbackSiteId: siteId);
    } on DioException catch (e) {
      final respData = e.response?.data;
      final msg = respData is Map && respData['error'] != null
          ? respData['error'].toString()
          : (respData is Map && respData['message'] != null
              ? respData['message'].toString()
              : (e.message ?? 'Failed to check out'));
      throw Exception(msg);
    }
  }

  @override
  Future<void> dutyPing({
    String? siteId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
  }) async {
    const path = '/attendance/pings';
    // New API: pings body is `{ geo }` only.
    final payload = <String, dynamic>{
      'geo': _geoPayload(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        capturedAt: capturedAt,
        batteryPercent: batteryPercent,
      ),
    };

    await _dio.post(
      path,
      data: payload,
      options: Options(
        headers: const {'Content-Type': 'application/json'},
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> getActiveAttendance() async {
    const path = '/attendance/active';
    developer.log(
      '🌐 Active Attendance → ${_dio.options.baseUrl}$path',
      name: 'Attendance',
    );
    try {
      final response = await _dio.get(
        path,
        options: Options(
          headers: const {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        ),
      );
      return _normalizeAttendancePayload(response.data);
    } on DioException catch (e) {
      final respData = e.response?.data;
      final msg = respData is Map && respData['error'] != null
          ? respData['error'].toString()
          : (respData is Map && respData['message'] != null
              ? respData['message'].toString()
              : (e.message ?? 'Failed to load active attendance'));
      throw Exception(msg);
    }
  }

  @override
  Future<Map<String, dynamic>> getMineTrail({String? date}) async {
    const path = '/attendance/mine/trail';
    final query = <String, dynamic>{};
    if (date != null && date.isNotEmpty) query['date'] = date;

    developer.log(
      '🌐 Mine Trail → ${_dio.options.baseUrl}$path'
      '${query.isEmpty ? '' : '?${query.entries.map((e) => '${e.key}=${e.value}').join('&')}'}',
      name: 'Attendance',
    );

    try {
      final response = await _dio.get(
        path,
        queryParameters: query.isEmpty ? null : query,
        options: Options(
          headers: const {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        ),
      );
      return _normalizeAttendancePayload(response.data);
    } on DioException catch (e) {
      final respData = e.response?.data;
      final msg = respData is Map && respData['error'] != null
          ? respData['error'].toString()
          : (respData is Map && respData['message'] != null
              ? respData['message'].toString()
              : (e.message ?? 'Failed to load attendance trail'));
      throw Exception(msg);
    }
  }

  bool _isPingRow(Map<dynamic, dynamic> m) {
    final hasLat = m.containsKey('latitude') || m.containsKey('lat');
    final hasMeta =
        m.containsKey('source') || m.containsKey('accuracy') || m.containsKey('capturedAt');
    final looksLikeSessionRow =
        m.containsKey('userName') || m.containsKey('title') || m.containsKey('checkInAt');
    return hasLat && hasMeta && !looksLikeSessionRow;
  }

  /// Accepts a session map, list of sessions, or `{ items|sessions: [...] }`.
  Map<String, dynamic> _normalizeAttendancePayload(dynamic data) {
    if (data is List) {
      return {
        'items': data,
        'total': data.length,
      };
    }
    if (data is! Map) {
      return {'items': <dynamic>[], 'total': 0};
    }
    final map = Map<String, dynamic>.from(data);

    if (map['sessions'] is List && map['items'] is! List) {
      map['items'] = map['sessions'];
    }

    final looksLikeSession = map['sessionId'] != null ||
        (map['userId'] != null &&
            (map['checkInAt'] != null ||
                map['tracking'] is Map ||
                map['title'] != null));

    if (looksLikeSession) {
      final nested = map['items'];
      if (nested is List && nested.isNotEmpty) {
        final first = nested.first;
        if (first is Map && _isPingRow(first)) {
          // Nested `items` are GPS pings — promote this object as the session list.
          return {
            'items': [map],
            'total': 1,
            'session': map,
            'trailItems': nested,
          };
        }
      } else if (nested is! List) {
        return {
          'items': [map],
          'total': 1,
          'session': map,
        };
      } else {
        // Empty ping list on a session object.
        return {
          'items': [map],
          'total': 1,
          'session': map,
          'trailItems': nested,
        };
      }
    }

    if (map['items'] is! List) {
      map['items'] = <dynamic>[];
    }
    map['total'] ??= (map['items'] as List).length;
    return map;
  }
}

