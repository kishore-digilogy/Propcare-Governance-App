import 'package:dio/dio.dart';

import '../../../../../core/errors/exceptions.dart';
import '../models/user_model.dart';

/// Remote data source for authentication.
abstract class AuthRemoteDataSource {
  Future<UserModel> login({
    required String email,
    required String password,
    bool rememberMe = true,
  });
  Future<void> logout();

  /// POST /auth/forgot-password/request
  Future<ForgotPasswordRequestResult> requestForgotPassword({
    required String email,
  });

  /// POST /auth/forgot-password/verify-otp
  Future<ForgotPasswordVerifyResult> verifyForgotPasswordOtp({
    required String email,
    required String otp,
  });

  /// POST /auth/forgot-password/reset
  Future<String> resetForgotPassword({
    required String email,
    required String resetToken,
    required String newPassword,
    required String confirmPassword,
  });
}

class ForgotPasswordRequestResult {
  final String message;
  final String maskedEmail;

  const ForgotPasswordRequestResult({
    required this.message,
    required this.maskedEmail,
  });
}

class ForgotPasswordVerifyResult {
  final String resetToken;
  final String message;

  const ForgotPasswordVerifyResult({
    required this.resetToken,
    required this.message,
  });
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  final Dio dio;

  AuthRemoteDataSourceImpl({required this.dio});

  @override
  Future<UserModel> login({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    try {
      final response = await dio.post(
        '/auth/login',
        data: {
          'email': email,
          'password': password,
          'rememberMe': rememberMe,
        },
      );

      // Extract pc_session from Set-Cookie headers
      String? sessionCookie;
      final setCookies = response.headers['set-cookie'];
      if (setCookies != null && setCookies.isNotEmpty) {
        for (final cookie in setCookies) {
          final match = RegExp(r'pc_session=([^;]+)').firstMatch(cookie);
          if (match != null && match.group(1) != null) {
            sessionCookie = match.group(1);
            break;
          }
        }
      }

      final data = response.data;
      if (data is Map<String, dynamic>) {
        return UserModel.fromJson(data, sessionCookie: sessionCookie);
      }
      throw const ServerException(message: 'Invalid response from server');
    } on DioException catch (e) {
      String errorMessage = 'Login failed. Please check your credentials.';

      if (e.response?.data is Map<String, dynamic>) {
        final resp = e.response!.data as Map<String, dynamic>;
        errorMessage =
            (resp['error'] ?? resp['message'] ?? errorMessage).toString();
      } else if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        errorMessage = 'Connection timed out. Please try again.';
      } else if (e.type == DioExceptionType.connectionError) {
        errorMessage =
            'Unable to reach the server. Please check your internet connection.';
      }

      throw ServerException(message: errorMessage);
    }
  }

  @override
  Future<void> logout() async {
    try {
      await dio.post('/auth/logout');
    } on DioException {
      // Ignore logout errors — always clear local session
    }
  }

  String _dioErrorMessage(DioException e, String fallback) {
    if (e.response?.data is Map) {
      final resp = Map<String, dynamic>.from(e.response!.data as Map);
      final msg = (resp['error'] ?? resp['message'] ?? fallback).toString();
      if (msg.trim().isNotEmpty) return msg;
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return 'Connection timed out. Please try again.';
    }
    if (e.type == DioExceptionType.connectionError) {
      return 'Unable to reach the server. Please check your internet connection.';
    }
    return fallback;
  }

  @override
  Future<ForgotPasswordRequestResult> requestForgotPassword({
    required String email,
  }) async {
    try {
      final response = await dio.post(
        '/auth/forgot-password/request',
        data: {'email': email.trim()},
      );
      final data = response.data;
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        return ForgotPasswordRequestResult(
          message: map['message']?.toString() ??
              'A 4-digit code has been sent to your email.',
          maskedEmail: map['maskedEmail']?.toString() ?? email.trim(),
        );
      }
      throw const ServerException(message: 'Invalid response from server');
    } on DioException catch (e) {
      throw ServerException(
        message: _dioErrorMessage(
          e,
          'Unable to send reset code. Please try again.',
        ),
      );
    }
  }

  @override
  Future<ForgotPasswordVerifyResult> verifyForgotPasswordOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final response = await dio.post(
        '/auth/forgot-password/verify-otp',
        data: {
          'email': email.trim(),
          'otp': otp.trim(),
        },
      );
      final data = response.data;
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final token = map['resetToken']?.toString() ?? '';
        if (token.isEmpty) {
          throw const ServerException(
            message: 'Verification succeeded but reset token was missing.',
          );
        }
        return ForgotPasswordVerifyResult(
          resetToken: token,
          message: map['message']?.toString() ??
              'Code verified. Set your new password.',
        );
      }
      throw const ServerException(message: 'Invalid response from server');
    } on DioException catch (e) {
      throw ServerException(
        message: _dioErrorMessage(
          e,
          'Invalid or expired code. Please try again.',
        ),
      );
    }
  }

  @override
  Future<String> resetForgotPassword({
    required String email,
    required String resetToken,
    required String newPassword,
    required String confirmPassword,
  }) async {
    try {
      final response = await dio.post(
        '/auth/forgot-password/reset',
        data: {
          'email': email.trim(),
          'resetToken': resetToken,
          'newPassword': newPassword,
          'confirmPassword': confirmPassword,
        },
      );
      final data = response.data;
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        return map['message']?.toString() ??
            'Password updated. Sign in with your new password.';
      }
      return 'Password updated. Sign in with your new password.';
    } on DioException catch (e) {
      throw ServerException(
        message: _dioErrorMessage(
          e,
          'Unable to reset password. Please try again.',
        ),
      );
    }
  }
}
