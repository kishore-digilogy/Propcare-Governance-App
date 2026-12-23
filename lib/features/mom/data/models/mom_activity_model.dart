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

const _kWeekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// Individual major point item in a MOM.
class MomPointModel {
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
    this.id = '',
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
        if (department.isNotEmpty) 'department': department,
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
    String? id,
    String? point,
    String? status,
    String? issueId,
    String? department,
    String? targetDate,
    String? completedAt,
    bool? raiseTicket,
    String? ticketRaisedAt,
    String? momTicketId,
    bool? internalSaved,
    String? ticketStatus,
    String? ticketApiStatus,
  }) {
    return MomPointModel(
      id: id ?? this.id,
      point: point ?? this.point,
      status: status ?? this.status,
      issueId: issueId ?? this.issueId,
      department: department ?? this.department,
      targetDate: targetDate ?? this.targetDate,
      completedAt: completedAt ?? this.completedAt,
      raiseTicket: raiseTicket ?? this.raiseTicket,
      ticketRaisedAt: ticketRaisedAt ?? this.ticketRaisedAt,
      momTicketId: momTicketId ?? this.momTicketId,
      internalSaved: internalSaved ?? this.internalSaved,
      ticketStatus: ticketStatus ?? this.ticketStatus,
      ticketApiStatus: ticketApiStatus ?? this.ticketApiStatus,
    );
  }

  /// Formatted target date e.g. "2 Nov 2026 MON" or "30 Oct 2026"
  String formattedTargetDate({bool includeWeekday = true}) {
    if (targetDate.isEmpty) return 'Select date';
    try {
      final dt = DateTime.parse(targetDate);
      final monthName = _kMonths[dt.month - 1];
      if (includeWeekday) {
        final weekdayName = _kWeekdays[dt.weekday - 1];
        return '${dt.day} $monthName ${dt.year} $weekdayName';
      }
      return '${dt.day} $monthName ${dt.year}';
    } catch (_) {
      return targetDate;
    }
  }
}

/// MOM container inside an activity.
class MomDetailInfoModel {
  final List<String> to;
  final List<String> cc;
  final String subject;
  final String body;
  final String meetingAttendees;
  final String clientAttendees;
  final List<MomPointModel> points;
  final String closing;
  final String? sentAt;
  final String? messageId;

  const MomDetailInfoModel({
    this.to = const [],
    this.cc = const [],
    this.subject = '',
    this.body = '',
    this.meetingAttendees = '',
    this.clientAttendees = '',
    this.points = const [],
    this.closing = '',
    this.sentAt,
    this.messageId,
  });

  factory MomDetailInfoModel.fromJson(Map<String, dynamic> json) {
    final rawTo = json['to'] as List<dynamic>? ?? [];
    final toList = rawTo.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();

    final rawCc = json['cc'] as List<dynamic>? ?? [];
    final ccList = rawCc.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();

    final rawPoints = json['points'] as List<dynamic>? ?? [];
    final pointsList = <MomPointModel>[];
    for (final p in rawPoints) {
      if (p is Map) {
        pointsList.add(MomPointModel.fromJson(Map<String, dynamic>.from(p)));
      }
    }

    return MomDetailInfoModel(
      to: toList,
      cc: ccList,
      subject: json['subject']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      meetingAttendees: json['meetingAttendees']?.toString() ?? '',
      clientAttendees: json['clientAttendees']?.toString() ?? '',
      points: pointsList,
      closing: json['closing']?.toString() ?? '',
      sentAt: json['sentAt']?.toString(),
      messageId: json['messageId']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'to': to,
        'cc': cc,
        'subject': subject,
        if (body.isNotEmpty) 'body': body,
        if (meetingAttendees.isNotEmpty) 'meetingAttendees': meetingAttendees,
        if (clientAttendees.isNotEmpty) 'clientAttendees': clientAttendees,
        'points': points.map((p) => p.toJson()).toList(),
        'closing': closing,
        if (sentAt != null) 'sentAt': sentAt,
        if (messageId != null) 'messageId': messageId,
      };

  /// Sent when server recorded send timestamp or message id.
  bool get isSent {
    final at = sentAt?.trim() ?? '';
    if (at.isNotEmpty) return true;
    final mid = messageId?.trim() ?? '';
    return mid.isNotEmpty;
  }

  MomDetailInfoModel copyWith({
    List<String>? to,
    List<String>? cc,
    String? subject,
    String? body,
    String? meetingAttendees,
    String? clientAttendees,
    List<MomPointModel>? points,
    String? closing,
    String? sentAt,
    String? messageId,
  }) {
    return MomDetailInfoModel(
      to: to ?? this.to,
      cc: cc ?? this.cc,
      subject: subject ?? this.subject,
      body: body ?? this.body,
      meetingAttendees: meetingAttendees ?? this.meetingAttendees,
      clientAttendees: clientAttendees ?? this.clientAttendees,
      points: points ?? this.points,
      closing: closing ?? this.closing,
      sentAt: sentAt ?? this.sentAt,
      messageId: messageId ?? this.messageId,
    );
  }
}

/// Full activity model for MOM handling.
class MomActivityModel {
  final String id;
  final String siteId;
  final String siteName;
  final String siteCode;
  final String siteCity;
  final String zoneId;
  final String zoneName;
  final String clusterId;
  final String clusterName;
  final String role;
  final String roleLabel;
  final String kind;
  final String title;
  final String code;
  final String scheduledDate;
  final String dueDate;
  final String? visitDate;
  final String status;
  final String statusLabel;
  final String? assignedToId;
  final String? assignedToName;
  final String frequencyLabel;
  final String priority;
  final String clientType;
  final MomDetailInfoModel mom;
  final List<dynamic> answers;
  final int actionCompleted;
  final int actionPending;

