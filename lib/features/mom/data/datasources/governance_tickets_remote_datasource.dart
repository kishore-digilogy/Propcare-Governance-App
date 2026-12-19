import 'package:dio/dio.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/dio_client.dart';
import '../models/governance_ticket_model.dart';

/// MOM ticket APIs:
/// - GET `/activities/{id}/mom/tickets`
/// - POST `/activities/{id}/mom/internal-ticket` (Operations save)
/// - POST PropCare `/tickets/governance` then POST `/activities/{id}/mom/raise-ticket/store`
/// - PATCH `/mom-tickets/{id}` (internal status)
abstract class GovernanceTicketsRemoteDataSource {
  Future<List<GovernanceTicketModel>> getActivityTickets({
    required String activityId,
  });

  Future<GovernanceTicketModel> saveInternalTicket({
    required String activityUuid,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  });

  Future<GovernanceTicketModel> raiseAndStoreTicket({
    required String activityUuid,
    required String activityCode,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String pointId,
  });

  Future<GovernanceTicketModel> updateInternalTicketStatus({
    required String momTicketId,
    required String status,
  });

  Future<GovernanceTicketModel> saveTransitionInternalTicket({
    required String siteId,
    required String point,
    required String department,
    required String targetDate,
    required String key,
    String? remarks,
  });

  Future<GovernanceTicketModel> raiseAndStoreTransitionTicket({
    required String siteId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String key,
    String? remarks,
  });

  Future<GovernanceTicketModel> saveTrainingInternalTicket({
    required String sessionId,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  });

  Future<GovernanceTicketModel> raiseAndStoreTrainingTicket({
    required String sessionId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String pointId,
  });
}

