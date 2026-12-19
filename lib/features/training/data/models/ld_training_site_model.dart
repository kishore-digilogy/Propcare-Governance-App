/// GET /ld-training/sites/{siteId} — L&D training session + MOM history.
class LdTrainingSiteModel {
  final String id; // session id used for POST .../sessions/{id}/mom
  final String siteId;
  final String status;
  final LdTrainingSiteInfo site;
  final List<LdTrainingMomRecord> observationMoms;
  final List<LdTrainingMomRecord> reportMoms;
  /// Training-session MOM history from GET `/ld-training/sites/{siteId}`.
  final List<LdTrainingMomRecord> moms;
  final List<String> suggestedEmails;

  const LdTrainingSiteModel({
    required this.id,
    required this.siteId,
    this.status = '',
    required this.site,
    this.observationMoms = const [],
    this.reportMoms = const [],
    this.moms = const [],
    this.suggestedEmails = const [],
  });

  factory LdTrainingSiteModel.fromJson(Map<String, dynamic> json) {
    final siteRaw = json['site'];
    final site = siteRaw is Map
        ? LdTrainingSiteInfo.fromJson(Map<String, dynamic>.from(siteRaw))
        : LdTrainingSiteInfo(
            id: json['siteId']?.toString() ?? '',
            name: '',
          );

    List<LdTrainingMomRecord> parseMoms(dynamic raw) {
      if (raw is! List) return const [];
      final out = <LdTrainingMomRecord>[];
      for (final item in raw) {
        if (item is Map) {
          out.add(
            LdTrainingMomRecord.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
      return out;
    }

    final observationMoms = parseMoms(json['observationMoms']);
    final reportMoms = parseMoms(json['reportMoms']);
    var trainingMoms = parseMoms(json['moms']);

    // Also flatten history under mom.* if top-level lists are empty.
    final mom = json['mom'];
    final extraObs = <LdTrainingMomRecord>[];
    final extraRep = <LdTrainingMomRecord>[];
    if (mom is Map) {
      extraObs.addAll(parseMoms(mom['observationHistory']));
      extraRep.addAll(parseMoms(mom['reportHistory']));
      if (trainingMoms.isEmpty && (mom['sentAt']?.toString().trim().isNotEmpty ?? false)) {
        trainingMoms = [LdTrainingMomRecord.fromJson(Map<String, dynamic>.from(mom))];
      }
    }

    final emails = <String>{};
    final clientEmail = site.clientEmail.trim();
    if (clientEmail.isNotEmpty) emails.add(clientEmail);
    for (final m in [
      ...observationMoms,
      ...reportMoms,
      ...trainingMoms,
      ...extraObs,
      ...extraRep,
    ]) {
      emails.addAll(m.to);
      emails.addAll(m.cc);
    }

    return LdTrainingSiteModel(
      id: json['id']?.toString() ?? '',
      siteId: json['siteId']?.toString() ?? site.id,
      status: json['status']?.toString() ?? '',
      site: site,
      observationMoms:
          observationMoms.isNotEmpty ? observationMoms : extraObs,
      reportMoms: reportMoms.isNotEmpty ? reportMoms : extraRep,
      moms: trainingMoms,
      suggestedEmails: emails.toList(),
    );
  }
}

class LdTrainingSiteInfo {
  final String id;
  final String name;
  final String code;
  final String status;
  final String clientName;
  final String clientEmail;
  final String city;
  final String zoneName;
  final String clusterName;

  const LdTrainingSiteInfo({
    required this.id,
    this.name = '',
    this.code = '',
    this.status = '',
    this.clientName = '',
    this.clientEmail = '',
    this.city = '',
    this.zoneName = '',
    this.clusterName = '',
  });

  factory LdTrainingSiteInfo.fromJson(Map<String, dynamic> json) {
    return LdTrainingSiteInfo(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      clientName: json['clientName']?.toString() ?? '',
      clientEmail: json['clientEmail']?.toString() ?? '',
      city: json['city']?.toString() ?? '',
      zoneName: json['zoneName']?.toString() ?? '',
      clusterName: json['clusterName']?.toString() ?? '',
    );
  }
}

class LdTrainingMomRecord {
  final String id;
  final List<String> to;
  final List<String> cc;
  final String subject;
  final String body;
  final String meetingAttendees;
  final String clientAttendees;
  final String closing;
  final String module;
  final String? reportId;
  final String sentAt;
  final bool skipped;
  final String siteId;
  final String siteName;
  final String siteCode;
  final String clientName;

  const LdTrainingMomRecord({
    required this.id,
    this.to = const [],
    this.cc = const [],
    this.subject = '',
    this.body = '',
    this.meetingAttendees = '',
    this.clientAttendees = '',
    this.closing = '',
    this.module = '',
    this.reportId,
    this.sentAt = '',
    this.skipped = false,
    this.siteId = '',
    this.siteName = '',
    this.siteCode = '',
    this.clientName = '',
  });

  factory LdTrainingMomRecord.fromJson(Map<String, dynamic> json) {
    List<String> emails(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    final reportId = json['reportId']?.toString().trim();
    return LdTrainingMomRecord(
      id: json['id']?.toString() ?? '',
      to: emails(json['to']),
      cc: emails(json['cc']),
      subject: json['subject']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      meetingAttendees: json['meetingAttendees']?.toString() ?? '',
      clientAttendees: json['clientAttendees']?.toString() ?? '',
      closing: json['closing']?.toString() ?? '',
      module: json['module']?.toString() ?? '',
      reportId: (reportId == null || reportId.isEmpty || reportId == 'null')
          ? null
          : reportId,
      sentAt: json['sentAt']?.toString() ?? '',
      skipped: json['skipped'] == true,
      siteId: json['siteId']?.toString() ?? '',
      siteName: json['siteName']?.toString() ?? '',
      siteCode: json['siteCode']?.toString() ?? '',
      clientName: json['clientName']?.toString() ?? '',
    );
  }
}

/// GET /ld-training/module-moms
class LdTrainingModuleMomsModel {
  final List<LdTrainingMomRecord> observationMoms;
  final List<LdTrainingMomRecord> reportMoms;

  const LdTrainingModuleMomsModel({
    this.observationMoms = const [],
    this.reportMoms = const [],
  });

  List<LdTrainingMomRecord> get all => [...observationMoms, ...reportMoms];

  factory LdTrainingModuleMomsModel.fromJson(Map<String, dynamic> json) {
    List<LdTrainingMomRecord> parse(dynamic raw) {
      if (raw is! List) return const [];
      final out = <LdTrainingMomRecord>[];
      for (final item in raw) {
        if (item is Map) {
          out.add(
            LdTrainingMomRecord.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
      return out;
    }

    return LdTrainingModuleMomsModel(
      observationMoms: parse(json['observationMoms']),
      reportMoms: parse(json['reportMoms']),
    );
  }
}