  const MomActivityModel({
    required this.id,
    required this.siteId,
    required this.siteName,
    this.siteCode = '',
    this.siteCity = '',
    this.zoneId = '',
    this.zoneName = '',
    this.clusterId = '',
    this.clusterName = '',
    required this.role,
    required this.roleLabel,
    required this.kind,
    required this.title,
    required this.code,
    required this.scheduledDate,
    required this.dueDate,
    this.visitDate,
    required this.status,
    required this.statusLabel,
    this.assignedToId,
    this.assignedToName,
    this.frequencyLabel = 'Quarterly',
    this.priority = 'Medium',
    this.clientType = 'A',
    required this.mom,
    this.answers = const [],
    this.actionCompleted = 0,
    this.actionPending = 0,
  });

  factory MomActivityModel.fromJson(Map<String, dynamic> json) {
    final rawMom = json['mom'];
    final momInfo = rawMom is Map
        ? MomDetailInfoModel.fromJson(Map<String, dynamic>.from(rawMom))
        : const MomDetailInfoModel();

    return MomActivityModel(
      id: json['id']?.toString() ?? '',
      siteId: json['siteId']?.toString() ?? '',
      siteName: json['siteName']?.toString() ?? '',
      siteCode: json['siteCode']?.toString() ?? '',
      siteCity: json['siteCity']?.toString() ?? '',
      zoneId: json['zoneId']?.toString() ?? '',
      zoneName: json['zoneName']?.toString() ?? '',
      clusterId: json['clusterId']?.toString() ?? '',
      clusterName: json['clusterName']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      roleLabel: json['roleLabel']?.toString() ?? (json['role']?.toString() ?? ''),
      kind: json['kind']?.toString() ?? 'GOVERNANCE',
      title: json['title']?.toString() ?? 'Governance Visit',
      code: json['code']?.toString() ?? '',
      scheduledDate: json['scheduledDate']?.toString() ?? '',
      dueDate: json['dueDate']?.toString() ?? '',
      visitDate: json['visitDate']?.toString() ?? json['scheduledDate']?.toString(),
      status: json['status']?.toString() ?? 'OPEN',
      statusLabel: json['statusLabel']?.toString() ?? '',
      assignedToId: json['assignedToId']?.toString(),
      assignedToName: json['assignedToName']?.toString(),
      frequencyLabel: json['frequencyLabel']?.toString() ??
          (json['frequency'] is Map
              ? (json['frequency']['count'] == 3 ? 'Quarterly' : 'Monthly')
              : 'Quarterly'),
      priority: json['priority']?.toString() ?? 'Medium',
      clientType: json['siteClientType']?.toString() ?? json['clientType']?.toString() ?? 'A',
      mom: momInfo,
      answers: json['answers'] as List<dynamic>? ?? const [],
      actionCompleted: _asInt(json['actionCompleted']),
      actionPending: _asInt(json['actionPending']),
    );
  }

