class AuthApiException implements Exception {
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  const AuthApiException({
    required this.message,
    this.statusCode,
    this.retryAfterSeconds,
  });

  bool get isBadRequest => statusCode == 400;
  bool get isRateLimited => statusCode == 429;
  bool get isUnauthorized => statusCode == 401;
  bool get isConflict => statusCode == 409;
  bool get isServerError => statusCode == 502 || statusCode == 503;

  bool get isTooManyOtpAttempts =>
      isRateLimited && message.toLowerCase().contains('too many invalid otp');

  bool get isTooManyLoginAttempts =>
      isRateLimited && message.toLowerCase().contains('too many login attempts');

  bool get isEmailConflict =>
      isConflict && message.toLowerCase().contains('email');

  bool get isPhoneConflict =>
      isConflict && message.toLowerCase().contains('phone');

  @override
  String toString() => message;
}
