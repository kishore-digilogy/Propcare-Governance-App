import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/config/app_config.dart';
import 'package:propcare_governance/features/mom/data/datasources/governance_tickets_remote_datasource.dart';
import 'package:propcare_governance/features/mom/data/models/governance_ticket_model.dart';
import 'package:propcare_governance/features/mom/data/mom_departments.dart';

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.onRequest);

  final ResponseBody Function(RequestOptions options) onRequest;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return onRequest(options);
  }
}

ResponseBody _json(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  test('Operations department is treated as internal save', () {
    expect(isOperationsDepartment('Operations'), isTrue);
    expect(isOperationsDepartment('OPERATIONS'), isTrue);
    expect(isOperationsDepartment('Payroll'), isFalse);
    expect(kMomDepartments, contains('Operations'));
    expect(
      momDepartmentPickerOptions(includeOperations: false),
      isNot(contains('Operations')),
    );
    expect(
      momDepartmentPickerOptions(includeOperations: true),
      contains('Operations'),
    );
  });

  test('parses MOM tickets GET records for raised and internal rows', () {
    final raised = GovernanceTicketModel.fromJson({
      'id': 'c97b453e-682c-444f-ad02-790700b0b7e7',
      'pointId': 'draft-1797659289053',
      'department': 'Payroll',
      'issue_description': 'Test for mobile integration',
      'ticket_status': 'COMPANY NOT FOUND',
      'ticketStatus': 'COMPANY NOT FOUND',
      'status': 'OPEN',
      'ticketApiStatus': 'OPEN',
      'reason': 'Company not found',
      'ticketReason': 'Company not found',
      'internal': false,
      'raiseTicket': true,
      'momTicketId': 'c97b453e-682c-444f-ad02-790700b0b7e7',
      'ticketId': '5a8f3bad-2452-4f92-8aaa-7ad955af1e57',
    });
    expect(raised.isInternal, isFalse);
    expect(raised.isFailed, isTrue);
    expect(raised.pointId, 'draft-1797659289053');

    final internal = GovernanceTicketModel.fromJson({
      'id': 'd5abbc64-1a2c-4fc3-a409-de17773b9101',
      'pointId': 'p-1797659355873',
      'department': 'Operations',
      'ticket_status': 'INTERNAL',
      'ticketStatus': 'INTERNAL',
      'status': 'COMPLETED',
      'ticketApiStatus': 'COMPLETED',
      'internal': true,
      'internalSaved': true,
      'raiseTicket': false,
      'momTicketId': 'd5abbc64-1a2c-4fc3-a409-de17773b9101',
    });
    expect(internal.isInternal, isTrue);
    expect(internal.isCompleted, isTrue);
  });

  test('GET MOM tickets uses governance activity tickets endpoint', () async {
    final calls = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      return _json({
        'records': [
          {
            'id': 'd5abbc64-1a2c-4fc3-a409-de17773b9101',
            'pointId': 'p-1',
            'internal': true,
            'internalSaved': true,
            'ticketStatus': 'INTERNAL',
            'status': 'OPEN',
            'issue_description': 'Test Test',
          },
        ],
      });
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    final tickets = await ds.getActivityTickets(
      activityId: '95417f72-4171-48b6-9c9f-10f11ee71e9a',
    );

    expect(tickets, hasLength(1));
    expect(tickets.first.isInternal, isTrue);
    expect(
      calls.single,
      contains('/activities/95417f72-4171-48b6-9c9f-10f11ee71e9a/mom/tickets'),
    );
    expect(tickets.first.issueDescription, 'Test Test');
    expect(tickets.first.showAsRaised, isFalse);
    expect(calls.single.contains('nexus'), isFalse);
    expect(calls.single.contains('/tickets/governance/activity'), isFalse);
  });

  test('GET MOM tickets reads records and local without duplicating ids', () {
    final tickets = parseActivityMomTickets({
      'activityId': 'ACT-AC221',
      'records': [
        {
          'id': 'raised-1',
          'momTicketId': 'raised-1',
          'issue_description': 'Lobby light not working',
          'ticket_status': 'CREATED',
          'ticketStatus': 'CREATED',
          'status': 'OPEN',
          'raiseTicket': true,
          'ticket_number': 'PC-1001',
        },
        {
          'id': '3f2fe954-c077-4d05-82c6-6e42dc2ab99f',
          'momTicketId': '3f2fe954-c077-4d05-82c6-6e42dc2ab99f',
          'issue_description': 'Single Disc · Unit 1 · Pad holder - 1244',
          'ticket_status': 'INTERNAL',
          'ticketStatus': 'INTERNAL',
          'status': 'COMPLETED',
          'internal': true,
          'internalSaved': true,
          'raiseTicket': false,
        },
      ],
      'local': [
        {
          'id': '3f2fe954-c077-4d05-82c6-6e42dc2ab99f',
          'momTicketId': '3f2fe954-c077-4d05-82c6-6e42dc2ab99f',
          'issue_description': 'Single Disc · Unit 1 · Pad holder - 1244',
          'ticket_status': 'INTERNAL',
          'ticketStatus': 'INTERNAL',
          'status': 'COMPLETED',
          'internal': true,
          'internalSaved': true,
          'raiseTicket': false,
        },
        {
          'id': '792041fd-4b07-448d-8bf5-26c343e93957',
          'momTicketId': '792041fd-4b07-448d-8bf5-26c343e93957',
          'issue_description': 'Lawn Mower · Unit 2 · Lawn Mower - Test',
          'ticket_status': 'INTERNAL',
          'ticketStatus': 'INTERNAL',
          'status': 'COMPLETED',
          'internal': true,
          'internalSaved': true,
          'raiseTicket': false,
        },
      ],
    });

    expect(tickets, hasLength(3));
    expect(tickets.where((t) => t.showAsRaised), hasLength(1));
    expect(tickets.where((t) => !t.showAsRaised), hasLength(2));
    expect(tickets.first.issueDescription, 'Lobby light not working');
    expect(
      tickets.map((t) => t.issueDescription),
      containsAll([
        'Single Disc · Unit 1 · Pad holder - 1244',
        'Lawn Mower · Unit 2 · Lawn Mower - Test',
      ]),
    );
  });

  test('raise ticket posts PropCare governance then stores on MOM', () async {
    AppConfig.setEnvironment(AppEnvironment.stage);
    final calls = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      if (options.uri.path.endsWith('/tickets/governance')) {
        return _json({
          'id': '5a8f3bad-2452-4f92-8aaa-7ad955af1e57',
          'ticket_status': 'Company not found',
          'status': 'OPEN',
          'reason': 'Company not found',
        });
      }
      return _json({
        'ok': true,
        'stored': {
          'id': 'c97b453e-682c-444f-ad02-790700b0b7e7',
          'momTicketId': 'c97b453e-682c-444f-ad02-790700b0b7e7',
          'pointId': 'draft-1',
          'ticketStatus': 'COMPANY NOT FOUND',
          'status': 'OPEN',
          'reason': 'Company not found',
          'raiseTicket': true,
          'internal': false,
        },
      });
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    final stored = await ds.raiseAndStoreTicket(
      activityUuid: '95417f72-4171-48b6-9c9f-10f11ee71e9a',
      activityCode: 'ACT-95417',
      company: 'casagrande suncity',
      zone: 'TamilNadu',
      cluster: 'Tada',
      department: 'Payroll',
      issueDescription: 'Test for mobile integration',
      targetDate: '2026-12-19',
      pointId: 'draft-1',
    );

    expect(stored.isFailed, isTrue);
    expect(calls.length, 2);
    expect(calls[0], contains('stage.casagrandepropcare.com/api/tickets/governance'));
    expect(
      calls[1],
      contains('/activities/95417f72-4171-48b6-9c9f-10f11ee71e9a/mom/raise-ticket/store'),
    );
    expect(calls.any((c) => c.contains('nexus')), isFalse);
  });

  test('internal save posts MOM internal-ticket and can complete', () async {
    final calls = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      if (options.method == 'PATCH') {
        return _json({'status': 'COMPLETED'});
      }
      return _json({
        'ok': true,
        'stored': {
          'id': 'd5abbc64-1a2c-4fc3-a409-de17773b9101',
          'momTicketId': 'd5abbc64-1a2c-4fc3-a409-de17773b9101',
          'pointId': 'p-1',
          'internal': true,
          'internalSaved': true,
          'ticketStatus': 'INTERNAL',
          'status': 'OPEN',
        },
      }, statusCode: 201);
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    final saved = await ds.saveInternalTicket(
      activityUuid: '95417f72-4171-48b6-9c9f-10f11ee71e9a',
      point: 'Test Test',
      department: 'Operations',
      targetDate: '2026-12-19',
      pointId: 'p-1',
    );
    expect(saved.isInternal, isTrue);
    expect(saved.isCompleted, isFalse);

    await ds.updateInternalTicketStatus(
      momTicketId: saved.resolvedMomTicketId,
      status: 'COMPLETED',
    );

    expect(
      calls[0],
      contains('/activities/95417f72-4171-48b6-9c9f-10f11ee71e9a/mom/internal-ticket'),
    );
    expect(calls[1], contains('/mom-tickets/d5abbc64-1a2c-4fc3-a409-de17773b9101'));
  });

  test('L&D transition raise stores on /ld-transition/sites/{id}/raise-ticket/store',
      () async {
    final calls = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      if (options.uri.toString().contains('tickets/governance')) {
        return _json({
          'ticket_id': 'fc5a85a8-3969-44fd-96c6-82ac7c9d0942',
          'ticket_status': 'COMPANY NOT FOUND',
          'reason': 'Company not found',
        });
      }
      return _json({
        'stored': {
          'id': '137141e6-3d91-44ce-bea0-68d24b82ec0a',
          'momTicketId': '137141e6-3d91-44ce-bea0-68d24b82ec0a',
          'ticketStatus': 'COMPANY NOT FOUND',
          'ticketApiStatus': 'OPEN',
          'ticketId': 'fc5a85a8-3969-44fd-96c6-82ac7c9d0942',
          'raiseTicket': true,
        },
      }, statusCode: 201);
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    expect(
      GovernanceTicketsRemoteDataSourceImpl.transitionTicketActivityId(
        '67882495-a606-4840-a784-a4d618f3b3f8',
      ),
      'LDT-67882',
    );

    final stored = await ds.raiseAndStoreTransitionTicket(
      siteId: '67882495-a606-4840-a784-a4d618f3b3f8',
      company: 'casagrande suncity',
      zone: 'TamilNadu',
      cluster: 'Tada',
      department: 'CRRM & Commercials',
      issueDescription: '123456',
      targetDate: '2026-12-19',
      key: 'bgv_pcc_completed_where_applicable',
    );
    expect(stored.isFailed, isTrue);
    expect(calls[0], contains('stage.casagrandepropcare.com/api/tickets/governance'));
    expect(
      calls[1],
      contains(
        '/ld-transition/sites/67882495-a606-4840-a784-a4d618f3b3f8/raise-ticket/store',
      ),
    );
  });

  test('L&D transition Operations save posts internal-ticket', () async {
    final calls = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      return _json({
        'stored': {
          'id': 'internal-1',
          'momTicketId': 'internal-1',
          'internal': true,
          'internalSaved': true,
          'ticketStatus': 'INTERNAL',
          'status': 'OPEN',
        },
      }, statusCode: 201);
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    final saved = await ds.saveTransitionInternalTicket(
      siteId: '67882495-a606-4840-a784-a4d618f3b3f8',
      point: '123456',
      department: 'Operations',
      targetDate: '2026-12-19',
      key: 'bgv_pcc_completed_where_applicable',
    );
    expect(saved.isInternal, isTrue);
    expect(
      calls.single,
      contains(
        '/ld-transition/sites/67882495-a606-4840-a784-a4d618f3b3f8/internal-ticket',
      ),
    );
  });

  test('L&D training raise stores on /ld-training/sessions/{id}/mom/raise-ticket/store',
      () async {
    final calls = <String>[];
    Map<String, dynamic>? ticketPayload;
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      if (options.uri.toString().contains('tickets/governance')) {
        ticketPayload = Map<String, dynamic>.from(options.data as Map);
        return _json({
          'ticket_id': 'trn-ticket-1',
          'ticket_status': 'CREATED',
          'ticket_number': 'PC-1',
        });
      }
      return _json({
        'stored': {
          'id': 'mom-trn-1',
          'momTicketId': 'mom-trn-1',
          'ticketStatus': 'CREATED',
          'raiseTicket': true,
        },
      }, statusCode: 201);
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    expect(
      GovernanceTicketsRemoteDataSourceImpl.trainingTicketActivityId(
        'a1b2c3d4-1111-2222-3333-444444444444',
      ),
      'TRN-A1B2C',
    );

    final stored = await ds.raiseAndStoreTrainingTicket(
      sessionId: 'a1b2c3d4-1111-2222-3333-444444444444',
      company: 'Apple',
      zone: 'TamilNadu',
      cluster: 'OMR',
      department: 'Payroll',
      issueDescription: '12345',
      targetDate: '2026-12-19',
      pointId: 'draft-1',
    );
    expect(stored.resolvedMomTicketId, 'mom-trn-1');
    expect(ticketPayload?['activity_id'], 'TRN-A1B2C');
    expect(calls[0], contains('stage.casagrandepropcare.com/api/tickets/governance'));
    expect(
      calls[1],
      contains(
        '/ld-training/sessions/a1b2c3d4-1111-2222-3333-444444444444/mom/raise-ticket/store',
      ),
    );
  });

  test('L&D training Operations save posts mom/internal-ticket', () async {
    final calls = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://stagegovernance.digilogy.dev/api'));
    dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
      calls.add('${options.method} ${options.uri}');
      return _json({
        'stored': {
          'id': 'internal-trn-1',
          'momTicketId': 'internal-trn-1',
          'internal': true,
          'internalSaved': true,
          'ticketStatus': 'INTERNAL',
          'status': 'OPEN',
        },
      }, statusCode: 201);
    });

    final ds = GovernanceTicketsRemoteDataSourceImpl(dio: dio);
    final saved = await ds.saveTrainingInternalTicket(
      sessionId: 'a1b2c3d4-1111-2222-3333-444444444444',
      point: '12345',
      department: 'Operations',
      targetDate: '2026-12-19',
      pointId: 'draft-1',
    );
    expect(saved.isInternal, isTrue);
    expect(
      calls.single,
      contains(
        '/ld-training/sessions/a1b2c3d4-1111-2222-3333-444444444444/mom/internal-ticket',
      ),
    );
  });
}
