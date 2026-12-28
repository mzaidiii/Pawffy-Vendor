import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pawffy/core/Storage/storage_service.dart';
import 'package:pawffy/features/auth/data/models/auth_response_model.dart';
import 'package:pawffy/features/auth/data/models/user_model.dart';
import 'package:pawffy/features/auth/data/services/auth_service.dart';
import 'auth_provider.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, void>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  Future<OtpSendResult> sendOtp({required String email}) {
    final authService = ref.read(authServiceProvider);
    return authService.sendOtp(email: email);
  }

  Future<String> verifyOtp({required String email, required String otp}) {
    final authService = ref.read(authServiceProvider);
    return authService.verifyOtp(email: email, otp: otp);
  }

  Future<AuthResponseModel> login({
    required String emailVerificationToken,
    String? name,
    String? email,
    String? phone,
  }) async {
    state = const AsyncLoading();

    try {
      final authService = ref.read(authServiceProvider);

      final response = await authService.login(
        emailVerificationToken: emailVerificationToken,
        name: name,
        email: email,
        phone: phone,
      );

      if (response.user.role == 'partner') {
        await StorageService.saveToken(response.token);
        await StorageService.saveUserId(response.user.id);
      }

      state = const AsyncData(null);
      return response;
    } catch (e, stack) {
      state = AsyncError(e, stack);
      rethrow;
    }
  }

  Future<AuthResponseModel> register({
    required String name,
    required String emailVerificationToken,
    required bool acceptTerms,
    String? phone,
    String? email,
  }) async {
    state = const AsyncLoading();

    try {
      final authService = ref.read(authServiceProvider);

      final response = await authService.register(
        name: name,
        emailVerificationToken: emailVerificationToken,
        acceptTerms: acceptTerms,
        phone: phone,
        email: email,
      );

      await StorageService.saveToken(response.token);
      await StorageService.saveUserId(response.user.id);

      state = const AsyncData(null);
      return response;
    } catch (e, stack) {
      state = AsyncError(e, stack);
      rethrow;
    }
  }

  Future<UserModel?> getMe() async {
    try {
      final token = await StorageService.getToken();

      if (token == null) return null;

      final authService = ref.read(authServiceProvider);

      return await authService.getMe(token);
    } catch (_) {
      return null;
    }
  }

  Future<String?> forgotPassword({required String email}) async {
    state = const AsyncLoading();
    try {
      final authService = ref.read(authServiceProvider);
      final msg = await authService.forgotPassword(email: email);
      state = const AsyncData(null);
      return msg;
    } catch (e) {
      state = AsyncError(e, StackTrace.current);
      return null;
    }
  }
}
