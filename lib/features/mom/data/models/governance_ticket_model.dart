/// Ticket raised from a Governance / MOM action point.
class GovernanceTicketModel {
  final String id;
  final String activityId;
  final String company;
  final String zone;
  final String cluster;
  final String department;
  final String issueDescription;
  final String targetDate;
  final String ticketStatus; // CREATED | FAILED
  final String? status; // OPEN | PENDING | null
  final String? ticketNumber;
  final String? ticketId;
  final String? reason;
  final String? priority;
  final String? createdAt;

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
  });

  bool get isCreated => ticketStatus.toUpperCase() == 'CREATED';
  bool get isFailed => ticketStatus.toUpperCase() == 'FAILED';
  bool get isPendingStatus =>
      (status ?? '').toUpperCase() == 'PENDING' || isFailed;

  factory GovernanceTicketModel.fromJson(Map<String, dynamic> json) {
    return GovernanceTicketModel(
      id: json['id']?.toString() ?? '',
      activityId: json['activity_id']?.toString() ??
          json['activityId']?.toString() ??
          '',
      company: json['company']?.toString() ?? '',
      zone: json['zone']?.toString() ?? '',
      cluster: json['cluster']?.toString() ?? '',
      department: json['department']?.toString() ?? '',
      issueDescription: json['issue_description']?.toString() ??
          json['issueDescription']?.toString() ??
          '',
      targetDate: json['target_date']?.toString() ??
          json['targetDate']?.toString() ??
          '',
      ticketStatus: (json['ticket_status'] ?? json['ticketStatus'] ?? '')
          .toString()
          .toUpperCase(),
      status: json['status']?.toString(),
      ticketNumber: json['ticket_number']?.toString() ??
          json['ticketNumber']?.toString(),
      ticketId:
          json['ticket_id']?.toString() ?? json['ticketId']?.toString(),
      reason: json['reason']?.toString(),
      priority: json['priority']?.toString(),
      createdAt:
          json['created_at']?.toString() ?? json['createdAt']?.toString(),
    );
  }
}

/// Strip optional `ticket-` prefix so MOM point ids match ticket records.
String normalizeGovernanceTicketKey(String? id) {
  if (id == null || id.isEmpty) return '';
  return id.replaceFirst(RegExp(r'^ticket-', caseSensitive: false), '');
}
