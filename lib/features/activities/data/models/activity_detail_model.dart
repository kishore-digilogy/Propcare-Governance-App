import 'package:equatable/equatable.dart';

import '../../../../core/storage/hive_storage.dart';
import '../../../sites/data/models/site_model.dart';

class EmailAttachmentModel extends Equatable {
  final String id;
  final String name;
  final String? mimeType;
  final int? size;
  final String? storage;

  const EmailAttachmentModel({
    required this.id,
    required this.name,
    this.mimeType,
    this.size,
    this.storage,
  });

  bool get isImage =>
      mimeType != null && mimeType!.toLowerCase().startsWith('image/');

  String? get formattedSize {
    final bytes = size;
    if (bytes == null || bytes <= 0) return null;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory EmailAttachmentModel.fromJson(Map<String, dynamic> json) {
    return EmailAttachmentModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString().isNotEmpty == true
          ? json['name'].toString()
          : 'File',
      mimeType: json['mimeType']?.toString(),
      size: (json['size'] as num?)?.toInt(),
      storage: json['storage']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (mimeType != null) 'mimeType': mimeType,
        if (size != null) 'size': size,
        if (storage != null) 'storage': storage,
      };

  @override
  List<Object?> get props => [id, name, mimeType, size, storage];
}

class EmailRecipientModel extends Equatable {
  final String value;
  final String label;
  final String name;
  final String role;

  const EmailRecipientModel({
    required this.value,
    required this.label,
    required this.name,
    required this.role,
  });

  factory EmailRecipientModel.fromJson(Map<String, dynamic> json) {
    return EmailRecipientModel(
      value: json['value']?.toString() ?? '',
      label: json['label']?.toString() ?? (json['value']?.toString() ?? ''),
      name: json['name']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'value': value,
        'label': label,
        'name': name,
        'role': role,
      };

  @override
  List<Object?> get props => [value, label, name, role];
}

class ActivityTemplateItemModel extends Equatable {
  final String key;
  final String title;
  final String section;
  final int sortOrder;

  const ActivityTemplateItemModel({
    required this.key,
    required this.title,
    this.section = '',
    this.sortOrder = 0,
  });

  factory ActivityTemplateItemModel.fromJson(Map<String, dynamic> json) {
    return ActivityTemplateItemModel(
      key: json['key']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      section: json['section']?.toString() ?? '',
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        if (section.isNotEmpty) 'section': section,
        'sortOrder': sortOrder,
      };

  @override
  List<Object?> get props => [key, title, section, sortOrder];
}

class ActivityAnswerItemModel extends Equatable {
  final String key;
  final String title;
  final String status; // 'OK', 'ISSUE', 'NA'
  final String remarks;

  const ActivityAnswerItemModel({
    required this.key,
    this.title = '',
    required this.status,
    this.remarks = '',
  });

  factory ActivityAnswerItemModel.fromJson(Map<String, dynamic> json) {
    return ActivityAnswerItemModel(
      key: json['key']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      status: json['status']?.toString().trim().toUpperCase() ?? '',
      remarks: json['remarks']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        if (title.isNotEmpty) 'title': title,
        'status': status,
        'remarks': remarks,
      };

  @override
  List<Object?> get props => [key, title, status, remarks];
}

class MomPointModel extends Equatable {
  final String id;
  final String point;
  final String status; // 'OPEN' or 'DONE'
  final String? issueId;
  final String department;
  final String targetDate;
  final String? completedAt;
  final bool raiseTicket;
  final String? ticketRaisedAt;
  final String? momTicketId;
  final bool internalSaved;
  final String? ticketStatus;
  final String? ticketApiStatus;

  const MomPointModel({
    required this.id,
    required this.point,
    this.status = 'OPEN',
    this.issueId,
    this.department = '',
    required this.targetDate,
    this.completedAt,
    this.raiseTicket = false,
    this.ticketRaisedAt,
    this.momTicketId,
    this.internalSaved = false,
    this.ticketStatus,
    this.ticketApiStatus,
  });

  bool get isDone =>
      status.toUpperCase() == 'DONE' || status.toUpperCase() == 'COMPLETED';

  String? get resolvedTicketId {
    final issue = (issueId ?? '').trim();
    if (issue.isNotEmpty && issue.toLowerCase() != 'null') return issue;
    final momId = (momTicketId ?? '').trim();
    if (momId.isNotEmpty && momId.toLowerCase() != 'null') return momId;
    return null;
  }

