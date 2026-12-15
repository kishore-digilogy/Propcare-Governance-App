import 'dart:developer' as developer;
import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../storage/hive_storage.dart';
import 'interceptors/auth_interceptor.dart';
import 'interceptors/logging_interceptor.dart';

/// Singleton Dio HTTP client configured for PropCare environments.
class DioClient {
  DioClient._();

  static Dio? _instance;

  static Dio get instance {
    _instance ??= _build();
    return _instance!;
  }

  /// Rebuilds or updates baseU
  /// rl when switching environments at runtime.
  static void updateEnvironment(AppEnvironment env) {
    AppConfig.setEnvironment(env);
    if (_instance != null) {
      _instance!.options.baseUrl = AppConfig.baseUrl;
    }
  }

  static Dio _build() {
    final dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.baseUrl,
        // Default; attendance check-in/out override receive/send to 30s per request.
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        validateStatus: (status) =>
            status != null && status >= 200 && status < 400,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          // Required by API (same key as Postman / native clients)
          'X-PropCare-Request': '1',
          'Origin': AppConfig.appOrigin,
        },
      ),
    );

    dio.interceptors.addAll([
      AuthInterceptor(tokenProvider: () => HiveStorage.authToken),
      LoggingInterceptor(),
      FallbackHostInterceptor(),
    ]);

    return dio;
  }
}

/// Same-host retry for dropped keep-alive sockets. Does **not** cross stage↔live
/// (that added multi-second delays and could hit the wrong environment).
class FallbackHostInterceptor extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final rawMsg = '${err.message ?? ''} ${err.error ?? ''}';
    final isConnectionClosed =
        rawMsg.contains('Connection closed before full header') ||
        err.type == DioExceptionType.connectionError;

    final path = err.requestOptions.path;
    final isAttendanceCritical = path.contains('/attendance/checkin') ||
        path.contains('/attendance/checkout');

    // One quick same-host retry for socket reuse races (attendance: faster delay).
    final retryCount = (err.requestOptions.extra['retry_count'] as int?) ?? 0;
    final maxRetries = isAttendanceCritical ? 1 : 2;
    if (isConnectionClosed && retryCount < maxRetries) {
      final delayMs = isAttendanceCritical ? 120 : (200 * (retryCount + 1));
      developer.log(
        '🔄 Connection dropped (${err.requestOptions.path}). '
        'Retrying (attempt ${retryCount + 1}/$maxRetries) after ${delayMs}ms...',
        name: 'DioClient',
      );

      await Future.delayed(Duration(milliseconds: delayMs));

      try {
        final dio = DioClient.instance;
        final response = await dio.request(
          err.requestOptions.path,
          data: err.requestOptions.data,
          queryParameters: err.requestOptions.queryParameters,
          options: Options(
            method: err.requestOptions.method,
            headers: err.requestOptions.headers,
            extra: {...err.requestOptions.extra, 'retry_count': retryCount + 1},
          ),
        );
        return handler.resolve(response);
      } catch (retryErr) {
        if (retryErr is DioException) {
          err = retryErr;
        }
      }
    }

    // Cross-environment fallback intentionally disabled — it slowed check-in/out
    // and could authenticate against the wrong host.
    super.onError(err, handler);
  }
}
