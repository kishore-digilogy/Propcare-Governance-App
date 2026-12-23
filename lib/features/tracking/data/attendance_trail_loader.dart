import '../../activities/data/datasources/activities_remote_datasource.dart';
import '../../attendance/data/datasources/attendance_remote_datasource.dart';
import 'models/live_tracking_item_model.dart';

/// Result of loading a visit / duty trail for list + detail screens.
class AttendanceTrailResult {
  final Map<String, dynamic> trail;
  final List<Map<String, dynamic>> events;
  final double? checkInLat;
  final double? checkInLng;
  final double? checkOutLat;
  final double? checkOutLng;

  const AttendanceTrailResult({
    required this.trail,
    required this.events,
    this.checkInLat,
    this.checkInLng,
    this.checkOutLat,
    this.checkOutLng,
  });
}

/// Shared trail fetch used by Attendance list cards and map detail.
class AttendanceTrailLoader {
  AttendanceTrailLoader._();

  static Future<AttendanceTrailResult> load(LiveTrackingItemModel item) async {
    late final Map<String, dynamic> full;
    if (item.isDailyDuty) {
      final date = item.day ??
          item.visitDate ??
          item.scheduledDate ??
          item.checkInAt?.toIso8601String().split('T').first;
      if (item.sessionId.isNotEmpty) {
        try {
          full = await AttendanceRemoteDataSourceImpl()
              .getSessionTrail(item.sessionId);
        } catch (_) {
          final payload = await AttendanceRemoteDataSourceImpl().getMineTrail(
            date: date,
          );
          full = resolveDailyTrail(payload, item);
        }
      } else {
        final payload = await AttendanceRemoteDataSourceImpl().getMineTrail(
          date: date,
        );
        full = resolveDailyTrail(payload, item);
      }
    } else if (item.sessionId.isNotEmpty) {
      try {
        full = await AttendanceRemoteDataSourceImpl()
            .getSessionTrail(item.sessionId);
      } catch (_) {
        full = await ActivitiesRemoteDataSourceImpl()
            .getLocationTrailFull(item.activityId);
      }
    } else {
      full = await ActivitiesRemoteDataSourceImpl()
          .getLocationTrailFull(item.activityId);
    }

    // Promote nested `session` fields (remarks, odometer, etc.) to trail root.
    final trail = flattenSessionTrail(full);
    final events = parseEvents(trail);
    final coords = punchCoords(events);
    return AttendanceTrailResult(
      trail: trail,
      events: events,
      checkInLat: coords.$1,
      checkInLng: coords.$2,
      checkOutLat: coords.$3,
      checkOutLng: coords.$4,
    );
  }

  /// When the API wraps a session as `{ session, trailItems }`, lift session
  /// fields (remarks, odometer*) onto the map used by detail UI.
  static Map<String, dynamic> flattenSessionTrail(Map<String, dynamic> full) {
    final sessionRaw = full['session'];
    if (sessionRaw is! Map) return full;
    final session = Map<String, dynamic>.from(sessionRaw);
    final trailItems = full['trailItems'] ?? session['trailItems'] ?? session['items'];
    if (trailItems is List) {
      session['trailItems'] = trailItems;
    }
    if (full['timeline'] != null && session['timeline'] == null) {
      session['timeline'] = full['timeline'];
    }
    for (final key in [
      'route',
      'roads',
      'polyline',
      'remarks',
      'checkInRemarks',
      'checkOutRemarks',
      'odometerReading',
      'odometerUploadId',
      'odometerFileName',
      'checkOutOdometerReading',
      'checkOutOdometerUploadId',
      'checkOutOdometerFileName',
    ]) {
      if (full[key] != null && session[key] == null) {
        session[key] = full[key];
      }
    }
    return session;
  }