  bool get hasRaisedTicket {
    if (raiseTicket || internalSaved) return true;
    if ((resolvedTicketId ?? '').isNotEmpty) return true;
    if ((ticketRaisedAt ?? '').trim().isNotEmpty) return true;
    return (ticketStatus ?? '').trim().isNotEmpty;
  }

  factory MomPointModel.fromJson(Map<String, dynamic> json) {
    String? nonEmpty(dynamic value) {
      final raw = value?.toString().trim() ?? '';
      if (raw.isEmpty || raw.toLowerCase() == 'null') return null;
      return raw;
    }

    final momTicketId = nonEmpty(json['momTicketId']);
    final issueId = nonEmpty(json['issueId']) ?? momTicketId;
    final internalSaved = json['internalSaved'] == true;
    return MomPointModel(
      id: json['id']?.toString() ?? '',
      point: json['point']?.toString() ?? '',
      status: json['status']?.toString().toUpperCase() ?? 'OPEN',
      issueId: issueId,
      department: json['department']?.toString() ?? '',
      targetDate: json['targetDate']?.toString() ?? '',
      completedAt: json['completedAt']?.toString(),
      raiseTicket: json['raiseTicket'] == true || internalSaved,
      ticketRaisedAt: json['ticketRaisedAt']?.toString(),
      momTicketId: momTicketId,
      internalSaved: internalSaved,
      ticketStatus: json['ticketStatus']?.toString(),
      ticketApiStatus: json['ticketApiStatus']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'point': point,
        'status': status,
        if (issueId != null) 'issueId': issueId,
        'department': department,
        'targetDate': targetDate,
        if (completedAt != null) 'completedAt': completedAt,
        'raiseTicket': raiseTicket,
        if (ticketRaisedAt != null) 'ticketRaisedAt': ticketRaisedAt,
        if (momTicketId != null) 'momTicketId': momTicketId,
        'internalSaved': internalSaved,
        if (ticketStatus != null) 'ticketStatus': ticketStatus,
        if (ticketApiStatus != null) 'ticketApiStatus': ticketApiStatus,
      };

  MomPointModel copyWith({
    String? status,
    String? completedAt,
    String? issueId,
    bool? raiseTicket,
    String? ticketRaisedAt,
    String? momTicketId,
    bool? internalSaved,
    String? ticketStatus,
    String? ticketApiStatus,
  }) {
    return MomPointModel(
      id: id,
      point: point,
      status: status ?? this.status,
      issueId: issueId ?? this.issueId,
      department: department,
      targetDate: targetDate,
      completedAt: completedAt ?? this.completedAt,
      raiseTicket: raiseTicket ?? this.raiseTicket,
      ticketRaisedAt: ticketRaisedAt ?? this.ticketRaisedAt,
      momTicketId: momTicketId ?? this.momTicketId,
      internalSaved: internalSaved ?? this.internalSaved,
      ticketStatus: ticketStatus ?? this.ticketStatus,
      ticketApiStatus: ticketApiStatus ?? this.ticketApiStatus,
    );
  }

  @override
  List<Object?> get props => [
        id,
        point,
        status,
        issueId,
        department,
        targetDate,
        completedAt,
        raiseTicket,
        ticketRaisedAt,
        momTicketId,
        internalSaved,
        ticketStatus,
        ticketApiStatus,
      ];
}

class ActivityItemDetailModel extends Equatable {
  final String id;
  final String siteId;
  final String role;
  final String kind;
  final String title;
  final String? assignedToId;
  final String? assignedToName;
  final String? scheduledDate;
  final String? dueDate;
  final String status;
  final String statusLabel;
  final String clientType;
  final String code;
  final String functionLabel;
  final String roleLabel;
  final String frequencyLabel;
  final String priority;
  final String? visitDate;
  final bool? clientMet;
  final String? completionNote;
  final String? completedById;
  final String? completedAt;
  final Map<String, dynamic> mom;
  final Map<String, dynamic> requirements;
  final List<ActivityTemplateItemModel> template;
  final List<ActivityAnswerItemModel> answers;
  final List<MomPointModel> momPoints;

