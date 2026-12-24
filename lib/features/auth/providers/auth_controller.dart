import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pawffy/core/Storage/storage_service.dart';
import 'package:pawffy/features/auth/data/models/auth_response_model.dart';
import 'package:pawffy/features/auth/data/models/user_model.dart';
import 'auth_provider.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, void>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  Future<String> sendOtp({required String phone}) {
    final authService = ref.read(authServiceProvider);
    return authService.sendOtp(phone: phone);
  }

  Future<String> verifyOtp({required String phone, required String otp}) {
    final authService = ref.read(authServiceProvider);
    return authService.verifyOtp(phone: phone, otp: otp);
  }

  Future<AuthResponseModel> login({
    required String phoneVerificationToken,
    String? name,
    String? email,
  }) async {
    state = const AsyncLoading();

    try {
      final authService = ref.read(authServiceProvider);

      final response = await authService.login(
        phoneVerificationToken: phoneVerificationToken,
        name: name,
        email: email,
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
    required String email,
    required String phoneVerificationToken,
    required bool acceptTerms,
  }) async {
    state = const AsyncLoading();

    try {
      final authService = ref.read(authServiceProvider);

      final response = await authService.register(
        name: name,
        email: email,
        phoneVerificationToken: phoneVerificationToken,
        acceptTerms: acceptTerms,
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
