import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/core/errors/error_handler.dart';

void main() {
  test('403 internal-ticket response shows the server error', () {
    final request = RequestOptions(
      path: '/activities/e080e658-3e8f-4032-97a2-b1ff965f0d04/mom/internal-ticket',
    );
    final error = DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: request,
        statusCode: 403,
        data: {
          'error': 'Only the assigned SPOC may add MOM action points',
          'requestId': 'da3135e5-caee-4872-8659-3745a122902a',
        },
      ),
    );

    expect(
      AppErrorHandler.apiErrorMessage(error),
      'Only the assigned SPOC may add MOM action points',
    );
  });
}