  const ActivityItemDetailModel({
    required this.id,
    required this.siteId,
    required this.role,
    required this.kind,
    required this.title,
    this.assignedToId,
    this.assignedToName,
    this.scheduledDate,
    this.dueDate,
    required this.status,
    required this.statusLabel,
    required this.clientType,
    required this.code,
    required this.functionLabel,
    required this.roleLabel,
    required this.frequencyLabel,
    required this.priority,
    this.visitDate,
    this.clientMet,
    this.completionNote,
    this.completedById,
    this.completedAt,
    this.mom = const {},
    this.requirements = const {},
    this.template = const [],
    this.answers = const [],
    this.momPoints = const [],
  });

  /// Visit / checklist completed. Does not mean MOM email was sent.
  bool get isCompleted =>
      status.toUpperCase() == 'COMPLETED' || completedAt != null;

  /// MOM email has been sent. Visit COMPLETED / status alone ≠ MOM sent.
  bool get isMomSent {
    final sentAt = mom['sentAt']?.toString().trim();
    if (sentAt != null && sentAt.isNotEmpty) return true;
    final messageId = mom['messageId']?.toString().trim();
    if (messageId != null && messageId.isNotEmpty) return true;
    final label = statusLabel.trim().toLowerCase();
    // Do not treat visit "Completed" as MOM sent — only explicit MOM sent markers.
    return label == 'sent' ||
        label == 'mom sent' ||
        label.contains('mom sent');
  }

  bool get isPastDue {
    if (isCompleted || isMomSent) return false;
    final raw = dueDate;
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final due = DateTime.parse(raw.trim());
      final now = DateTime.now();
      final dueDay = DateTime(due.year, due.month, due.day);
      final today = DateTime(now.year, now.month, now.day);
      return dueDay.isBefore(today);
    } catch (_) {
      return false;
    }
  }

  /// Same label as list/card: Completed | Due | Pending | Sent.
  String get displayStatusLabel {
    // MOM email sent → always show Sent (governance + email-only).
    if (isMomSent) return 'Sent';
    if (status.toUpperCase() == 'CLOSED') return 'Completed';
    if (isCompleted) {
      // Visit done, MOM still open — match card "Completed" for visit status,
      // or keep MOM Pending when requirements need MOM.
      final needsMom = requirements['mom'] == true;
      if (needsMom && !isMomSent) return 'MOM Pending';
      return 'Completed';
    }
    if (isPastDue ||
        status.toUpperCase() == 'OVERDUE' ||
        status.toUpperCase() == 'DUE') {
      // Match My Governance list card wording.
      return 'Overdue';
    }
    final label = statusLabel.trim().toLowerCase();
    if (label == 'due' || label == 'overdue') return 'Overdue';
    if (label == 'pending' ||
        label == 'open' ||
        label == 'scheduled' ||
        label == 'assigned' ||
        label == 'upcoming' ||
        label.isEmpty) {
      return 'Pending';
    }
    if (label == 'mom pending') return 'MOM Pending';
    if (label == 'completed' || label == 'sent') {
      return statusLabel.trim();
    }
    // Never surface Assigned / Scheduled on detail header.
    return 'Pending';
  }

  String get displayStatusKey {
    final label = displayStatusLabel.toLowerCase();
    if (label == 'completed' || label == 'sent') return 'COMPLETED';
    if (label == 'due' || label == 'overdue') return 'OVERDUE';
    if (label == 'mom pending') return 'MOM_PENDING';
    return 'PENDING';
  }

  /// Normalize API/list status to card labels (OPEN/Assigned → Pending).
  static String _resolveListStatusLabel({
    required String status,
    String? dueDate,
    String? apiLabel,
    String? completedAt,
  }) {
    final upper = status.trim().toUpperCase();
    final done = upper == 'COMPLETED' ||
        upper == 'CLOSED' ||
        upper == 'DONE' ||
        (completedAt != null && completedAt.trim().isNotEmpty);
    if (done) return 'Completed';

    bool pastDue = false;
    if (dueDate != null && dueDate.trim().isNotEmpty) {
      try {
        final due = DateTime.parse(dueDate.trim());
        final now = DateTime.now();
        final dueDay = DateTime(due.year, due.month, due.day);
        final today = DateTime(now.year, now.month, now.day);
        pastDue = dueDay.isBefore(today);
      } catch (_) {}
    }
    if (upper == 'OVERDUE' || upper == 'DUE' || pastDue) return 'Due';

    final label = (apiLabel ?? '').trim().toLowerCase();
    if (label == 'due' || label == 'overdue') return 'Due';
    if (label == 'mom pending') return 'MOM Pending';
    if (label == 'completed' || label == 'sent') {
      return apiLabel!.trim();
    }
    // OPEN / SCHEDULED / ASSIGNED / empty → Pending
    return 'Pending';
  }

