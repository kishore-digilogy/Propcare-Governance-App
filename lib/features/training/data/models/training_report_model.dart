import 'package:uuid/uuid.dart';

const List<String> kTrainingSessionTypes = [
  'Classroom',
  'OJT',
  'Induction',
  'Refresher',
  'Safety Briefing',
  'Hands-on Workshop',
  'Online / Virtual',
];

class TrainingSessionModel {
  final String id;
  final String trainingType;
  final int durationMinutes;
  final int availableHc;
  final int attendedHc;
  final List<String> trainingPhotos;
  final List<String> attendanceSheets;
  final List<String> topics;

  const TrainingSessionModel({
    required this.id,
    this.trainingType = 'Classroom',
    this.durationMinutes = 0,
    this.availableHc = 0,
    this.attendedHc = 0,
    this.trainingPhotos = const [],
    this.attendanceSheets = const [],
    this.topics = const [''],
  });

  int get pendingHc => (availableHc - attendedHc).clamp(0, 1 << 30);

  int get coveragePercent {
    if (availableHc <= 0) return 0;
    return ((attendedHc / availableHc) * 100).round().clamp(0, 1 << 30);
  }

  List<String> get nonEmptyTopics =>
      topics.map((t) => t.trim()).where((t) => t.isNotEmpty).toList();

  factory TrainingSessionModel.fromJson(Map<String, dynamic> json) {
    List<String> strList(dynamic raw) {
      if (raw is List) {
        return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
      }
      return const [];
    }

    List<String> mediaList(dynamic raw) {
      if (raw is! List) return const [];
      final out = <String>[];
      for (final item in raw) {
        if (item is String) {
          final s = item.trim();
          if (s.isEmpty) continue;
          if (!s.contains('/') && !s.contains(':')) {
            out.add('/uploads/$s?view=1');
          } else {
            out.add(s);
          }
        } else if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final directUrl = (m['url'] ?? m['fileUrl'] ?? m['downloadUrl'] ?? m['path'] ?? '')
              .toString()
              .trim();
          if (directUrl.isNotEmpty) {
            out.add(directUrl);
            continue;
          }
          final id = (m['id'] ?? m['uploadId'] ?? m['fileId'] ?? '').toString().trim();
          if (id.isNotEmpty) {
            final name = (m['name'] ?? m['fileName'] ?? '').toString().trim();
            final nameQuery = name.isNotEmpty
                ? '&name=${Uri.encodeQueryComponent(name)}'
                : '';
            out.add('/uploads/$id?view=1$nameQuery');
          }
        }
      }
      return out;
    }

