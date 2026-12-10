import 'package:dio/dio.dart';

import '../../config/app_config.dart';
import '../../router/app_router.dart';
import '../../storage/hive_storage.dart';
import '../../utils/app_logger.dart';

/// Common interceptor that manages auth headers.
///
/// Matches Postman login headers:
/// - `X-PropCare-Request: 1` (required — without it API returns 403)
/// - `Origin` from [AppConfig.appOrigin]
/// Bearer is attached after login. Cookie/CSRF stay off for now.
class AuthInterceptor extends Interceptor {
  final String? Function()? tokenProvider;

  AuthInterceptor({this.tokenProvider});

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    // Exact Postman / native header name. Dio header maps are case-insensitive —
    // never remove this key after setting it (remove would wipe the value).
    options.headers['X-PropCare-Request'] = '1';
    options.headers['Origin'] = AppConfig.appOrigin;
    options.headers['Accept'] ??= 'application/json';
    options.headers['Content-Type'] ??= 'application/json';

    // Avoid stale Cookie/CSRF colliding with Bearer auth.
    options.headers.remove('Cookie');
    options.headers.remove('X-CSRF-Token');

    // Bearer token (same as Postman Authorization → Bearer Token)
    final bearerToken = tokenProvider?.call() ?? HiveStorage.authToken;
    if (bearerToken != null &&
        bearerToken.isNotEmpty &&
        options.headers['Authorization'] == null) {
      options.headers['Authorization'] = 'Bearer $bearerToken';
    }

    super.onRequest(options, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    // Automatically capture Set-Cookie (pc_session) from response headers
    final setCookies = response.headers['set-cookie'];
    if (setCookies != null && setCookies.isNotEmpty) {
      for (final cookieStr in setCookies) {
        final match = RegExp(r'pc_session=([^;]+)').firstMatch(cookieStr);
        if (match != null && match.group(1) != null) {
          final cookieValue = match.group(1)!;
          HiveStorage.saveSessionCookie(cookieValue);
          AppLogger.info('AuthInterceptor: Updated pc_session cookie.');
        }
      }
    }

    // Automatically capture csrfToken and user object from auth/self endpoints only.
    // Never overwrite logged-in userProfile/userRole from resource payloads like
    // `/attendance/:id/trail` or `/activities/:id` that contain another user's `role`.
    final data = response.data;
    if (data is Map<String, dynamic>) {
      if (data['csrfToken'] != null) {
        final csrf = data['csrfToken'].toString();
        HiveStorage.saveCsrfToken(csrf);
        AppLogger.info('AuthInterceptor: Updated csrfToken.');
      }
      final reqPath = response.requestOptions.path.toLowerCase();
      final isSelfAuthResponse = reqPath.contains('/auth/login') ||
          reqPath.contains('/auth/me') ||
          reqPath.contains('/auth/session');
      if (isSelfAuthResponse) {
        final userMap = data['user'] is Map<String, dynamic>
            ? data['user'] as Map<String, dynamic>
            : (data['email'] != null || data['role'] != null ? data : null);
        if (userMap != null) {
          HiveStorage.saveUserProfile(userMap);
          AppLogger.info('AuthInterceptor: Updated user profile.');
        }
      }
    }
    super.onResponse(response, handler);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final path = err.requestOptions.path;
    final statusCode = err.response?.statusCode;

    final isPublicAuth = path.contains('/auth/login') ||
        path.contains('/auth/forgot-password');
    if (statusCode == 401 && !isPublicAuth) {
      AppLogger.warning(
        'AuthInterceptor: 401 Unauthorized for $path — session expired, navigating to login.',
      );
      HiveStorage.clearAuth();
      appRouter.go(AppRoutes.login);
    }
    super.onError(err, handler);
  }
}