  /// MMR / MIS and R&R activities bypass checklist / site visit steps and only
  /// expose the Send Email with attachments flow.
  bool get isEmailOnlyActivity {
    final k = kind.trim().toUpperCase();
    if (k == 'MIS' ||
        k == 'MMR' ||
        k == 'MMR / MIS' ||
        k == 'MIS,MMR' ||
        k == 'RR' ||
        k == 'R&R') {
      return true;
    }
    final t = title.trim().toUpperCase();
    return t.startsWith('MMR / MIS ACTIVITY') || t.startsWith('R&R ACTIVITY');
  }

  bool get isRrActivity {
    final k = kind.trim().toUpperCase();
    if (k == 'RR' || k == 'R&R') return true;
    return title.trim().toUpperCase().startsWith('R&R ACTIVITY');
  }

  bool get isMmrMisActivity => isEmailOnlyActivity && !isRrActivity;

  bool get isMachineTechnician =>
      role.trim().toUpperCase() == 'MACHINE_TECHNICIAN';

  String get emailActivityTypeLabel {
    if (isMmrMisActivity) return 'MMR / MIS Activity';
    if (isRrActivity) return 'R&R Activity';
    return functionLabel;
  }

  List<EmailAttachmentModel> get momAttachments {
    final raw = mom['attachments'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => EmailAttachmentModel.fromJson(Map<String, dynamic>.from(m)))
        .where((a) => a.id.isNotEmpty)
        .toList(growable: false);
  }

  int get totalPoints => momPoints.length;
  int get completedPoints => momPoints.where((p) => p.isDone).length;
  int get pendingPoints => momPoints.where((p) => !p.isDone).length;

  factory ActivityItemDetailModel.fromJson(Map<String, dynamic> json) {
    // Parse clientMet from completionNote if not directly present
    bool? clientMetParsed;
    final note = json['completionNote']?.toString() ?? '';
    if (json.containsKey('clientMet') && json['clientMet'] is bool) {
      clientMetParsed = json['clientMet'] as bool;
    } else if (note.contains('Client met: Yes')) {
      clientMetParsed = true;
    } else if (note.contains('Client met: No')) {
      clientMetParsed = false;
    }

    final rawMom = json['mom'] is Map
        ? Map<String, dynamic>.from(json['mom'] as Map)
        : const <String, dynamic>{};

    final pointsList = <MomPointModel>[];
    if (rawMom['points'] is List) {
      for (final p in rawMom['points'] as List) {
        if (p is Map) {
          pointsList.add(MomPointModel.fromJson(Map<String, dynamic>.from(p)));
        }
      }
    }

    final templateList = <ActivityTemplateItemModel>[];
    if (json['template'] is List) {
      for (final t in json['template'] as List) {
        if (t is Map) {
          templateList.add(ActivityTemplateItemModel.fromJson(Map<String, dynamic>.from(t)));
        }
      }
    }

    final answersList = <ActivityAnswerItemModel>[];
    if (json['answers'] is List) {
      for (final a in json['answers'] as List) {
        if (a is Map) {
          answersList.add(ActivityAnswerItemModel.fromJson(Map<String, dynamic>.from(a)));
        }
      }
    }

    return ActivityItemDetailModel(
      id: json['id']?.toString() ?? '',
      siteId: json['siteId']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'GOVERNANCE',
      title: HiveStorage.replaceMachineTechnicianLabel(
        json['title']?.toString() ?? 'Governance Visit',
      ),
      assignedToId: json['assignedToId']?.toString(),
      assignedToName: json['assignedToName']?.toString(),
      scheduledDate: json['scheduledDate']?.toString(),
      dueDate: json['dueDate']?.toString(),
      status: json['status']?.toString().toUpperCase() ?? 'OPEN',
      statusLabel: _resolveListStatusLabel(
        status: json['status']?.toString().toUpperCase() ?? 'OPEN',
        dueDate: json['dueDate']?.toString(),
        apiLabel: json['statusLabel']?.toString(),
        completedAt: json['completedAt']?.toString(),
      ),
      clientType: json['clientType']?.toString() ?? 'A',
      code: json['code']?.toString() ?? 'ACT-00000',
      functionLabel: HiveStorage.replaceMachineTechnicianLabel(
        () {
          final raw = json['functionLabel']?.toString() ?? 'CRRM';
          return HiveStorage.isMachineTechnicianRole(raw) ||
                  HiveStorage.isMachineTechnicianRole(json['role']?.toString())
              ? HiveStorage.scmEquipmentDisplayLabel
              : raw;
        }(),
      ),
      roleLabel: () {
        final role = json['role']?.toString() ?? '';
        final apiLabel = json['roleLabel']?.toString().trim() ?? '';
        if (HiveStorage.isMachineTechnicianRole(role) ||
            HiveStorage.isMachineTechnicianRole(apiLabel)) {
          return HiveStorage.scmEquipmentDisplayLabel;
        }
        if (apiLabel.isNotEmpty) {
          return HiveStorage.replaceMachineTechnicianLabel(apiLabel);
        }
        return 'CRRM / Super Admin';
      }(),
      frequencyLabel: json['frequencyLabel']?.toString() ?? 'Quarterly',
      priority: json['priority']?.toString() ?? 'Medium',
      visitDate: json['visitDate']?.toString(),
      clientMet: clientMetParsed,
      completionNote: json['completionNote']?.toString(),
      completedById: json['completedById']?.toString(),
      completedAt: json['completedAt']?.toString(),
      mom: rawMom,
      requirements: json['requirements'] is Map
          ? Map<String, dynamic>.from(json['requirements'] as Map)
          : const {},
      template: templateList,
      answers: answersList,
      momPoints: pointsList,
    );
  }