    final rawTopics = strList(json['topics']);
    final rawType = (json['type'] ?? json['trainingType'] ?? '').toString().trim();
    return TrainingSessionModel(
      id: (json['id']?.toString() ?? '').isNotEmpty
          ? json['id'].toString()
          : const Uuid().v4(),
      trainingType: rawType.isNotEmpty ? rawType : 'Classroom',
      durationMinutes:
          (json['durationMins'] as num?)?.toInt() ??
          (json['durationMinutes'] as num?)?.toInt() ??
          int.tryParse(
            (json['durationMins'] ?? json['durationMinutes'] ?? '').toString(),
          ) ??
          0,
      availableHc:
          (json['availableHc'] as num?)?.toInt() ??
          (json['currentlyAvailableHc'] as num?)?.toInt() ??
          int.tryParse(json['availableHc']?.toString() ?? '') ??
          0,
      attendedHc:
          (json['attendedHc'] as num?)?.toInt() ??
          int.tryParse(json['attendedHc']?.toString() ?? '') ??
          0,
      trainingPhotos: mediaList(json['photos'] ?? json['trainingPhotos']),
      attendanceSheets: mediaList(
        json['attendance'] ?? json['attendanceSheets'] ?? json['sheets'],
      ),
      topics: rawTopics.isNotEmpty ? rawTopics : const [''],
    );
  }

  static Map<String, dynamic> toMediaPayloadObject(String source) {
    final s = source.trim();
    final uploadMatch = RegExp(r'/uploads/([^/?#]+)').firstMatch(s);
    if (uploadMatch != null) {
      return {'id': uploadMatch.group(1)!};
    }
    if (!s.contains('/') && !s.contains(':') && s.isNotEmpty) {
      return {'id': s};
    }
    return {'url': s};
  }

  Map<String, dynamic> toPayloadJson() => {
        'id': id,
        'type': trainingType,
        'durationMins': durationMinutes,
        'availableHc': availableHc,
        'attendedHc': attendedHc,
        'topics': nonEmptyTopics,
        'photos': trainingPhotos.map(toMediaPayloadObject).toList(),
        'attendance': attendanceSheets.map(toMediaPayloadObject).toList(),
      };

  TrainingSessionModel copyWith({
    String? id,
    String? trainingType,
    int? durationMinutes,
    int? availableHc,
    int? attendedHc,
    List<String>? trainingPhotos,
    List<String>? attendanceSheets,
    List<String>? topics,
  }) {
    return TrainingSessionModel(
      id: id ?? this.id,
      trainingType: trainingType ?? this.trainingType,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      availableHc: availableHc ?? this.availableHc,
      attendedHc: attendedHc ?? this.attendedHc,
      trainingPhotos: trainingPhotos ?? this.trainingPhotos,
      attendanceSheets: attendanceSheets ?? this.attendanceSheets,
      topics: topics ?? this.topics,
    );
  }
}

class TrainingReportModel {
  final String id;
  final String siteId;
  final String siteName;
  final String zoneId;
  final String zoneName;
  final String clusterId;
  final String clusterName;
  final String trainingDate; // yyyy-MM-dd
  final String trainerName;
  final String designation;
  final String remarks;
  final String objective;
  final int overallApprovedHc;
  final int overallHcCoverage;
  final List<TrainingSessionModel> sessions;
  final String createdAt;
  final String updatedAt;

  const TrainingReportModel({
    required this.id,
    this.siteId = '',
    this.siteName = '',
    this.zoneId = '',
    this.zoneName = '',
    this.clusterId = '',
    this.clusterName = '',
    this.trainingDate = '',
    this.trainerName = '',
    this.designation = 'Manager L&D / Trainer',
    this.remarks = '',
    this.objective = '',
    this.overallApprovedHc = 0,
    this.overallHcCoverage = 0,
    this.sessions = const [],
    this.createdAt = '',
    this.updatedAt = '',
  });

  int get totalSessions => sessions.length;

  int get overallPendingHc =>
      (overallApprovedHc - overallHcCoverage).clamp(0, 1 << 30);

  int get overallCoveragePercent {
    if (overallApprovedHc <= 0) return 0;
    return ((overallHcCoverage / overallApprovedHc) * 100)
        .round()
        .clamp(0, 1 << 30);
  }

  int get totalTopics =>
      sessions.fold(0, (sum, s) => sum + s.nonEmptyTopics.length);

  int get totalPhotos =>
      sessions.fold(0, (sum, s) => sum + s.trainingPhotos.length);

  int get totalAttendanceSheets =>
      sessions.fold(0, (sum, s) => sum + s.attendanceSheets.length);

  int get totalDurationMinutes =>
      sessions.fold(0, (sum, s) => sum + s.durationMinutes);

  /// Share of total topics covered in [session] (percentage of report topics).
  int sessionTopicPercent(TrainingSessionModel session) {
    final total = totalTopics;
    if (total <= 0) return 0;
    return ((session.nonEmptyTopics.length / total) * 100)
        .round()
        .clamp(0, 100);
  }

