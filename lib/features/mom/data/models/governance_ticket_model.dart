/// Ticket raised or saved from a Governance / MOM action point.
class GovernanceTicketModel {
  final String id;
  final String activityId;
  final String company;
  final String zone;
  final String cluster;
  final String department;
  final String issueDescription;
  final String targetDate;
  final String ticketStatus; // INTERNAL | CREATED | FAILED | COMPANY NOT FOUND
  final String? status; // OPEN | COMPLETED | PENDING | null
  final String? ticketNumber;
  final String? ticketId;
  final String? reason;
  final String? priority;
  final String? createdAt;
  final String? pointId;
  final String? momTicketId;
  final bool internal;
  final bool raiseTicket;
  final bool internalSaved;
  /// True when this row came from the tickets API `local` list (not raised).
  final bool fromLocal;

  const GovernanceTicketModel({
    required this.id,
    required this.activityId,
    required this.company,
    required this.zone,
    required this.cluster,
    required this.department,
    required this.issueDescription,
    required this.targetDate,
    required this.ticketStatus,
    this.status,
    this.ticketNumber,
    this.ticketId,
    this.reason,
    this.priority,
    this.createdAt,
    this.pointId,
    this.momTicketId,
    this.internal = false,
    this.raiseTicket = false,
    this.internalSaved = false,
    this.fromLocal = false,
  });

  String get resolvedMomTicketId {
    final momId = (momTicketId ?? '').trim();
    if (momId.isNotEmpty) return momId;
    return id.trim();
  }

  bool get isInternal =>
      internal ||
      internalSaved ||
      ticketStatus.toUpperCase() == 'INTERNAL';

  bool get isCreated => ticketStatus.toUpperCase() == 'CREATED';

  bool get isFailed {
    if (isInternal) return false;
    final ticket = ticketStatus.toUpperCase();
    if (ticket == 'FAILED' || ticket.contains('NOT FOUND')) return true;
    final why = (reason ?? '').trim();
    return why.isNotEmpty && (ticketNumber ?? '').trim().isEmpty;
  }

  bool get isPendingStatus =>
      (status ?? '').toUpperCase() == 'PENDING' || isFailed;

  bool get isCompleted {
    final raw = (status ?? '').trim().toUpperCase();
    return raw == 'COMPLETED' || raw == 'DONE';
  }

  bool get looksRaised {
    if (raiseTicket && !isInternal) return true;
    if (isCreated) return true;
    if ((ticketNumber ?? '').trim().isNotEmpty) return true;
    final externalId = (ticketId ?? '').trim();
    return externalId.isNotEmpty && externalId.toLowerCase() != 'null';
  }

  /// Raised tickets vs internally saved points that were not raised.
  bool get showAsRaised {
    if (looksRaised) return true;
    if (fromLocal || isInternal) return false;
    return true;
  }

  factory GovernanceTicketModel.fromJson(Map<String, dynamic> json) {
    final momTicketId = json['momTicketId']?.toString() ??
        json['id']?.toString();
    return GovernanceTicketModel(
      id: momTicketId ?? '',
      activityId: json['activity_id']?.toString() ??
          json['activityId']?.toString() ??
          '',
      company: json['company']?.toString() ?? '',
      zone: json['zone']?.toString() ?? '',
      cluster: json['cluster']?.toString() ?? '',
      department: json['department']?.toString() ?? '',
      issueDescription: json['issue_description']?.toString() ??
          json['issueDescription']?.toString() ??
          json['point']?.toString() ??
          json['issue']?.toString() ??
          '',
      targetDate: json['target_date']?.toString() ??
          json['targetDate']?.toString() ??
          '',
      ticketStatus: (json['ticketStatus'] ??
              json['ticket_status'] ??
              '')
          .toString()
          .toUpperCase(),
      status: json['ticketApiStatus']?.toString() ?? json['status']?.toString(),
      ticketNumber: json['ticket_number']?.toString() ??
          json['ticketNumber']?.toString(),
      ticketId: json['ticketId']?.toString() ??
          json['externalId']?.toString() ??
          json['ticket_id']?.toString(),
      reason: json['ticketReason']?.toString() ?? json['reason']?.toString(),
      priority: json['priority']?.toString(),
      createdAt: json['ticketRaisedAt']?.toString() ??
          json['savedAt']?.toString() ??
          json['created_at']?.toString() ??
          json['createdAt']?.toString(),
      pointId: json['pointId']?.toString(),
      momTicketId: momTicketId,
      internal: json['internal'] == true,
      raiseTicket: json['raiseTicket'] == true,
      internalSaved: json['internalSaved'] == true,
      fromLocal: json['_fromLocal'] == true || json['fromLocal'] == true,
    );
  }