  ActivityItemDetailModel copyWith({
    String? status,
    String? statusLabel,
    String? visitDate,
    bool? clientMet,
    String? completionNote,
    String? completedById,
    String? completedAt,
    String? assignedToId,
    String? assignedToName,
    Map<String, dynamic>? mom,
    List<ActivityTemplateItemModel>? template,
    List<ActivityAnswerItemModel>? answers,
    List<MomPointModel>? momPoints,
  }) {
    return ActivityItemDetailModel(
      id: id,
      siteId: siteId,
      role: role,
      kind: kind,
      title: title,
      assignedToId: assignedToId ?? this.assignedToId,
      assignedToName: assignedToName ?? this.assignedToName,
      scheduledDate: scheduledDate,
      dueDate: dueDate,
      status: status ?? this.status,
      statusLabel: statusLabel ?? this.statusLabel,
      clientType: clientType,
      code: code,
      functionLabel: functionLabel,
      roleLabel: roleLabel,
      frequencyLabel: frequencyLabel,
      priority: priority,
      visitDate: visitDate ?? this.visitDate,
      clientMet: clientMet ?? this.clientMet,
      completionNote: completionNote ?? this.completionNote,
      completedById: completedById ?? this.completedById,
      completedAt: completedAt ?? this.completedAt,
      mom: mom ?? this.mom,
      requirements: requirements,
      template: template ?? this.template,
      answers: answers ?? this.answers,
      momPoints: momPoints ?? this.momPoints,
    );
  }

  /// Complete/send responses often omit assignee — keep prior ids/names.
  ActivityItemDetailModel withAssigneeFallback(ActivityItemDetailModel prior) {
    final id = assignedToId?.trim() ?? '';
    final name = assignedToName?.trim() ?? '';
    if (id.isNotEmpty && name.isNotEmpty) return this;
    return copyWith(
      assignedToId: id.isNotEmpty ? id : prior.assignedToId,
      assignedToName: name.isNotEmpty ? name : prior.assignedToName,
    );
  }

  @override
  List<Object?> get props => [
        id,
        siteId,
        role,
        title,
        status,
        statusLabel,
        code,
        visitDate,
        clientMet,
        completionNote,
        completedAt,
        mom,
        template,
        answers,
        momPoints,
      ];
}

class ActivitySiteDetailModel extends Equatable {
  final String id;
  final String name;
  final String code;
  final String clientName;
  final String? clientGroupId;
  final String? clientEmail;
  final String? contactPersonName;
  final String? contactPhone;
  final String city;
  final String state;
  final String? zoneId;
  final String? groupId;
  final String? clusterId;
  final String status;
  final List<EmailRecipientModel> contactEmails;
  final List<EmailRecipientModel> ccEmails;
  /// Site machinery — used for Machine Technician Equipment / PPM checklist.
  final List<MachineryItemModel> machinery;

