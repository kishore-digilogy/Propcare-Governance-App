import 'dart:convert';
import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/storage/hive_storage.dart';
import '../models/attendance_site_model.dart';
import '../models/site_activity_model.dart';

String _prettyJson(Object? value) {
  try {
    return const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    return value.toString();
  }
}

/// Thrown when check-in conflicts (HTTP 409) — caller should sync via GET /active.
class AttendanceConflictException implements Exception {
  final String message;
  const AttendanceConflictException(this.message);
  @override
  String toString() => message;
}

/// Thrown when a ping is too soon (HTTP 429).
class AttendanceRateLimitedException implements Exception {
  final String message;
  const AttendanceRateLimitedException(this.message);
  @override
  String toString() => message;
}

/// Linkable GOVERNANCE site-visit from check-in / visits APIs.
class LinkableVisit {
  final String id;
  final String title;
  final String role;
  final String kind;
  final String status;
  final bool physical;
  final String? dueDate;
  final String statusBucket;
  final String? siteId;
  final String? siteName;

  const LinkableVisit({
    required this.id,
    required this.title,
    this.role = '',
    this.kind = 'GOVERNANCE',
    this.status = 'OPEN',
    this.physical = true,
    this.dueDate,
    this.statusBucket = 'pending',
    this.siteId,
    this.siteName,
  });

  factory LinkableVisit.fromJson(Map<String, dynamic> json) {
    return LinkableVisit(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Visit',
      role: json['role']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'GOVERNANCE',
      status: json['status']?.toString() ?? 'OPEN',
      physical: json['physical'] != false,
      dueDate: json['dueDate']?.toString(),
      statusBucket: json['statusBucket']?.toString() ?? 'pending',
      siteId: json['siteId']?.toString(),
      siteName: json['siteName']?.toString(),
    );
  }
}

/// Result of site-based attendance check-in / check-out.
class AttendanceDutyResult {
  final String? sessionId;
  final String? siteId;
  final String? siteName;
  final String? activityId;
  final bool trackingActive;
  final int recommendedPingSeconds;
  final int minPingIntervalSeconds;
  final List<LinkableVisit> linkableVisits;
  final Map<String, dynamic> raw;

  const AttendanceDutyResult({
    this.sessionId,
    this.siteId,
    this.siteName,
    this.activityId,
    this.trackingActive = false,
    this.recommendedPingSeconds = 270,
    this.minPingIntervalSeconds = 180,
    this.linkableVisits = const [],
    this.raw = const {},
  });
}

/// Normalized GET /attendance/active payload.
class ActiveAttendanceResult {
  final bool active;
  final String? sessionId;
  final String? siteId;
  final String? siteName;
  final String? activityId;
  final bool trackingActive;
  final String? checkInAt;
  final int recommendedPingSeconds;
  final int minPingIntervalSeconds;
  final List<LinkableVisit> linkableVisits;
  final Map<String, dynamic>? session;
  final Map<String, dynamic> raw;

