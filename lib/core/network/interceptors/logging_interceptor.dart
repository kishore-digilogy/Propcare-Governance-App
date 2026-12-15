import 'package:dio/dio.dart';

import '../../utils/app_logger.dart';

/// Logs every HTTP request and response in debug mode.
class LoggingInterceptor extends Interceptor {
  /// High-frequency polls — one-line logs only (full body floods the console).
  static bool _isNoisyPoll(String path) {
    return path.contains('/activities/tracking/live') ||
        path.contains('/attendance/live') ||
        path.contains('/attendance/active') ||
        path.contains('/attendance/pings');
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_isNoisyPoll(options.path)) {
      AppLogger.info('📤  ${options.method} ${options.uri}');
      super.onRequest(options, handler);
      return;
    }

    final sep = '─' * 60;
    final log = StringBuffer()
      ..writeln(sep)
      ..writeln('📤  REQUEST')
      ..writeln('  Method  : ${options.method}')
      ..writeln('  URL     : ${options.uri}')
      ..writeln('  Headers :');
    options.headers.forEach((k, v) {
      final key = k.toLowerCase();
      if (key == 'cookie' || key == 'authorization') {
        log.writeln('    $k: [masked]');
      } else {
        log.writeln('    $k: $v');
      }
    });
    if (options.data != null) {
      final rawStr = options.data.toString();
      if (options.path.contains('/attendance/pings') && rawStr.length > 500) {
        final count = (options.data is Map && options.data['items'] is List)
            ? (options.data['items'] as List).length
            : null;
        log.writeln(
          '  Body    : [Pings batch${count != null ? ' ($count items)' : ''} — truncated from ${rawStr.length} chars so response log stays unclipped]',
        );
      } else {
        log.writeln('  Body    : $rawStr');
      }
    } else {
      log.writeln('  Body    : (none)');
    }
    log.writeln(sep);

    AppLogger.info(log.toString());

    super.onRequest(options, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final status = response.statusCode ?? 0;
    final succeeded = status >= 200 && status < 300;
    final path = response.requestOptions.path;

    if (_isNoisyPoll(path)) {
      final data = response.data;
      final count = data is Map && data['items'] is List
          ? (data['items'] as List).length
          : null;
      AppLogger.info(
        '📥  $status ${response.requestOptions.uri}'
        '${count != null ? ' ($count items)' : ''}'
        '${succeeded ? '' : ' FAILED'}',
      );
      super.onResponse(response, handler);
      return;
    }

    final sep = '─' * 60;
    final log = StringBuffer()
      ..writeln(sep)
      ..writeln('📥  RESPONSE')
      ..writeln('  Status    : ${response.statusCode}')
      ..writeln('  Succeeded : $succeeded')
      ..writeln('  URL       : ${response.requestOptions.uri}')
      ..writeln('  Body      : ${response.data}')
      ..writeln(sep);

    AppLogger.info(log.toString());

    super.onResponse(response, handler);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final status = err.response?.statusCode;
    final sep = '─' * 60;

    // 403 = expected permission denial — log quietly, not as a crash-style ERROR.
    if (status == 403) {
      final log = StringBuffer()
        ..writeln(sep)
        ..writeln('🔒  FORBIDDEN (403)')
        ..writeln('  URL     : ${err.requestOptions.uri}')
        ..writeln('  Body    : ${err.response?.data}')
        ..writeln(sep);
      AppLogger.info(log.toString());
      super.onError(err, handler);
      return;
    }

    // Transient socket drops / keep-alive closes — soft log (retries handle these).
    final rawMsg = '${err.message ?? ''} ${err.error ?? ''}';
    final isConnectionClosed =
        err.type == DioExceptionType.connectionError ||
        err.type == DioExceptionType.connectionTimeout ||
        rawMsg.contains('Connection closed before full header');
    if (isConnectionClosed) {
      final log = StringBuffer()
        ..writeln(sep)
        ..writeln('⚠️  CONNECTION')
        ..writeln('  URL     : ${err.requestOptions.uri}')
        ..writeln('  Message : ${err.message}')
        ..writeln(sep);
      AppLogger.warning(log.toString());
      super.onError(err, handler);
      return;
    }

    final log = StringBuffer()
      ..writeln(sep)
      ..writeln('❌  ERROR')
      ..writeln('  Status  : $status')
      ..writeln('  URL     : ${err.requestOptions.uri}')
      ..writeln('  Message : ${err.message}')
      ..writeln('  Body    : ${err.response?.data}')
      ..writeln(sep);

    AppLogger.error(log.toString(), err, err.stackTrace);

    super.onError(err, handler);
  }
}