  const ActivitySiteDetailModel({
    required this.id,
    required this.name,
    required this.code,
    required this.clientName,
    this.clientGroupId,
    this.clientEmail,
    this.contactPersonName,
    this.contactPhone,
    required this.city,
    required this.state,
    this.zoneId,
    this.groupId,
    this.clusterId,
    required this.status,
    this.contactEmails = const [],
    this.ccEmails = const [],
    this.machinery = const [],
  });

  /// PPM-applicable machines (falls back to all when none flagged).
  List<MachineryItemModel> get ppmMachinery {
    final ppm = machinery.where((m) => m.ppmApplicable).toList();
    return ppm.isNotEmpty ? ppm : machinery;
  }

  factory ActivitySiteDetailModel.fromJson(Map<String, dynamic> json) {
    final contacts = <EmailRecipientModel>[];
    if (json['contactEmails'] is List) {
      for (final c in json['contactEmails'] as List) {
        if (c is Map) {
          contacts.add(EmailRecipientModel.fromJson(Map<String, dynamic>.from(c)));
        }
      }
    }
    // Fallback if contactEmails empty but clientEmail present
    if (contacts.isEmpty && json['clientEmail'] != null && json['clientEmail'].toString().isNotEmpty) {
      contacts.add(EmailRecipientModel(
        value: json['clientEmail'].toString(),
        label: '${json['contactPersonName'] ?? json['clientName'] ?? 'Client'} · ${json['clientEmail']}',
        name: json['contactPersonName']?.toString() ?? '',
        role: 'CLIENT',
      ));
    }

    final ccs = <EmailRecipientModel>[];
    if (json['ccEmails'] is List) {
      for (final c in json['ccEmails'] as List) {
        if (c is Map) {
          ccs.add(EmailRecipientModel.fromJson(Map<String, dynamic>.from(c)));
        }
      }
    }

    final machineryList = <MachineryItemModel>[];
    if (json['machinery'] is List) {
      for (final m in json['machinery'] as List) {
        if (m is Map) {
          machineryList.add(
            MachineryItemModel.fromJson(Map<String, dynamic>.from(m)),
          );
        }
      }
    }

    return ActivitySiteDetailModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      clientName: json['clientName']?.toString() ?? (json['name']?.toString() ?? ''),
      clientGroupId: json['clientGroupId']?.toString(),
      clientEmail: json['clientEmail']?.toString(),
      contactPersonName: json['contactPersonName']?.toString(),
      contactPhone: json['contactPhone']?.toString(),
      city: json['city']?.toString() ?? 'NA',
      state: json['state']?.toString() ?? 'NA',
      zoneId: json['zoneId']?.toString(),
      groupId: json['groupId']?.toString(),
      clusterId: json['clusterId']?.toString(),
      status: json['status']?.toString() ?? 'LIVE',
      contactEmails: contacts,
      ccEmails: ccs,
      machinery: machineryList,
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        code,
        clientName,
        clientEmail,
        contactPersonName,
        zoneId,
        contactEmails,
        ccEmails,
        machinery,
      ];
}

class ActivityDetailModel extends Equatable {
  final ActivityItemDetailModel activity;
  final ActivitySiteDetailModel site;
  final List<dynamic> approvals;
  final List<dynamic> openItems;

  const ActivityDetailModel({
    required this.activity,
    required this.site,
    this.approvals = const [],
    this.openItems = const [],
  });

  bool get isCompleted => activity.isCompleted;
  String? get completedAt => activity.completedAt;

  factory ActivityDetailModel.fromJson(Map<String, dynamic> json) {
    return ActivityDetailModel(
      activity: ActivityItemDetailModel.fromJson(
        json['activity'] is Map ? Map<String, dynamic>.from(json['activity'] as Map) : const {},
      ),
      site: ActivitySiteDetailModel.fromJson(
        json['site'] is Map ? Map<String, dynamic>.from(json['site'] as Map) : const {},
      ),
      approvals: json['approvals'] is List ? List.from(json['approvals'] as List) : const [],
      openItems: json['openItems'] is List ? List.from(json['openItems'] as List) : const [],
    );
  }

  ActivityDetailModel copyWith({
    ActivityItemDetailModel? activity,
    ActivitySiteDetailModel? site,
    List<dynamic>? approvals,
    List<dynamic>? openItems,
  }) {
    return ActivityDetailModel(
      activity: activity ?? this.activity,
      site: site ?? this.site,
      approvals: approvals ?? this.approvals,
      openItems: openItems ?? this.openItems,
    );
  }

  @override
  List<Object?> get props => [activity, site, approvals, openItems];
}

