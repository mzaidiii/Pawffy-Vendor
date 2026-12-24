import 'package:dio/dio.dart';

import 'package:pawffy/core/networks/dio_client.dart';
import 'package:pawffy/core/networks/api_constants.dart';
import '../models/auth_api_exception.dart';
import '../models/auth_response_model.dart';
import 'package:pawffy/features/auth/data/models/user_model.dart';

class AuthService {
  final Dio _dio = DioClient.dio;

  AuthApiException _toApiException(DioException e, String fallbackMessage) {
    final statusCode = e.response?.statusCode;
    final body = e.response?.data;

    String message = fallbackMessage;
    int? retryAfterSeconds;

    if (body is Map) {
      final serverMessage = body['message'];
      if (serverMessage is String && serverMessage.trim().isNotEmpty) {
        message = serverMessage.trim();
      }
      final data = body['data'];
      if (data is Map) {
        final retryRaw = data['retryAfterSeconds'];
        if (retryRaw is num) {
          retryAfterSeconds = retryRaw.toInt();
        } else if (retryRaw is String) {
          retryAfterSeconds = int.tryParse(retryRaw);
        }
      }
    }

    if (retryAfterSeconds == null && statusCode == 429) {
      final headerVal = e.response?.headers.value('retry-after');
      if (headerVal != null) {
        retryAfterSeconds = int.tryParse(headerVal);
      }
    }

    if (body is! Map) {
      if (statusCode == 502) {
        message = 'Could not send the verification SMS. Try again.';
      } else if (statusCode == 503) {
        message = 'SMS delivery is not configured.';
      } else if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        message = 'Request timed out. Please try again.';
      } else if (e.type == DioExceptionType.connectionError) {
        message = 'No internet connection. Please check your network.';
      }
    }

    return AuthApiException(
      message: message,
      statusCode: statusCode,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  /// Sends a 6-digit OTP SMS via the Pawffy backend (Brevo).
  /// Never reads or depends on `data.otp`.
  Future<String> sendOtp({required String phone}) async {
    try {
      final response = await _dio.post(
        ApiConstants.otpSend,
        data: {'phone': phone},
      );
      final body = response.data;
      if (body is Map && body['message'] is String) {
        return body['message'] as String;
      }
      return 'OTP sent to your phone.';
    } on DioException catch (e) {
      throw _toApiException(e, 'Failed to send OTP. Please try again.');
    }
  }

  /// Verifies the 6-digit OTP string (preserving leading zeros) and returns
  /// the single-use `phoneVerificationToken` to hold in memory only.
  Future<String> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    try {
      final response = await _dio.post(
        ApiConstants.otpVerify,
        data: {'phone': phone, 'otp': otp},
      );
      final body = response.data;
      final token = body is Map && body['data'] is Map
          ? body['data']['phoneVerificationToken']
          : null;
      if (token is! String || token.isEmpty) {
        throw const AuthApiException(
          message: 'Phone verification failed. Please request a new OTP.',
        );
      }
      return token;
    } on DioException catch (e) {
      throw _toApiException(e, 'Invalid or expired OTP');
    }
  }

  /// Exchanges `phoneVerificationToken` for an app JWT (returning vendor / customer).
  Future<AuthResponseModel> login({
    required String phoneVerificationToken,
    String? name,
    String? email,
  }) async {
    try {
      final payload = <String, dynamic>{
        'phoneVerificationToken': phoneVerificationToken,
        if (name != null && name.isNotEmpty) 'name': name,
        if (email != null && email.isNotEmpty) 'email': email,
      };
      final response = await _dio.post(
        ApiConstants.session,
        data: payload,
      );

      return AuthResponseModel.fromJson(response.data);
    } on DioException catch (e) {
      throw _toApiException(e, 'Login failed');
    }
  }

  /// Registers a brand-new vendor using `phoneVerificationToken`.
  /// Never call `/api/auth/session` before this for a new vendor.
  Future<AuthResponseModel> register({
    required String name,
    required String email,
    required String phoneVerificationToken,
    required bool acceptTerms,
  }) async {
    try {
      final payload = {
        'phoneVerificationToken': phoneVerificationToken,
        'name': name,
        'email': email,
        'acceptTerms': acceptTerms,
      };

      final response = await _dio.post(ApiConstants.register, data: payload);

      return AuthResponseModel.fromJson(response.data);
    } on DioException catch (e) {
      throw _toApiException(e, 'Registration failed');
    }
  }

  Future<UserModel> getMe(String token) async {
    try {
      final response = await _dio.get(
        ApiConstants.me,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      return UserModel.fromJson(response.data['data']);
    } on DioException catch (e) {
      throw _toApiException(e, 'Failed to fetch profile');
    }
  }

  Future<String> changePassword({
    required String currentPassword,
    required String newPassword,
    required String token,
  }) async {
    try {
      final response = await _dio.post(
        ApiConstants.changePassword,
        data: {'currentPassword': currentPassword, 'newPassword': newPassword},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      return response.data['data']['token'] as String;
    } on DioException catch (e) {
      throw _toApiException(e, 'Failed to change password');
    }
  }

  Future<String> forgotPassword({required String email}) async {
    try {
      final response = await _dio.post(
        ApiConstants.forgotPassword,
        data: {'email': email},
      );
      return response.data['message'] as String? ??
          'Password reset link sent to your email';
    } on DioException catch (e) {
      throw _toApiException(e, 'Forgot password failed');
    }
  }

  Future<void> logout(String token) async {
    try {
      await _dio.post(
        ApiConstants.logout,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw _toApiException(e, 'Logout failed');
    }
  }

  Future<void> requestEmailChange({
    required String newEmail,
    String? password,
    required String token,
  }) async {
    try {
      await _dio.post(
        ApiConstants.requestEmailChange,
        data: {
          'newEmail': newEmail,
          if (password != null && password.isNotEmpty) 'password': password,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw _toApiException(e, 'Failed to request email change');
    }
  }

  Future<String> verifyEmailChange({
    required String newEmail,
    required String verificationToken,
    required String token,
  }) async {
    try {
      final response = await _dio.post(
        ApiConstants.verifyEmailChange,
        data: {'newEmail': newEmail, 'token': verificationToken},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return response.data['data']['token'] as String;
    } on DioException catch (e) {
      throw _toApiException(e, 'Email verification failed');
    }
  }

  /// Sends a Brevo SMS OTP to `newPhone`. Never reads `data.otp`.
  Future<void> requestPhoneChange({
    required String newPhone,
    required String token,
  }) async {
    try {
      await _dio.post(
        ApiConstants.requestPhoneChange,
        data: {'newPhone': newPhone},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } on DioException catch (e) {
      throw _toApiException(e, 'Failed to request phone change');
    }
  }

  /// Confirms the 6-digit SMS OTP string and returns a fresh JWT
  /// (which must replace the saved token because `tokenVersion` increments).
  Future<String> verifyPhoneChange({
    required String newPhone,
    required String otp,
    required String token,
  }) async {
    try {
      final response = await _dio.post(
        ApiConstants.verifyPhoneChange,
        data: {'newPhone': newPhone, 'otp': otp},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return response.data['data']['token'] as String;
    } on DioException catch (e) {
      throw _toApiException(e, 'Phone verification failed');
    }
  }
}
