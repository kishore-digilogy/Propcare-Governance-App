import 'package:dio/dio.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/network/dio_client.dart';
import '../models/governance_ticket_model.dart';

/// Tickets host (PropCare portal) — governance Digilogy app authenticates with
/// the same bearer for `/tickets/governance`.
abstract class GovernanceTicketsRemoteDataSource {
  Future<List<GovernanceTicketModel>> getActivityTickets({
    required String activityId,
  });

  Future<GovernanceTicketModel> raiseTicket({
    required String activityId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
  });
}

class GovernanceTicketsRemoteDataSourceImpl
    implements GovernanceTicketsRemoteDataSource {
  GovernanceTicketsRemoteDataSourceImpl({Dio? dio})
      : _dio = dio ?? DioClient.instance;

  final Dio _dio;

  String get _ticketsRoot => AppConfig.ticketsBaseUrl;

  /// Only these two ticket endpoints require `x-governance-token`.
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

    final response = await _dio.get<dynamic>(
      '$_ticketsRoot/tickets/governance/activity',
      queryParameters: {'activity_id': id},
      options: _governanceTicketOptions,
    );

    final data = response.data;
    final raw = data is Map ? data['records'] : null;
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
  Future<GovernanceTicketModel> raiseTicket({
    required String activityId,
    required String company,
    required String zone,
    required String cluster,
    required String department,
    required String issueDescription,
    required String targetDate,
  }) async {
    final response = await _dio.post<dynamic>(
      '$_ticketsRoot/tickets/governance',
      data: {
        'activity_id': activityId.trim(),
        'company': company.trim(),
        'zone': zone.trim(),
        'cluster': cluster.trim(),
        'department': department.trim(),
        'issue_description': issueDescription.trim(),
        'target_date': targetDate.trim(),
      },
      options: _governanceTicketOptions,
    );

    final data = response.data;
    if (data is Map) {
      return GovernanceTicketModel.fromJson(
        Map<String, dynamic>.from(data),
      );
    }
    throw Exception('Unexpected raise-ticket response');
  }
}
