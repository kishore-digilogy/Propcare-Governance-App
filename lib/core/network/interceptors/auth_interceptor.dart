import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../config/app_config.dart';
import '../../router/app_router.dart';
import '../../storage/hive_storage.dart';
import '../../utils/app_logger.dart';
import '../../utils/logout_helper.dart';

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
    final uri = err.requestOptions.uri;
    final statusCode = err.response?.statusCode;

    final isPublicAuth = path.contains('/auth/login') ||
        path.contains('/auth/forgot-password');

    // PropCare tickets 401 = bad governance token — stay logged in.
    final isTicketsApi = AppConfig.isTicketsHost(uri.host) ||
        AppConfig.isTicketsHost(uri.toString()) ||
        AppConfig.isTicketsHost(path) ||
        path.contains('/tickets/governance');

    if (statusCode == 401 && !isPublicAuth && isTicketsApi) {
      AppLogger.warning(
        'AuthInterceptor: tickets 401 for $uri — showing snackbar, not logging out.',
      );
      _showTicketsUnauthorizedSnackBar(err);
      super.onError(err, handler);
      return;
    }

    if (statusCode == 401 && !isPublicAuth) {
      AppLogger.warning(
        'AuthInterceptor: 401 Unauthorized for $path — session expired, navigating to login.',
      );
      LogoutHelper.clearSessionUi();
      HiveStorage.clearAuth();
      appRouter.go(AppRoutes.login);
    }
    super.onError(err, handler);
  }

  void _showTicketsUnauthorizedSnackBar(DioException err) {
    final data = err.response?.data;
    var message = 'Invalid or missing governance token';
    if (data is Map) {
      final m = data['message'] ?? data['error'];
      if (m != null && m.toString().trim().isNotEmpty) {
        message = m.toString().trim();
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      ScaffoldMessenger.of(ctx).clearSnackBars();
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    });
  }
}