  static List<Map<String, dynamic>> parseEvents(Map<String, dynamic> full) {
    final raw = full['trailItems'] ?? full['items'];
    final events = (raw is List)
        ? raw
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .where((m) {
              return m.containsKey('latitude') ||
                  m.containsKey('lat') ||
                  m.containsKey('capturedAt');
            })
            .toList()
        : <Map<String, dynamic>>[];
    events.sort((a, b) {
      final ta = a['capturedAt'] ?? a['createdAt'] ?? '';
      final tb = b['capturedAt'] ?? b['createdAt'] ?? '';
      return ta.toString().compareTo(tb.toString());
    });
    return clipAtCheckout(events);
  }

  /// Keep trail points through Punch Out. Later GPS pings are ignored.
  static List<Map<String, dynamic>> clipAtCheckout(
    List<Map<String, dynamic>> events,
  ) {
    final out = <Map<String, dynamic>>[];
    for (final e in events) {
      out.add(e);
      final source = (e['source']?.toString() ?? '').toUpperCase();
      if (source.contains('CHECKOUT')) break;
    }
    return out;
  }

  /// Prefer matching session by id; fall back to first session / payload.
  static Map<String, dynamic> resolveDailyTrail(
    Map<String, dynamic> payload,
    LiveTrackingItemModel item,
  ) {
    if (payload['trailItems'] is List) {
      if (payload['session'] is Map) {
        final session = Map<String, dynamic>.from(payload['session'] as Map);
        session['trailItems'] = payload['trailItems'];
        if (payload['timeline'] != null && session['timeline'] == null) {
          session['timeline'] = payload['timeline'];
        }
        return session;
      }
      return payload;
    }

    final items = payload['items'];
    if (items is List) {
      Map<String, dynamic>? match;
      for (final row in items.whereType<Map>()) {
        final map = Map<String, dynamic>.from(row);
        final sid = map['sessionId']?.toString() ?? '';
        final uid = map['userId']?.toString() ?? '';
        if ((item.sessionId.isNotEmpty && sid == item.sessionId) ||
            (item.userId.isNotEmpty &&
                uid == item.userId &&
                match == null)) {
          match = map;
          if (item.sessionId.isNotEmpty && sid == item.sessionId) break;
        }
      }
      if (match != null) {
        final nested = match['items'] ?? match['trailItems'];
        if (nested is List) {
          return <String, dynamic>{
            ...match,
            'trailItems': nested,
            if (match['timeline'] == null && payload['timeline'] != null)
              'timeline': payload['timeline'],
          };
        }
        return match;
      }
    }

    if (payload['session'] is Map) {
      return Map<String, dynamic>.from(payload['session'] as Map);
    }
    return payload;
  }

  /// CHECKIN / CHECKOUT GPS from trail (not last ping / site master).
  static (double?, double?, double?, double?) punchCoords(
    List<Map<String, dynamic>> events,
  ) {
    Map<String, dynamic>? checkIn;
    Map<String, dynamic>? checkOut;
    for (final e in events) {
      final source = (e['source']?.toString() ?? '').toUpperCase();
      if (source == 'CHECKIN' || source == 'AUTO_CHECKIN') {
        checkIn ??= e;
      }
      if (source.contains('CHECKOUT')) {
        checkOut = e;
      }
    }
    checkIn ??= events.isNotEmpty ? events.first : null;
    checkOut ??= events.length > 1 ? events.last : null;

    return (
      _latOf(checkIn),
      _lngOf(checkIn),
      _latOf(checkOut),
      _lngOf(checkOut),
    );
  }

  static double? _latOf(Map<String, dynamic>? m) {
    if (m == null) return null;
    final v = (m['latitude'] as num?)?.toDouble() ??
        (m['lat'] as num?)?.toDouble();
    if (v == null || v == 0) return null;
    return v;
  }

  static double? _lngOf(Map<String, dynamic>? m) {
    if (m == null) return null;
    final v = (m['longitude'] as num?)?.toDouble() ??
        (m['lng'] as num?)?.toDouble() ??
        (m['lon'] as num?)?.toDouble();
    if (v == null || v == 0) return null;
    return v;
  }
}