  static int _asInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  int get totalPoints => mom.points.length;
  int get completedPoints => mom.points.where((p) => p.isDone).length;
  int get pendingPoints => mom.points.where((p) => !p.isDone).length;

  /// Whether MOM mail was sent (visit COMPLETED ≠ MOM sent).
  bool get isSent {
    if (mom.isSent) return true;
    final label = statusLabel.trim().toLowerCase();
    return label == 'sent' ||
        label == 'mom sent' ||
        label.contains('mom sent');
  }

  /// Whether MOM is pending (visit done / listed on MOM page, mail not sent)
  bool get isPending => !isSent;

  /// Formatted sent at string e.g. "25 Nov 2026, 10:49 Am"
  String get formattedSentAt {
    if (mom.sentAt == null || mom.sentAt!.isEmpty) return '';
    try {
      final dt = DateTime.parse(mom.sentAt!).toLocal();
      final monthName = _kMonths[dt.month - 1];
      final hour = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
      final amPm = dt.hour >= 12 ? 'Pm' : 'Am';
      final minute = dt.minute.toString().padLeft(2, '0');
      return '${dt.day} $monthName ${dt.year}, $hour:$minute $amPm';
    } catch (_) {
      return mom.sentAt!;
    }
  }

  /// Formatted visit date e.g. "30 Oct 2026"
  String get formattedVisitDate {
    final raw = visitDate ?? scheduledDate;
    if (raw.isEmpty) return '—';
    try {
      final dt = DateTime.parse(raw);
      final monthName = _kMonths[dt.month - 1];
      return '${dt.day} $monthName ${dt.year}';
    } catch (_) {
      return raw;
    }
  }

  /// Formatted due date e.g. "6 Nov 2026"
  String get formattedDueDate {
    if (dueDate.isEmpty) return '—';
    try {
      final dt = DateTime.parse(dueDate);
      final monthName = _kMonths[dt.month - 1];
      return '${dt.day} $monthName ${dt.year}';
    } catch (_) {
      return dueDate;
    }
  }

  /// Default generated subject string
  String generateDefaultSubject(String siteName) {
    final vDate = formattedVisitDate;
    return 'Site walkaround MOM - $siteName - $vDate';
  }

  MomActivityModel copyWith({
    String? id,
    String? siteId,
    String? siteName,
    String? siteCode,
    String? siteCity,
    String? zoneName,
    String? clusterName,
    String? role,
    String? roleLabel,
    String? kind,
    String? title,
    String? code,
    String? scheduledDate,
    String? dueDate,
    String? visitDate,
    String? status,
    String? statusLabel,
    String? assignedToId,
    String? assignedToName,
    String? frequencyLabel,
    String? priority,
    String? clientType,
    MomDetailInfoModel? mom,
    List<dynamic>? answers,
    int? actionCompleted,
    int? actionPending,
  }) {
    return MomActivityModel(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      siteName: siteName ?? this.siteName,
      siteCode: siteCode ?? this.siteCode,
      siteCity: siteCity ?? this.siteCity,
      zoneName: zoneName ?? this.zoneName,
      clusterName: clusterName ?? this.clusterName,
      role: role ?? this.role,
      roleLabel: roleLabel ?? this.roleLabel,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      code: code ?? this.code,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      dueDate: dueDate ?? this.dueDate,
      visitDate: visitDate ?? this.visitDate,
      status: status ?? this.status,
      statusLabel: statusLabel ?? this.statusLabel,
      assignedToId: assignedToId ?? this.assignedToId,
      assignedToName: assignedToName ?? this.assignedToName,
      frequencyLabel: frequencyLabel ?? this.frequencyLabel,
      priority: priority ?? this.priority,
      clientType: clientType ?? this.clientType,
      mom: mom ?? this.mom,
      answers: answers ?? this.answers,
      actionCompleted: actionCompleted ?? this.actionCompleted,
      actionPending: actionPending ?? this.actionPending,
    );
  }
}