class GovernanceTicketsRemoteDataSourceImpl
    implements GovernanceTicketsRemoteDataSource {
  GovernanceTicketsRemoteDataSourceImpl({Dio? dio})
      : _dio = dio ?? DioClient.instance;

  final Dio _dio;

  String get _ticketsRoot => AppConfig.ticketsBaseUrl;

  Options get _governanceTicketOptions => Options(
        headers: {
          'x-governance-token': AppConfig.governanceTicketsToken,
        },
      );

  @override
  Future<List<GovernanceTicketModel>> getActivityTickets({
    required String activityId,
  }) async {
    final id = activityId.trim();
    if (id.isEmpty) return const [];

    final response = await _dio.get<dynamic>('/activities/$id/mom/tickets');
    dynamic data = response.data;
    if (data is Map && data['data'] is Map) {
      data = data['data'];
    }
    final raw = data is Map
        ? (data['records'] ?? data['local'] ?? data['items'] ?? data['tickets'])
        : (data is List ? data : null);
    if (raw is! List) return const [];

    return raw
        .whereType<Map>()
        .map(
          (e) => GovernanceTicketModel.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .toList();
  }

  @override
  Future<GovernanceTicketModel> saveInternalTicket({
    required String activityUuid,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  }) async {
    final response = await _dio.post<dynamic>(
      '/activities/${activityUuid.trim()}/mom/internal-ticket',
      data: {
        'point': point.trim(),
        'department': department.trim().toUpperCase(),
        'targetDate': targetDate.trim(),
        'pointId': pointId.trim(),
      },
    );
    return _ticketFromMomResponse(response.data);
  }

  @override
  Future<GovernanceTicketModel> raiseAndStoreTicket({
    required String activityUuid,
    required String activityCode,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String pointId,
  }) async {
    final payload = {
      'activity_id': activityCode.trim(),
      'company': company.trim(),
      'zone': zone.trim(),
      'cluster': cluster.trim(),
      'department': department.trim(),
      'issue_description': issueDescription.trim(),
      'target_date': targetDate.trim(),
    };

    final raised = await _dio.post<dynamic>(
      '$_ticketsRoot/tickets/governance',
      data: payload,
      options: _governanceTicketOptions,
    );
    final ticket = raised.data;
    if (ticket is! Map) {
      throw Exception('Unexpected raise-ticket response');
    }

    final stored = await _dio.post<dynamic>(
      '/activities/${activityUuid.trim()}/mom/raise-ticket/store',
      data: {
        'pointId': pointId.trim(),
        'payload': payload,
        'ticket': Map<String, dynamic>.from(ticket),
      },
    );
    return _ticketFromMomResponse(stored.data, fallback: ticket);
  }

  @override
  Future<GovernanceTicketModel> updateInternalTicketStatus({
    required String momTicketId,
    required String status,
  }) async {
    final response = await _dio.patch<dynamic>(
      '/mom-tickets/${momTicketId.trim()}',
      data: {'status': status.trim().toUpperCase()},
    );
    return _ticketFromMomResponse(
      response.data,
      fallback: {
        'id': momTicketId,
        'momTicketId': momTicketId,
        'internal': true,
        'internalSaved': true,
        'ticketStatus': 'INTERNAL',
        'status': status.trim().toUpperCase(),
        'ticketApiStatus': status.trim().toUpperCase(),
      },
    );
  }

  /// Web: `LDT-` + first 5 chars of site id with dashes removed.
  static String transitionTicketActivityId(String siteId) {
    final compact = siteId.replaceAll('-', '').trim();
    final slice = compact.length >= 5 ? compact.substring(0, 5) : compact;
    return 'LDT-${slice.toUpperCase()}';
  }

  /// Web: `TRN-` + first 5 chars of training session id with dashes removed.
  static String trainingTicketActivityId(String sessionId) {
    final compact = sessionId.replaceAll('-', '').trim();
    final slice = compact.length >= 5 ? compact.substring(0, 5) : compact;
    return 'TRN-${slice.toUpperCase()}';
  }

  @override
  Future<GovernanceTicketModel> saveTransitionInternalTicket({
    required String siteId,
    required String point,
    required String department,
    required String targetDate,
    required String key,
    String? remarks,
  }) async {
    final id = siteId.trim();
    final itemKey = key.trim();
    final response = await _dio.post<dynamic>(
      '/ld-transition/sites/$id/internal-ticket',
      data: {
        'point': point.trim(),
        'department': department.trim(),
        'targetDate': targetDate.trim(),
        if (itemKey.isNotEmpty) 'pointId': itemKey,
        if (itemKey.isNotEmpty) 'key': itemKey,
        if (remarks != null) 'remarks': remarks,
      },
    );
    return _ticketFromMomResponse(response.data);
  }

  @override
  Future<GovernanceTicketModel> raiseAndStoreTransitionTicket({
    required String siteId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String key,
    String? remarks,
  }) async {
    final id = siteId.trim();
    final itemKey = key.trim();
    final payload = {
      'activity_id': transitionTicketActivityId(id),
      'company': company.trim().isEmpty ? '-' : company.trim(),
      'zone': zone.trim().isEmpty ? '-' : zone.trim(),
      'cluster': cluster.trim().isEmpty ? '-' : cluster.trim(),
      'department': department.trim(),
      'issue_description': issueDescription.trim(),
      'target_date': targetDate.trim(),
    };

    final raised = await _dio.post<dynamic>(
      '$_ticketsRoot/tickets/governance',
      data: payload,
      options: _governanceTicketOptions,
    );
    final ticket = raised.data;
    if (ticket is! Map) {
      throw Exception('Unexpected raise-ticket response');
    }

    final stored = await _dio.post<dynamic>(
      '/ld-transition/sites/$id/raise-ticket/store',
      data: {
        if (itemKey.isNotEmpty) 'pointId': itemKey,
        'payload': payload,
        'ticket': Map<String, dynamic>.from(ticket),
        if (itemKey.isNotEmpty) 'key': itemKey,
        'issue': issueDescription.trim(),
        'department': department.trim(),
        if (remarks != null) 'remarks': remarks,
        'ticketTargetDate': targetDate.trim(),
      },
    );
    return _ticketFromMomResponse(stored.data, fallback: ticket);
  }

  @override
  Future<GovernanceTicketModel> saveTrainingInternalTicket({
    required String sessionId,
    required String point,
    required String department,
    required String targetDate,
    required String pointId,
  }) async {
    final id = sessionId.trim();
    final response = await _dio.post<dynamic>(
      '/ld-training/sessions/$id/mom/internal-ticket',
      data: {
        'point': point.trim(),
        'department': department.trim(),
        'targetDate': targetDate.trim(),
        if (pointId.trim().isNotEmpty) 'pointId': pointId.trim(),
      },
    );
    return _ticketFromMomResponse(response.data);
  }

  @override
  Future<GovernanceTicketModel> raiseAndStoreTrainingTicket({
    required String sessionId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
    required String pointId,
  }) async {
    final id = sessionId.trim();
    final payload = {
      'activity_id': trainingTicketActivityId(id),
      'company': company.trim().isEmpty ? '-' : company.trim(),
      'zone': zone.trim().isEmpty ? '-' : zone.trim(),
      'cluster': cluster.trim().isEmpty ? '-' : cluster.trim(),
      'department': department.trim(),
      'issue_description': issueDescription.trim(),
      'target_date': targetDate.trim(),
    };

    final raised = await _dio.post<dynamic>(
      '$_ticketsRoot/tickets/governance',
      data: payload,
      options: _governanceTicketOptions,
    );
    final ticket = raised.data;
    if (ticket is! Map) {
      throw Exception('Unexpected raise-ticket response');
    }

    final stored = await _dio.post<dynamic>(
      '/ld-training/sessions/$id/mom/raise-ticket/store',
      data: {
        if (pointId.trim().isNotEmpty) 'pointId': pointId.trim(),
        'payload': payload,
        'ticket': Map<String, dynamic>.from(ticket),
      },
    );
    return _ticketFromMomResponse(stored.data, fallback: ticket);
  }

  GovernanceTicketModel _ticketFromMomResponse(
    dynamic data, {
    Map? fallback,
  }) {
    if (data is Map) {
      final stored = data['stored'] ?? data['ticket'] ?? data;
      if (stored is Map) {
        return GovernanceTicketModel.fromJson(
          Map<String, dynamic>.from(stored),
        );
      }
    }
    if (fallback != null) {
      return GovernanceTicketModel.fromJson(
        Map<String, dynamic>.from(fallback),
      );
    }
    throw Exception('Unexpected ticket response');
  }
}
