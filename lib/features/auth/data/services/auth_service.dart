import 'package:dio/dio.dart';

import 'package:pawffy/core/networks/dio_client.dart';
import 'package:pawffy/core/networks/api_constants.dart';
import '../models/auth_api_exception.dart';
import '../models/auth_response_model.dart';
import 'package:pawffy/features/auth/data/models/user_model.dart';

class OtpSendResult {
  final String email;
  final String message;
  final int expiresInSeconds;
  final bool? delivered;
  final String? provider;

  const OtpSendResult({
    required this.email,
    required this.message,
    this.expiresInSeconds = 600,
    this.delivered,
    this.provider,
  });

  factory OtpSendResult.fromResponse(
    dynamic body, {
    required String fallbackEmail,
  }) {
    final map = body is Map ? body : const <String, dynamic>{};
    final data = map['data'] is Map ? map['data'] as Map : const <String, dynamic>{};

    final rawEmail = data['email'];
    final email = rawEmail is String && rawEmail.trim().isNotEmpty
        ? rawEmail.trim()
        : fallbackEmail;

    final dataMessage = data['message'];
    final topMessage = map['message'];
    final message = (dataMessage is String && dataMessage.trim().isNotEmpty)
        ? dataMessage.trim()
        : (topMessage is String && topMessage.trim().isNotEmpty)
            ? topMessage.trim()
            : 'Verification code sent to your email.';

    int expiresInSeconds = 600;
    final expiresRaw = data['expiresInSeconds'];
    if (expiresRaw is num && expiresRaw.toInt() > 0) {
      expiresInSeconds = expiresRaw.toInt();
    } else if (expiresRaw is String) {
      final parsed = int.tryParse(expiresRaw);
      if (parsed != null && parsed > 0) {
        expiresInSeconds = parsed;
      }
    }

    final deliveredRaw = data['delivered'];
    final delivered = deliveredRaw is bool ? deliveredRaw : null;

    final providerRaw = data['provider'];
    final provider = providerRaw is String && providerRaw.trim().isNotEmpty
        ? providerRaw.trim()
        : null;

    return OtpSendResult(
      email: email,
      message: message,
      expiresInSeconds: expiresInSeconds,
      delivered: delivered,
      provider: provider,
    );
  }
}

class AuthService {
  final Dio _dio = DioClient.dio;

  AuthApiException _toApiException(DioException e, String fallbackMessage) {
    final statusCode = e.response?.statusCode;
    final body = e.response?.data;

    String message = fallbackMessage;
    bool hasServerMessage = false;
    int? retryAfterSeconds;

    if (body is Map) {
      final serverMessage = body['message'];
      if (serverMessage is String && serverMessage.trim().isNotEmpty) {
        message = serverMessage.trim();
        hasServerMessage = true;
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

    if (!hasServerMessage) {
      if (statusCode == 502) {
        message = 'Could not send the verification email. Try again.';
      } else if (statusCode == 503) {
        message = 'Email delivery is not configured';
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

  /// Sends a 6-digit OTP to the given email via the Pawffy backend (Brevo).
  /// Never depends on `data.otp` in production.
  Future<OtpSendResult> sendOtp({required String email}) async {
    try {
      final response = await _dio.post(
        ApiConstants.otpSend,
        data: {'email': email},
      );
      return OtpSendResult.fromResponse(response.data, fallbackEmail: email);
    } on DioException catch (e) {
      throw _toApiException(e, 'Failed to send verification email. Please try again.');
    }
  }

  /// Verifies the 6-digit OTP string (preserving leading zeros) and returns
  /// the single-use `emailVerificationToken` to hold in memory only.
  Future<String> verifyOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final response = await _dio.post(
        ApiConstants.otpVerify,
        data: {'email': email, 'otp': otp},
      );
      final body = response.data;
      final token = body is Map && body['data'] is Map
          ? body['data']['emailVerificationToken']
          : null;
      if (token is! String || token.isEmpty) {
        throw const AuthApiException(
          message: 'Email verification failed. Please request a new OTP.',
        );
      }
      return token;
    } on DioException catch (e) {
      throw _toApiException(e, 'Invalid or expired OTP');
    }
  }

  /// Exchanges `emailVerificationToken` for an app JWT (returning vendor / customer).
  /// Omits `email` by default since the backend derives it from the token.
  Future<AuthResponseModel> login({
    required String emailVerificationToken,
    String? name,
    String? email,
    String? phone,
  }) async {
    try {
      final payload = <String, dynamic>{
        'emailVerificationToken': emailVerificationToken,
        if (name != null && name.isNotEmpty) 'name': name,
        if (email != null && email.isNotEmpty) 'email': email,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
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

  /// Registers a brand-new vendor using `emailVerificationToken`.
  /// Never call `/api/auth/session` before this for a new vendor.
  Future<AuthResponseModel> register({
    required String name,
    required String emailVerificationToken,
    required bool acceptTerms,
    String? phone,
    String? email,
  }) async {
    try {
      final payload = <String, dynamic>{
        'emailVerificationToken': emailVerificationToken,
        'name': name,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
        if (email != null && email.isNotEmpty) 'email': email,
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
