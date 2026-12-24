import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'package:pawffy/core/Storage/storage_service.dart';
import 'package:pawffy/features/auth/Login_Screen.dart';
import 'api_constants.dart';
import 'logging_interceptor.dart';

class DioClient {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static bool _isHandlingUnauthorized = false;

  static const Set<String> _publicAuthPaths = {
    ApiConstants.otpSend,
    ApiConstants.otpVerify,
    ApiConstants.session,
    ApiConstants.register,
    ApiConstants.forgotPassword,
    ApiConstants.resetPassword,
  };

  static final Dio dio = _initDio();

  static Dio _initDio() {
    final client = Dio(
      BaseOptions(
        baseUrl: ApiConstants.baseUrl,
        connectTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 60),
        headers: {'Content-Type': 'application/json'},
      ),
    );

    client.interceptors.add(LoggingInterceptor());
    client.interceptors.add(
      InterceptorsWrapper(
        onError: (err, handler) async {
          final statusCode = err.response?.statusCode;
          final path = err.requestOptions.path;
          final hasAuthHeader =
              err.requestOptions.headers.containsKey('Authorization') ||
              err.requestOptions.headers.containsKey('authorization');

          if (statusCode == 401 &&
              hasAuthHeader &&
              !_publicAuthPaths.contains(path) &&
              !_isHandlingUnauthorized) {
            _isHandlingUnauthorized = true;
            try {
              await StorageService.clearAll();
              final navState = navigatorKey.currentState;
              if (navState != null) {
                navState.pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                  (route) => false,
                );
              }
            } finally {
              Future.microtask(() => _isHandlingUnauthorized = false);
            }
          }

          handler.next(err);
        },
      ),
    );

    return client;
  }
}

