class LiveTrackingItemModel {
  final String sessionId;
  final String activityId;
  final String title;
  final String status;
  final String role;
  final String? scheduledDate;
  final String? dueDate;
  final String? visitDate;
  final String? day;
  final String siteId;
  final String siteName;
  final String siteCode;
  final double? siteLatitude;
  final double? siteLongitude;
  final double geoRadiusMeters;
  final String userId;
  final String userName;
  final String userRole;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final DateTime? completedAt;
  final bool trackingActive;
  final DateTime? lastPingAt;
  final int pingCount;
  final double? lastLatitude;
  final double? lastLongitude;
  final double? lastDistanceMeters;
  final bool? lastInsideGeofence;
  /// Actual GPS captured at check-in (when API provides it).
  final double? checkInLatitude;
  final double? checkInLongitude;
  final double? checkOutLatitude;
  final double? checkOutLongitude;
  final int? checkInBatteryPercent;
  final int? checkOutBatteryPercent;
  final int? lastBatteryPercent;

  const LiveTrackingItemModel({
    this.sessionId = '',
    required this.activityId,
    required this.title,
    required this.status,
    required this.role,
    this.scheduledDate,
    this.dueDate,
    this.visitDate,
    this.day,
    required this.siteId,
    required this.siteName,
    required this.siteCode,
    this.siteLatitude,
    this.siteLongitude,
    this.geoRadiusMeters = 150,
    required this.userId,
    required this.userName,
    required this.userRole,
    this.checkInAt,
    this.checkOutAt,
    this.completedAt,
    this.trackingActive = false,
    this.lastPingAt,
    this.pingCount = 0,
    this.lastLatitude,
    this.lastLongitude,
    this.lastDistanceMeters,
    this.lastInsideGeofence,
    this.checkInLatitude,
    this.checkInLongitude,
    this.checkOutLatitude,
    this.checkOutLongitude,
    this.checkInBatteryPercent,
    this.checkOutBatteryPercent,
    this.lastBatteryPercent,
  });

  bool get isLive {
    if (checkOutAt != null) return false;
    final s = status.trim().toUpperCase();
    if (s == 'LIVE' || s == 'ACTIVE' || s == 'TRACKING') return true;
    return trackingActive;
  }

  bool get isOpenVisit => checkInAt != null && checkOutAt == null;

  double? get currentLatitude => lastLatitude ?? checkInLatitude;
  double? get currentLongitude => lastLongitude ?? checkInLongitude;

  LiveTrackingItemModel copyWith({
    double? lastLatitude,
    double? lastLongitude,
    DateTime? lastPingAt,
    bool? trackingActive,
    String? status,
  }) {
    return LiveTrackingItemModel(
      sessionId: sessionId,
      activityId: activityId,
      title: title,
      status: status ?? this.status,
      role: role,
      scheduledDate: scheduledDate,
      dueDate: dueDate,
      visitDate: visitDate,
      day: day,
      siteId: siteId,
      siteName: siteName,
      siteCode: siteCode,
      siteLatitude: siteLatitude,
      siteLongitude: siteLongitude,
      geoRadiusMeters: geoRadiusMeters,
      userId: userId,
      userName: userName,
      userRole: userRole,
      checkInAt: checkInAt,
      checkOutAt: checkOutAt,
      completedAt: completedAt,
      trackingActive: trackingActive ?? this.trackingActive,
      lastPingAt: lastPingAt ?? this.lastPingAt,
      pingCount: pingCount,
      lastLatitude: lastLatitude ?? this.lastLatitude,
      lastLongitude: lastLongitude ?? this.lastLongitude,
      lastDistanceMeters: lastDistanceMeters,
      lastInsideGeofence: lastInsideGeofence,
      checkInLatitude: checkInLatitude,
      checkInLongitude: checkInLongitude,
      checkOutLatitude: checkOutLatitude,
      checkOutLongitude: checkOutLongitude,
      checkInBatteryPercent: checkInBatteryPercent,
      checkOutBatteryPercent: checkOutBatteryPercent,
      lastBatteryPercent: lastBatteryPercent,
    );
  }

  /// Daily duty (no linked activity) — viewed under Daily attendance.
  bool get isDailyDuty {
    final act = activityId.trim();
    return act.isEmpty || act.toLowerCase() == 'null';
  }

