const List<String> kSiteObservationCategories = [
  'Safety',
  'Maintenance',
  'Cleaning',
  'Snag Report',
  'Security',
  'Other',
];

const List<String> kSiteObservationSeverities = [
  'Critical',
  'High',
  'Medium',
  'Low',
];

const List<String> kSiteObservationStatuses = [
  'Open',
  'Pending',
  'Closed',
];

const _kMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

class SiteObservationItemModel {
  final String id;
  final String area;
  final String location;
  final String observation;
  final String category;
  final String severity;
  final String responsible;
  final String status;
  final String? beforePhoto;
  final String? afterPhoto;
  final String remarks;
  final String createdAt;
  final String updatedAt;

  const SiteObservationItemModel({
    required this.id,
    this.area = '',
    this.location = '',
    this.observation = '',
    this.category = 'Safety',
    this.severity = 'Medium',
    this.responsible = '',
    this.status = 'Open',
    this.beforePhoto,
    this.afterPhoto,
    this.remarks = '',
    this.createdAt = '',
    this.updatedAt = '',
  });

  factory SiteObservationItemModel.fromJson(Map<String, dynamic> json) {
    return SiteObservationItemModel(
      id: json['id']?.toString() ?? '',
      area: json['area']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      observation: json['observation']?.toString() ?? '',
      category: _normalizeOption(
        json['category']?.toString(),
        kSiteObservationCategories,
        'Safety',
      ),
      severity: _normalizeOption(
        json['severity']?.toString(),
        kSiteObservationSeverities,
        'Medium',
      ),
      responsible: json['responsible']?.toString() ?? '',
      status: _normalizeOption(
        json['status']?.toString(),
        kSiteObservationStatuses,
        'Open',
      ),
      beforePhoto: _parseMediaSource(json['beforePhoto']),
      afterPhoto: _parseMediaSource(json['afterPhoto']),
      remarks: json['remarks']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
    );
  }