  GovernanceTicketModel copyWith({
    String? status,
    bool? fromLocal,
  }) {
    return GovernanceTicketModel(
      id: id,
      activityId: activityId,
      company: company,
      zone: zone,
      cluster: cluster,
      department: department,
      issueDescription: issueDescription,
      targetDate: targetDate,
      ticketStatus: ticketStatus,
      status: status ?? this.status,
      ticketNumber: ticketNumber,
      ticketId: ticketId,
      reason: reason,
      priority: priority,
      createdAt: createdAt,
      pointId: pointId,
      momTicketId: momTicketId,
      internal: internal,
      raiseTicket: raiseTicket,
      internalSaved: internalSaved,
      fromLocal: fromLocal ?? this.fromLocal,
    );
  }
}

/// Keep one row per ticket id.
List<GovernanceTicketModel> uniqueGovernanceTickets(
  List<GovernanceTicketModel> tickets,
) {
  final seen = <String>{};
  final out = <GovernanceTicketModel>[];
  for (final ticket in tickets) {
    final id = ticket.resolvedMomTicketId.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    out.add(ticket);
  }
  return out;
}

List<GovernanceTicketModel> parseMomTicketMaps(
  dynamic raw, {
  required bool fromLocal,
}) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map((e) {
    final json = Map<String, dynamic>.from(e);
    json['_fromLocal'] = fromLocal;
    return GovernanceTicketModel.fromJson(json);
  }).toList();
}

/// Read both `records` (raised) and `local` (not raised) from GET `/mom/tickets`.
List<GovernanceTicketModel> parseActivityMomTickets(dynamic data) {
  dynamic payload = data;
  if (payload is Map && payload['data'] is Map) {
    payload = payload['data'];
  }
  if (payload is List) {
    return uniqueGovernanceTickets(parseMomTicketMaps(payload, fromLocal: false));
  }
  if (payload is! Map) return const [];

  final records = parseMomTicketMaps(
    payload['records'] ?? payload['items'] ?? payload['tickets'],
    fromLocal: false,
  );
  final local = parseMomTicketMaps(payload['local'], fromLocal: true);
  return mergeMomTicketBuckets(records: records, local: local);
}

/// Keep raised rows first, then internally saved rows. Duplicate ids appear once.
List<GovernanceTicketModel> mergeMomTicketBuckets({
  required List<GovernanceTicketModel> records,
  required List<GovernanceTicketModel> local,
}) {
  final recordsById = <String, GovernanceTicketModel>{};
  for (final ticket in uniqueGovernanceTickets(records)) {
    recordsById[ticket.resolvedMomTicketId.trim()] = ticket.copyWith(
      fromLocal: false,
    );
  }
  final localById = <String, GovernanceTicketModel>{};
  for (final ticket in uniqueGovernanceTickets(local)) {
    localById[ticket.resolvedMomTicketId.trim()] = ticket.copyWith(
      fromLocal: true,
    );
  }

  final raised = <GovernanceTicketModel>[];
  final saved = <GovernanceTicketModel>[];
  final seen = <String>{};

  void place(GovernanceTicketModel ticket) {
    final id = ticket.resolvedMomTicketId.trim();
    if (id.isEmpty || !seen.add(id)) return;
    if (ticket.showAsRaised) {
      raised.add(ticket.copyWith(fromLocal: false));
    } else {
      saved.add(ticket.copyWith(fromLocal: true));
    }
  }

  for (final ticket in recordsById.values) {
    final localCopy = localById[ticket.resolvedMomTicketId.trim()];
    if (localCopy != null && !ticket.looksRaised && !localCopy.looksRaised) {
      place(localCopy);
    } else {
      place(ticket);
    }
  }
  for (final ticket in localById.values) {
    place(ticket);
  }
  return [...raised, ...saved];
}

/// Strip optional `ticket-` prefix so MOM point ids match ticket records.
String normalizeGovernanceTicketKey(String? id) {
  if (id == null || id.isEmpty) return '';
  return id.replaceFirst(RegExp(r'^ticket-', caseSensitive: false), '');
}