  factory TrainingReportModel.fromJson(Map<String, dynamic> json) {
    final rawSessions = json['sessions'] as List<dynamic>? ?? const [];
    final parsedSessions = <TrainingSessionModel>[];
    for (final raw in rawSessions) {
      if (raw is Map) {
        parsedSessions.add(
          TrainingSessionModel.fromJson(Map<String, dynamic>.from(raw)),
        );
      }
    }

    return TrainingReportModel(
      id: json['id']?.toString() ?? '',
      siteId: json['siteId']?.toString() ?? '',
      siteName: json['siteName']?.toString() ?? json['title']?.toString() ?? '',
      zoneId: json['zoneId']?.toString() ?? '',
      zoneName: json['zoneName']?.toString() ?? '',
      clusterId: json['clusterId']?.toString() ?? '',
      clusterName: json['clusterName']?.toString() ?? '',
      trainingDate: json['trainingDate']?.toString() ?? json['date']?.toString() ?? '',
      trainerName: json['trainerName']?.toString() ?? '',
      designation: (json['designation']?.toString() ?? '').isNotEmpty
          ? json['designation'].toString()
          : 'Manager L&D / Trainer',
      remarks: json['remarks']?.toString() ?? json['details']?.toString() ?? '',
      objective: json['objective']?.toString() ?? '',
      overallApprovedHc:
          (json['approvedHc'] as num?)?.toInt() ??
          (json['overallApprovedHc'] as num?)?.toInt() ??
          int.tryParse(
            (json['approvedHc'] ?? json['overallApprovedHc'] ?? '').toString(),
          ) ??
          0,
      overallHcCoverage:
          (json['coveredHc'] as num?)?.toInt() ??
          (json['overallHcCoverage'] as num?)?.toInt() ??
          int.tryParse(
            (json['coveredHc'] ?? json['overallHcCoverage'] ?? '').toString(),
          ) ??
          0,
      sessions: parsedSessions,
      createdAt: json['createdAt']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
    );
  }

  String get effectiveObjective {
    if (objective.trim().isNotEmpty) return objective.trim();
    if (remarks.trim().isNotEmpty) return remarks.trim();
    final topics = sessions.expand((s) => s.nonEmptyTopics).toList();
    if (topics.isNotEmpty) {
      return 'To strengthen team capability on ${topics.join(' and ')}.';
    }
    return '';
  }

  Map<String, dynamic> toPayloadJson() => {
        'siteId': siteId,
        'siteName': siteName,
        'zoneId': zoneId,
        'zoneName': zoneName,
        'clusterId': clusterId,
        'clusterName': clusterName,
        'trainingDate': trainingDate,
        'trainerName': trainerName,
        'designation': designation,
        'remarks': remarks,
        'objective': effectiveObjective,
        'approvedHc': overallApprovedHc,
        'coveredHc': overallHcCoverage,
        'sessions': sessions.map((s) => s.toPayloadJson()).toList(),
      };

  TrainingReportModel copyWith({
    String? id,
    String? siteId,
    String? siteName,
    String? zoneId,
    String? zoneName,
    String? clusterId,
    String? clusterName,
    String? trainingDate,
    String? trainerName,
    String? designation,
    String? remarks,
    String? objective,
    int? overallApprovedHc,
    int? overallHcCoverage,
    List<TrainingSessionModel>? sessions,
    String? createdAt,
    String? updatedAt,
  }) {
    return TrainingReportModel(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      siteName: siteName ?? this.siteName,
      zoneId: zoneId ?? this.zoneId,
      zoneName: zoneName ?? this.zoneName,
      clusterId: clusterId ?? this.clusterId,
      clusterName: clusterName ?? this.clusterName,
      trainingDate: trainingDate ?? this.trainingDate,
      trainerName: trainerName ?? this.trainerName,
      designation: designation ?? this.designation,
      remarks: remarks ?? this.remarks,
      objective: objective ?? this.objective,
      overallApprovedHc: overallApprovedHc ?? this.overallApprovedHc,
      overallHcCoverage: overallHcCoverage ?? this.overallHcCoverage,
      sessions: sessions ?? this.sessions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