  /// Accepts URL string, bare upload id, or `{id}` / `{url}` objects from API.
  static String? _parseMediaSource(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) {
      final s = raw.trim();
      if (s.isEmpty || s == 'null') return null;
      if (!s.contains('/') && !s.contains(':')) {
        return '/uploads/$s?view=1';
      }
      return s;
    }
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      final directUrl =
          (m['url'] ?? m['fileUrl'] ?? m['downloadUrl'] ?? m['path'] ?? '')
              .toString()
              .trim();
      if (directUrl.isNotEmpty) return directUrl;
      final id = (m['id'] ?? m['uploadId'] ?? m['fileId'] ?? '').toString().trim();
      if (id.isEmpty) return null;
      return '/uploads/$id?view=1';
    }
    final s = raw.toString().trim();
    return s.isEmpty || s == 'null' ? null : s;
  }

  /// Payload shape matching API: `{ "id": "..." }` or null.
  static Object? toMediaPayload(String? source) {
    final s = source?.trim() ?? '';
    if (s.isEmpty) return null;
    final uploadMatch = RegExp(r'/uploads/([^/?#]+)').firstMatch(s);
    if (uploadMatch != null) {
      return {'id': uploadMatch.group(1)!};
    }
    if (!s.contains('/') && !s.contains(':')) {
      return {'id': s};
    }
    return {'url': s};
  }

  static String _normalizeOption(
    String? raw,
    List<String> valid,
    String fallback,
  ) {
    final s = raw?.trim() ?? '';
    if (s.isEmpty) return fallback;
    for (final v in valid) {
      if (v.toLowerCase() == s.toLowerCase()) return v;
    }
    return s;
  }

  Map<String, dynamic> toPayloadJson() => {
        'id': id,
        'area': area,
        'location': location,
        'observation': observation,
        'category': category,
        'severity': severity,
        'responsible': responsible,
        'status': status,
        'beforePhoto': toMediaPayload(beforePhoto),
        'afterPhoto': toMediaPayload(afterPhoto),
        'remarks': remarks,
      };

  SiteObservationItemModel copyWith({
    String? id,
    String? area,
    String? location,
    String? observation,
    String? category,
    String? severity,
    String? responsible,
    String? status,
    String? Function()? beforePhoto,
    String? Function()? afterPhoto,
    String? remarks,
    String? createdAt,
    String? updatedAt,
  }) {
    return SiteObservationItemModel(
      id: id ?? this.id,
      area: area ?? this.area,
      location: location ?? this.location,
      observation: observation ?? this.observation,
      category: category ?? this.category,
      severity: severity ?? this.severity,
      responsible: responsible ?? this.responsible,
      status: status ?? this.status,
      beforePhoto: beforePhoto != null ? beforePhoto() : this.beforePhoto,
      afterPhoto: afterPhoto != null ? afterPhoto() : this.afterPhoto,
      remarks: remarks ?? this.remarks,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  String get areaLocationLabel {
    final parts = [
      if (area.trim().isNotEmpty) area.trim(),
      if (location.trim().isNotEmpty) location.trim(),
    ];
    return parts.isEmpty ? 'No Area / Location' : parts.join(' · ');
  }
}

class SiteObservationReportModel {
  final String id;
  final String inspectorName;
  final String siteId;
  final String siteName;
  final String zoneId;
  final String zoneName;
  final String clusterId;
  final String clusterName;
  final String createdById;
  final String createdAt;
  final String updatedAt;
  final List<SiteObservationItemModel> items;

  const SiteObservationReportModel({
    required this.id,
    this.inspectorName = '',
    this.siteId = '',
    this.siteName = '',
    this.zoneId = '',
    this.zoneName = '',
    this.clusterId = '',
    this.clusterName = '',
    this.createdById = '',
    this.createdAt = '',
    this.updatedAt = '',
    this.items = const [],
  });

  factory SiteObservationReportModel.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    final parsedItems = <SiteObservationItemModel>[];
    for (final raw in rawItems) {
      if (raw is Map) {
        parsedItems.add(
          SiteObservationItemModel.fromJson(Map<String, dynamic>.from(raw)),
        );
      }
    }
    return SiteObservationReportModel(
      id: json['id']?.toString() ?? '',
      inspectorName: json['inspectorName']?.toString() ?? '',
      siteId: json['siteId']?.toString() ?? '',
      siteName: json['siteName']?.toString() ?? '',
      zoneId: json['zoneId']?.toString() ?? '',
      zoneName: json['zoneName']?.toString() ?? '',
      clusterId: json['clusterId']?.toString() ?? '',
      clusterName: json['clusterName']?.toString() ?? '',
      createdById: json['createdById']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
      items: parsedItems,
    );
  }

  Map<String, dynamic> toPayloadJson() => {
        'inspectorName': inspectorName,
        'siteId': siteId,
        'siteName': siteName,
        'zoneId': zoneId,
        'zoneName': zoneName,
        'clusterId': clusterId,
        'clusterName': clusterName,
        'items': items.map((e) => e.toPayloadJson()).toList(),
      };

  /// Overall status computed from items: Open -> Pending -> Closed.
  String get overallStatus {
    if (items.isEmpty) return 'Open';
    final statuses = items.map((e) => e.status.toLowerCase()).toList();
    if (statuses.any((s) => s == 'open')) return 'Open';
    if (statuses.any((s) => s == 'pending')) return 'Pending';
    return 'Closed';
  }

  String get formattedUpdatedAt {
    final raw = updatedAt.isNotEmpty ? updatedAt : createdAt;
    if (raw.isEmpty) return '—';
    try {
      final dt = DateTime.parse(raw).toLocal();
      final month = _kMonths[dt.month - 1];
      final hour12 = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
      final minute = dt.minute.toString().padLeft(2, '0');
      final amPm = dt.hour >= 12 ? 'Pm' : 'Am';
      return '${dt.day} $month ${dt.year}, $hour12:$minute $amPm';
    } catch (_) {
      return raw;
    }
  }

  SiteObservationReportModel copyWith({
    String? id,
    String? inspectorName,
    String? siteId,
    String? siteName,
    String? zoneId,
    String? zoneName,
    String? clusterId,
    String? clusterName,
    String? createdById,
    String? createdAt,
    String? updatedAt,
    List<SiteObservationItemModel>? items,
  }) {
    return SiteObservationReportModel(
      id: id ?? this.id,
      inspectorName: inspectorName ?? this.inspectorName,
      siteId: siteId ?? this.siteId,
      siteName: siteName ?? this.siteName,
      zoneId: zoneId ?? this.zoneId,
      zoneName: zoneName ?? this.zoneName,
      clusterId: clusterId ?? this.clusterId,
      clusterName: clusterName ?? this.clusterName,
      createdById: createdById ?? this.createdById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      items: items ?? this.items,
    );
  }
}