  /// Display title normalizing legacy `"Daily site check-in"` to `"Daily check-in"`.
  static String normalizeTitle(String? raw, {required bool hasActivity}) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') {
      return hasActivity ? 'Visit' : 'Daily check-in';
    }
    final lower = trimmed.toLowerCase();
    if (lower == 'daily site check-in' || lower == 'daily site check in') {
      return 'Daily check-in';
    }
    return trimmed;
  }

  String get displayTitle =>
      normalizeTitle(title, hasActivity: activityId.isNotEmpty);

  /// Key used to load a trail: activity for site visits, session for daily duty.
  String get trailKey {
    if (!isDailyDuty && activityId.isNotEmpty) return activityId;
    if (sessionId.isNotEmpty) return sessionId;
    return activityId;
  }

  /// Display label: userName when present, otherwise userId.
  String get displayName {
    final name = userName.trim();
    if (name.isNotEmpty && name.toLowerCase() != 'officer') return name;
    final id = userId.trim();
    if (id.isNotEmpty) return id;
    return siteName;
  }

  String get initials {
    final label = displayName;
    final parts = label.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length.clamp(0, 2)).toUpperCase();
    }
    final a = parts.first.isNotEmpty ? parts.first[0] : '';
    final b = parts.last.isNotEmpty ? parts.last[0] : '';
    return ('$a$b').toUpperCase();
  }

  factory LiveTrackingItemModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(dynamic v) {
      if (v == null) return null;
      return DateTime.tryParse(v.toString());
    }

    double? parseD(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse(v?.toString() ?? '');
    }

    int? parseBattery(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt().clamp(0, 100);
      return int.tryParse(v.toString())?.clamp(0, 100);
    }

    String? nullish(dynamic v) {
      if (v == null) return null;
      final s = v.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null') return null;
      return s;
    }

    final tracking =
        json['tracking'] is Map ? Map<String, dynamic>.from(json['tracking'] as Map) : null;
    final checkInGeo = json['checkInGeo'] is Map
        ? Map<String, dynamic>.from(json['checkInGeo'] as Map)
        : (json['geo'] is Map && json['checkInAt'] != null
            ? Map<String, dynamic>.from(json['geo'] as Map)
            : null);
    final checkOutGeo = json['checkOutGeo'] is Map
        ? Map<String, dynamic>.from(json['checkOutGeo'] as Map)
        : null;

    final activityId = nullish(json['activityId']) ?? '';
    final sessionId = nullish(json['sessionId']) ?? '';

    return LiveTrackingItemModel(
      sessionId: sessionId,
      activityId: activityId,
      title: normalizeTitle(
        json['title']?.toString(),
        hasActivity: activityId.isNotEmpty,
      ),
      status: json['status']?.toString() ?? '',
      role: json['role']?.toString() ?? json['userRole']?.toString() ?? '',
      scheduledDate: json['scheduledDate']?.toString(),
      dueDate: json['dueDate']?.toString(),
      visitDate: json['visitDate']?.toString(),
      day: json['day']?.toString(),
      siteId: nullish(json['siteId']) ?? '',
      siteName: nullish(json['siteName']) ?? '',
      siteCode: nullish(json['siteCode']) ?? '',
      siteLatitude: parseD(json['siteLatitude']),
      siteLongitude: parseD(json['siteLongitude']),
      geoRadiusMeters: parseD(json['geoRadiusMeters']) ?? 150,
      userId: json['userId']?.toString() ?? '',
      userName: json['userName']?.toString() ?? '',
      userRole: json['userRole']?.toString() ?? json['role']?.toString() ?? '',
      checkInAt: parseDt(json['checkInAt']),
      checkOutAt: parseDt(json['checkOutAt']),
      completedAt: parseDt(json['completedAt']),
      trackingActive: json['trackingActive'] == true ||
          tracking?['active'] == true,
      lastPingAt: parseDt(json['lastPingAt']) ?? parseDt(tracking?['lastPingAt']),
      pingCount: (json['pingCount'] as num?)?.toInt() ??
          (tracking?['pingCount'] as num?)?.toInt() ??
          0,
      lastLatitude: parseD(json['lastLatitude']) ??
          parseD(tracking?['lastLatitude']) ??
          parseD(tracking?['latitude']) ??
          parseD(json['latitude']),
      lastLongitude: parseD(json['lastLongitude']) ??
          parseD(tracking?['lastLongitude']) ??
          parseD(tracking?['longitude']) ??
          parseD(json['longitude']),
      lastDistanceMeters: parseD(json['lastDistanceMeters']),
      lastInsideGeofence: json['lastInsideGeofence'] is bool
          ? json['lastInsideGeofence'] as bool
          : (tracking?['lastInsideGeofence'] is bool
              ? tracking!['lastInsideGeofence'] as bool
              : null),
      checkInLatitude: parseD(json['checkInLatitude']) ??
          parseD(checkInGeo?['latitude']) ??
          parseD(json['checkInLat']),
      checkInLongitude: parseD(json['checkInLongitude']) ??
          parseD(checkInGeo?['longitude']) ??
          parseD(json['checkInLng']),
      checkOutLatitude: parseD(json['checkOutLatitude']) ??
          parseD(checkOutGeo?['latitude']) ??
          parseD(json['checkOutLat']),
      checkOutLongitude: parseD(json['checkOutLongitude']) ??
          parseD(checkOutGeo?['longitude']) ??
          parseD(json['checkOutLng']),
      checkInBatteryPercent: parseBattery(json['checkInBatteryPercent']),
      checkOutBatteryPercent: parseBattery(json['checkOutBatteryPercent']),
      lastBatteryPercent: parseBattery(json['lastBatteryPercent']) ??
          parseBattery(tracking?['lastBatteryPercent']),
    );
  }
}