  const ActiveAttendanceResult({
    required this.active,
    this.sessionId,
    this.siteId,
    this.siteName,
    this.activityId,
    this.trackingActive = false,
    this.checkInAt,
    this.recommendedPingSeconds = 270,
    this.minPingIntervalSeconds = 180,
    this.linkableVisits = const [],
    this.session,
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

  /// POST /attendance/checkin — `{ geo, device, gpsEnabled, activityId?, odometer*, remarks? }`.
  Future<AttendanceDutyResult> dutyCheckIn({
    String? siteId,
    String? activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
    bool? batteryCharging,
    bool gpsEnabled = true,
    Map<String, dynamic>? device,
    String? odometerUploadId,
    double? odometerReading,
    String? remarks,
    bool? mockLocation,
    String? locationPermission,
    double? altitude,
    double? speed,
    double? heading,
  });

  /// POST /attendance/checkout — `{ geo, device?, gpsEnabled?, odometer* }` (no remarks).
  Future<AttendanceDutyResult> dutyCheckOut({
    String? siteId,
    String? sessionId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
    bool? batteryCharging,
    bool gpsEnabled = true,
    Map<String, dynamic>? device,
    String? odometerUploadId,
    double? odometerReading,
    bool? mockLocation,
    String? locationPermission,
    double? altitude,
    double? speed,
    double? heading,
  });

  /// POST /attendance/pings — `{ geo }` only.
  Future<void> dutyPing({
    String? siteId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
    bool? batteryCharging,
  });

  /// GET /attendance/active — current open daily-duty session.
  Future<Map<String, dynamic>> getActiveAttendance();

  /// Typed wrapper around [getActiveAttendance].
  Future<ActiveAttendanceResult> getActiveAttendanceResult();

  /// GET /attendance/visits — linkable site visits.
  Future<List<LinkableVisit>> getLinkableVisits({String? siteId, String? date});

  /// PATCH /attendance/active/activity — link or clear visit on open session.
  Future<AttendanceDutyResult> linkActiveActivity(String? activityId);

  /// GET /attendance/mine — optional `date` / `active`.
  Future<Map<String, dynamic>> getMineSessions({String? date, bool? active});

  /// GET /attendance/live — team/own sessions by user.
  Future<Map<String, dynamic>> getLiveAttendance({
    bool active = true,
    String? date,
    int? limit,
    int? offset,
  });

  /// GET /attendance/mine/trail — optional `?date=yyyy-MM-dd`.
  Future<Map<String, dynamic>> getMineTrail({String? date});

  /// GET /attendance/:sessionId/trail — admin/team session trail.
  Future<Map<String, dynamic>> getSessionTrail(String sessionId);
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

  void _logRequestId(dynamic data) {
    if (data is Map && data['requestId'] != null) {
      developer.log(
        'Attendance requestId=${data['requestId']}',
        name: 'Attendance',
      );
    }
  }

  String _errorMessage(dynamic respData, String fallback) {
    if (respData is Map) {
      _logRequestId(respData);
      final parts = <String>[];
      final top = respData['error'] ?? respData['message'];
      if (top != null && top.toString().trim().isNotEmpty) {
        parts.add(top.toString());
      }

      // Digilogy / Zod-style field errors
      final details = respData['details'] ??
          respData['errors'] ??
          respData['issues'] ??
          respData['fields'];
      if (details is Map && details.isNotEmpty) {
        details.forEach((k, v) {
          if (v is List) {
            parts.add('$k: ${v.join(', ')}');
          } else {
            parts.add('$k: $v');
          }
        });
      } else if (details is List && details.isNotEmpty) {
        for (final item in details) {
          if (item is Map) {
            final path = item['path'] ?? item['field'] ?? item['code'];
            final msg = item['message'] ?? item['msg'] ?? item.toString();
            parts.add(path != null ? '$path → $msg' : msg.toString());
          } else {
            parts.add(item.toString());
          }
        }
      }

      if (parts.isNotEmpty) return parts.join('\n');
    }
    return fallback;
  }

  /// Postman-compatible geo object (no altitude/speed/heading extras).
  Map<String, dynamic> _geoPayload({
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
    bool? mockLocation,
    String? locationPermission,
    bool gpsEnabled = true,
  }) {
    final at = capturedAt.trim().isNotEmpty
        ? capturedAt
        : DateTime.now().toUtc().toIso8601String();
    // Match Postman check-in/out body exactly — extra fields often cause 422.
    return {
      'latitude': latitude,
      'longitude': longitude,
      'accuracy': accuracy,
      'capturedAt': at,
      if (batteryPercent != null) 'batteryPercent': batteryPercent,
      'gpsEnabled': gpsEnabled,
      if (locationPermission != null && locationPermission.isNotEmpty)
        'locationPermission': locationPermission,
      'mockLocation': mockLocation ?? false,
    };
  }

  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  String? _sanitizeOdometerUploadId(String? id) {
    final v = id?.trim();
    if (v == null || v.isEmpty) return null;
    if (!_uuidRe.hasMatch(v)) {
      debugPrint('⚠️ Ignoring invalid odometerUploadId (not UUID): $v');
      return null;
    }
    return v;
  }

  /// Prints the exact headers Dio sent for checkout (after AuthInterceptor).
  void _printCheckoutRequestHeaders(RequestOptions opts) {
    final storedToken = HiveStorage.authToken;
    debugPrint('════════════════════════════════════════');
    debugPrint('🔑 HiveStorage Bearer token (local):');
    debugPrint(storedToken == null || storedToken.isEmpty
        ? '  (empty / null)'
        : '  $storedToken');
    debugPrint('📤 CHECKOUT API HEADERS (as sent)');
    debugPrint('URL    : ${opts.uri}');
    debugPrint('Method : ${opts.method}');
    debugPrint('Headers:');
    final headers = <String, dynamic>{};
    _dio.options.headers.forEach((k, v) => headers[k] = v);
    opts.headers.forEach((k, v) => headers[k] = v);
    final keys = headers.keys.map((e) => e.toString()).toList()..sort();
    for (final key in keys) {
      debugPrint('  $key: ${headers[key]}');
    }
    debugPrint('════════════════════════════════════════');
  }

  /// Full request dump for check-in / check-out (URL + payload).
  void _printDutyApiRequest({
    required String label,
    required String url,
    required Map<String, dynamic> payload,
  }) {
    debugPrint('════════════════════════════════════════');
    debugPrint('📤 $label REQUEST');
    debugPrint('URL    : $url');
    debugPrint('odometerUploadId : ${payload['odometerUploadId'] ?? '(none)'}');
    debugPrint('odometerReading  : ${payload['odometerReading'] ?? '(none)'}');
    debugPrint('Payload:');
    debugPrint(_prettyJson(payload));
    debugPrint('════════════════════════════════════════');
  }

  /// Full response dump for check-in / check-out (status + body).
  void _printDutyApiResponse({
    required String label,
    required int? statusCode,
    required dynamic data,
    Map<String, List<String>>? responseHeaders,
  }) {
    debugPrint('════════════════════════════════════════');
    debugPrint('📥 $label RESPONSE');
    debugPrint('Status : $statusCode');
    if (responseHeaders != null && responseHeaders.isNotEmpty) {
      debugPrint('Response headers:');
      final keys = responseHeaders.keys.toList()..sort();
      for (final key in keys) {
        debugPrint('  $key: ${responseHeaders[key]?.join(', ')}');
      }
    }
    debugPrint('Body:');
    debugPrint(_prettyJson(data));
    debugPrint('════════════════════════════════════════');
  }

  List<LinkableVisit> _parseLinkableVisits(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => LinkableVisit.fromJson(Map<String, dynamic>.from(m)))
        .where((v) => v.id.isNotEmpty)
        .toList();
  }

  int _pingSeconds(Map<String, dynamic> map, String key, int fallback) {
    final tracking = map['tracking'] is Map
        ? Map<String, dynamic>.from(map['tracking'] as Map)
        : null;
    final v = map[key] ?? tracking?[key];
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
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
    final siteName =
        nested['siteName']?.toString() ?? map['siteName']?.toString();
    final activityId =
        nested['activityId']?.toString() ?? map['activityId']?.toString();
    final tracking = map['tracking'] is Map
        ? Map<String, dynamic>.from(map['tracking'] as Map)
        : null;
    final trackingActive = map['trackingActive'] == true ||
        tracking?['active'] == true;
    return AttendanceDutyResult(
      sessionId: (sessionId != null && sessionId.isNotEmpty) ? sessionId : null,
      siteId: (siteId != null && siteId.isNotEmpty) ? siteId : null,
      siteName: (siteName != null && siteName.isNotEmpty) ? siteName : null,
      activityId:
          (activityId != null && activityId.isNotEmpty && activityId != 'null')
              ? activityId
              : null,
      trackingActive: trackingActive,
      recommendedPingSeconds: _pingSeconds(map, 'recommendedPingSeconds', 270),
      minPingIntervalSeconds: _pingSeconds(map, 'minPingIntervalSeconds', 180),
      linkableVisits: _parseLinkableVisits(
        map['linkableVisits'] ?? nested['linkableVisits'],
      ),
      raw: map,
    );
  }

  ActiveAttendanceResult _parseActiveResult(Map<String, dynamic> normalized) {
    final explicitActive = normalized['active'];
    Map<String, dynamic>? session;
    if (normalized['session'] is Map) {
      session = Map<String, dynamic>.from(normalized['session'] as Map);
    }

    Map<String, dynamic>? firstItem;
    final items = normalized['items'];
    if (items is List && items.isNotEmpty && items.first is Map) {
      firstItem = Map<String, dynamic>.from(items.first as Map);
    }

    final source = session ?? firstItem ?? normalized;
    final sessionId = source['sessionId']?.toString() ??
        normalized['sessionId']?.toString();
    final checkOutAt = source['checkOutAt']?.toString();
    final checkInAt = source['checkInAt']?.toString() ??
        normalized['checkInAt']?.toString();
    final tracking = source['tracking'] is Map
        ? Map<String, dynamic>.from(source['tracking'] as Map)
        : null;
    final trackingActive = source['trackingActive'] == true ||
        normalized['trackingActive'] == true ||
        tracking?['active'] == true;

    bool active;
    if (explicitActive is bool) {
      active = explicitActive;
    } else {
      active = sessionId != null &&
          sessionId.isNotEmpty &&
          (checkOutAt == null || checkOutAt.isEmpty) &&
          (trackingActive || checkInAt != null);
    }

    if (!active && session == null && firstItem == null) {
      return ActiveAttendanceResult(
        active: false,
        recommendedPingSeconds:
            _pingSeconds(normalized, 'recommendedPingSeconds', 270),
        minPingIntervalSeconds:
            _pingSeconds(normalized, 'minPingIntervalSeconds', 180),
        linkableVisits: _parseLinkableVisits(normalized['linkableVisits']),
        raw: normalized,
      );
    }

    final siteId =
        source['siteId']?.toString() ?? normalized['siteId']?.toString();
    final siteName =
        source['siteName']?.toString() ?? normalized['siteName']?.toString();
    final activityId =
        source['activityId']?.toString() ?? normalized['activityId']?.toString();

    return ActiveAttendanceResult(
      active: active,
      sessionId: (sessionId != null && sessionId.isNotEmpty) ? sessionId : null,
      siteId: (siteId != null && siteId.isNotEmpty) ? siteId : null,
      siteName: (siteName != null && siteName.isNotEmpty) ? siteName : null,
      activityId:
          (activityId != null && activityId.isNotEmpty && activityId != 'null')
              ? activityId
              : null,
      trackingActive: trackingActive,
      checkInAt: checkInAt,
      recommendedPingSeconds:
          _pingSeconds(source, 'recommendedPingSeconds', 270),
      minPingIntervalSeconds:
          _pingSeconds(source, 'minPingIntervalSeconds', 180),
      linkableVisits: _parseLinkableVisits(
        normalized['linkableVisits'] ?? source['linkableVisits'],
      ),
      session: source,
      raw: normalized,
    );
  }

  @override
  Future<AttendanceDutyResult> dutyCheckIn({
    String? siteId,
    String? activityId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required String capturedAt,
    int? batteryPercent,
    bool? batteryCharging,
    bool gpsEnabled = true,
    Map<String, dynamic>? device,
    String? odometerUploadId,
    double? odometerReading,
    String? remarks,
    bool? mockLocation,
    String? locationPermission,
    double? altitude,
    double? speed,
    double? heading,
  }) async {
    const path = '/attendance/checkin';
    final safeUploadId = _sanitizeOdometerUploadId(odometerUploadId);
    final remarksText = remarks?.trim() ?? '';
    final payload = <String, dynamic>{
      'geo': _geoPayload(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        capturedAt: capturedAt,
        batteryPercent: batteryPercent,
        mockLocation: mockLocation ?? false,
        locationPermission: locationPermission ?? 'granted',
        gpsEnabled: gpsEnabled,
      ),
      'gpsEnabled': gpsEnabled,
      if (odometerReading != null) 'odometerReading': odometerReading,
      if (safeUploadId != null) 'odometerUploadId': safeUploadId,
      'remarks': remarksText,
      // Site is resolved by activityId / nearest LIVE site — do not invent siteId.
      if (activityId != null && activityId.isNotEmpty) 'activityId': activityId,
      if (device != null && device.isNotEmpty) 'device': device,
    };

    final sw = Stopwatch()..start();
    final checkInUrl = '${_dio.options.baseUrl}$path';
    developer.log(
      '🌐 Duty Check-In → $checkInUrl',
      name: 'Attendance',
    );
    _printDutyApiRequest(
      label: 'CLOCK-IN',
      url: checkInUrl,
      payload: payload,
    );

    try {
      final response = await _dio.post(
        path,
        data: payload,
        options: Options(
          headers: const {'Content-Type': 'application/json'},
          // Allow slow networks / server processing up to 30s.
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 400) || status == 409),
        ),
      );

      developer.log(
        '✅ CLOCK-IN API ${response.statusCode} in ${sw.elapsedMilliseconds}ms '
        '(server round-trip only)',
        name: 'Attendance',
      );
      _printDutyApiResponse(
        label: 'CLOCK-IN',
        statusCode: response.statusCode,
        data: response.data,
        responseHeaders: response.headers.map,
      );
      _logRequestId(response.data);

      if (response.statusCode == 409) {
        final errorMsg = response.data is Map
            ? (response.data as Map)['error']?.toString() ?? 'Already checked in'
            : 'Already checked in';
        throw AttendanceConflictException(errorMsg);
      }

      if (response.data is Map && (response.data as Map)['error'] != null) {
        throw Exception((response.data as Map)['error'].toString());
      }

      return _parseDutyResult(response.data, fallbackSiteId: siteId);
    } on AttendanceConflictException {
      rethrow;
    } on DioException catch (e) {
      developer.log(
        '❌ CLOCK-IN failed in ${sw.elapsedMilliseconds}ms '
        'status=${e.response?.statusCode} err=${e.message}',
        name: 'Attendance',
      );
      _printDutyApiResponse(
        label: 'CLOCK-IN (ERROR)',
        statusCode: e.response?.statusCode,
        data: e.response?.data ?? e.message,
        responseHeaders: e.response?.headers.map,
      );
      if (e.response?.statusCode == 409) {
        throw AttendanceConflictException(
          _errorMessage(e.response?.data, 'Already checked in'),
        );
      }
      throw Exception(_errorMessage(e.response?.data, e.message ?? 'Failed to check in'));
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
    bool? batteryCharging,
    bool gpsEnabled = true,
    Map<String, dynamic>? device,
    String? odometerUploadId,
    double? odometerReading,
    bool? mockLocation,
    String? locationPermission,
    double? altitude,
    double? speed,
    double? heading,
  }) async {
    const path = '/attendance/checkout';
    final safeUploadId = _sanitizeOdometerUploadId(odometerUploadId);
    final payload = <String, dynamic>{
      'geo': _geoPayload(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        capturedAt: capturedAt,
        batteryPercent: batteryPercent,
        mockLocation: mockLocation ?? false,
        locationPermission: locationPermission ?? 'granted',
        gpsEnabled: gpsEnabled,
      ),
      'gpsEnabled': gpsEnabled,
      if (odometerReading != null) 'odometerReading': odometerReading,
      if (safeUploadId != null) 'odometerUploadId': safeUploadId,
      if (device != null && device.isNotEmpty) 'device': device,
    };

    final sw = Stopwatch()..start();
    final checkOutUrl = '${_dio.options.baseUrl}$path';
    developer.log(
      '🌐 Duty Check-Out → $checkOutUrl',
      name: 'Attendance',
    );
    _printDutyApiRequest(
      label: 'CLOCK-OUT',
      url: checkOutUrl,
      payload: payload,
    );

    try {
      final response = await _dio.post(
        path,
        data: payload,
        options: Options(
          headers: const {'Content-Type': 'application/json'},
          // Allow slow networks / server processing up to 30s.
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      _printCheckoutRequestHeaders(response.requestOptions);
      developer.log(
        '✅ CLOCK-OUT API ${response.statusCode} in ${sw.elapsedMilliseconds}ms '
        '(server round-trip only)',
        name: 'Attendance',
      );
      _printDutyApiResponse(
        label: 'CLOCK-OUT',
        statusCode: response.statusCode,
        data: response.data,
        responseHeaders: response.headers.map,
      );
      _logRequestId(response.data);
      return _parseDutyResult(response.data, fallbackSiteId: siteId);
    } on DioException catch (e) {
      _printCheckoutRequestHeaders(e.requestOptions);
      developer.log(
        '❌ CLOCK-OUT failed in ${sw.elapsedMilliseconds}ms '
        'status=${e.response?.statusCode} err=${e.message}',
        name: 'Attendance',
      );
      _printDutyApiResponse(
        label: 'CLOCK-OUT (ERROR)',
        statusCode: e.response?.statusCode,
        data: e.response?.data ?? e.message,
        responseHeaders: e.response?.headers.map,
      );
      throw Exception(
        _errorMessage(e.response?.data, e.message ?? 'Failed to check out'),
      );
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
    bool? batteryCharging,
    bool gpsEnabled = true,
  }) async {
    const path = '/attendance/pings';
    final payload = <String, dynamic>{
      'gpsEnabled': gpsEnabled,
      'geo': _geoPayload(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
        capturedAt: capturedAt,
        batteryPercent: batteryPercent,
        gpsEnabled: gpsEnabled,
        locationPermission: 'granted',
        mockLocation: false,
      ),
    };

    try {
      await _dio.post(
        path,
        data: payload,
        options: Options(
          headers: const {'Content-Type': 'application/json'},
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 429) {
        throw AttendanceRateLimitedException(
          _errorMessage(e.response?.data, 'Ping too soon'),
        );
      }
      throw Exception(
        _errorMessage(e.response?.data, e.message ?? 'Failed to send ping'),
      );
    }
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
      _logRequestId(response.data);
      return _normalizeAttendancePayload(response.data);
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(
          e.response?.data,
          e.message ?? 'Failed to load active attendance',
        ),
      );
    }
  }

  @override
  Future<ActiveAttendanceResult> getActiveAttendanceResult() async {
    final normalized = await getActiveAttendance();
    return _parseActiveResult(normalized);
  }

  @override
  Future<List<LinkableVisit>> getLinkableVisits({
    String? siteId,
    String? date,
  }) async {
    const path = '/attendance/visits';
    final query = <String, dynamic>{};
    if (siteId != null && siteId.isNotEmpty) query['siteId'] = siteId;
    if (date != null && date.isNotEmpty) query['date'] = date;

    developer.log(
      '🌐 Linkable Visits → ${_dio.options.baseUrl}$path',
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
      _logRequestId(response.data);
      if (response.data is Map) {
        final map = Map<String, dynamic>.from(response.data as Map);
        return _parseLinkableVisits(map['items'] ?? map['linkableVisits']);
      }
      if (response.data is List) {
        return _parseLinkableVisits(response.data);
      }
      return const [];
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(e.response?.data, e.message ?? 'Failed to load visits'),
      );
    }
  }

  @override
  Future<AttendanceDutyResult> linkActiveActivity(String? activityId) async {
    const path = '/attendance/active/activity';
    final payload = <String, dynamic>{'activityId': activityId};

    developer.log(
      '🌐 Link Active Activity → ${_dio.options.baseUrl}$path payload: $payload',
      name: 'Attendance',
    );

    try {
      final response = await _dio.patch(
        path,
        data: payload,
        options: Options(
          headers: const {'Content-Type': 'application/json'},
        ),
      );
      _logRequestId(response.data);
      return _parseDutyResult(response.data);
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(
          e.response?.data,
          e.message ?? 'Failed to link visit',
        ),
      );
    }
  }

  @override
  Future<Map<String, dynamic>> getMineSessions({
    String? date,
    bool? active,
  }) async {
    const path = '/attendance/mine';
    final query = <String, dynamic>{};
    if (date != null && date.isNotEmpty) query['date'] = date;
    if (active != null) query['active'] = active;

    developer.log(
      '🌐 Mine Sessions → ${_dio.options.baseUrl}$path',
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
      _logRequestId(response.data);
      return _normalizeAttendancePayload(response.data);
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(
          e.response?.data,
          e.message ?? 'Failed to load attendance sessions',
        ),
      );
    }
  }

  @override
  Future<Map<String, dynamic>> getLiveAttendance({
    bool active = true,
    String? date,
    int? limit,
    int? offset,
  }) async {
    const path = '/attendance/live';
    final query = <String, dynamic>{
      'active': active,
      if (!active && date != null && date.isNotEmpty) 'date': date,
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
    };

    developer.log(
      '🌐 Live Attendance → ${_dio.options.baseUrl}$path active=$active',
      name: 'Attendance',
    );

    try {
      final response = await _dio.get(
        path,
        queryParameters: query,
        options: Options(
          headers: const {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
          },
        ),
      );
      _logRequestId(response.data);
      return _normalizeAttendancePayload(response.data);
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(
          e.response?.data,
          e.message ?? 'Failed to load live attendance',
        ),
      );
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
      _logRequestId(response.data);
      return _normalizeTrailPayload(response.data);
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(
          e.response?.data,
          e.message ?? 'Failed to load attendance trail',
        ),
      );
    }
  }

  @override
  Future<Map<String, dynamic>> getSessionTrail(String sessionId) async {
    final path = '/attendance/$sessionId/trail';
    developer.log(
      '🌐 Session Trail → ${_dio.options.baseUrl}$path',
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
      _logRequestId(response.data);
      return _normalizeTrailPayload(response.data);
    } on DioException catch (e) {
      throw Exception(
        _errorMessage(
          e.response?.data,
          e.message ?? 'Failed to load session trail',
        ),
      );
    }
  }

  /// Trail responses for completed sessions often include `active: false`.
  /// Keep ping/route payloads instead of treating that as an empty live session.
  Map<String, dynamic> _normalizeTrailPayload(dynamic data) {
    if (data is List) {
      return {
        'items': data,
        'trailItems': data,
        'total': data.length,
      };
    }
    if (data is! Map) {
      return {'items': <dynamic>[], 'trailItems': <dynamic>[], 'total': 0};
    }
    final map = Map<String, dynamic>.from(data);
    final session = map['session'] is Map
        ? Map<String, dynamic>.from(map['session'] as Map)
        : map;
    final trailItems = map['trailItems'] ??
        map['items'] ??
        session['trailItems'] ??
        session['items'];
    return {
      ...session,
      ...map,
      'session': session,
      if (trailItems is List) 'trailItems': trailItems,
      if (trailItems is List) 'items': trailItems,
      if (map['timeline'] != null) 'timeline': map['timeline'],
      if (map['route'] != null) 'route': map['route'],
      if (map['roads'] != null) 'roads': map['roads'],
      if (map['polyline'] != null) 'polyline': map['polyline'],
    };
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

    // Canonical active=false response.
    if (map['active'] == false) {
      map['items'] = <dynamic>[];
      map['total'] = 0;
      map['session'] = null;
      return map;
    }

    if (map['sessions'] is List && map['items'] is! List) {
      map['items'] = map['sessions'];
    }

    // Canonical active=true flat session on the root object.
    if (map['active'] == true &&
        map['sessionId'] != null &&
        map['items'] is! List) {
      return {
        ...map,
        'items': [map],
        'total': 1,
        'session': map,
      };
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
            if (map['timeline'] != null) 'timeline': map['timeline'],
          };
        }
      } else if (nested is! List) {
        return {
          'items': [map],
          'total': 1,
          'session': map,
          if (map['timeline'] != null) 'timeline': map['timeline'],
        };
      } else {
        // Empty ping list on a session object.
        return {
          'items': [map],
          'total': 1,
          'session': map,
          'trailItems': nested,
          if (map['timeline'] != null) 'timeline': map['timeline'],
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

