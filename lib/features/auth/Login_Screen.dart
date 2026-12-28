import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pawffy/main.dart';
import 'package:pawffy/features/auth/data/models/auth_api_exception.dart';
import 'package:pawffy/features/auth/providers/auth_controller.dart';
import 'package:pawffy/features/auth/utils/phone_utils.dart';
import 'package:pawffy/features/auth/create_account_screen.dart';
import 'package:pawffy/features/onboarding/screens/onboarding_flow_screen.dart';
import 'package:pawffy/features/onboarding/providers/onboarding_provider.dart';
import 'package:pawffy/features/home/home_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _emailFocus = FocusNode();
  final _otpFocus = FocusNode();

  String _lastSentEmail = '';
  // Held in memory only — never persisted to secure storage or disk.
  String? _emailVerificationToken;

  Timer? _resendTimer;
  int _resendSeconds = 0;

  bool _otpSent = false;
  bool _isLoading = false;

  String? _emailError;
  String? _otpError;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _emailController.dispose();
    _otpController.dispose();
    _emailFocus.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  void _startResendCooldown(int seconds) {
    _resendTimer?.cancel();
    final duration = seconds > 0 ? seconds : 60;
    setState(() => _resendSeconds = duration);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  void _resetToEmailStep() {
    setState(() {
      _otpSent = false;
      _lastSentEmail = '';
      _emailVerificationToken = null;
      _otpController.clear();
      _otpError = null;
    });
  }

  void _showSnackBar(String message, {required bool isError}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
      ),
    );
  }

  void _showTermsDialog(BuildContext context, String title) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: GoogleFonts.archivoBlack(color: Colors.white, fontSize: 18),
        ),
        content: Text(
          'Please visit our website or contact support for full details regarding our $title.',
          style: GoogleFonts.barlow(color: Colors.white70, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'OK',
              style: GoogleFonts.barlow(
                color: const Color(0xFFE85D04),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _routeAuthenticatedPartner() async {
    final onboardingService = ref.read(onboardingServiceProvider);
    try {
      final res = await onboardingService.getOnboardingState();
      final ok = res['success'] as bool? ?? false;

      if (!mounted) return;

      if (ok && res['data'] != null) {
        final data = res['data'] as Map<String, dynamic>;
        final business = data['business'] as Map<String, dynamic>?;
        final status = business?['verificationStatus']?.toString() ?? 'draft';

        if (status == 'pending' || status == 'verified') {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const HomeScreen()),
          );
          return;
        }
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const OnboardingFlowScreen()),
      );
    } catch (_) {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const OnboardingFlowScreen()),
      );
    }
  }

  Future<void> _handleSendOtp({bool isResend = false}) async {
    if (_resendSeconds > 0 && isResend) return;

    final email = _otpSent && isResend && _lastSentEmail.isNotEmpty
        ? _lastSentEmail
        : _emailController.text.trim();

    if (!_otpSent || !isResend) {
      final error = validateEmailInput(email);
      setState(() => _emailError = error);
      if (error != null) return;
    }

    setState(() => _isLoading = true);

    try {
      final result = await ref
          .read(authControllerProvider.notifier)
          .sendOtp(email: email);

      if (!mounted) return;

      _showSnackBar(result.message, isError: false);
      setState(() {
        _lastSentEmail = result.email;
        _emailVerificationToken = null; // New send invalidates previous token
        _otpSent = true;
        _otpController.clear();
        _otpError = null;
      });
      _startResendCooldown(60);
      _otpFocus.requestFocus();
    } on AuthApiException catch (e) {
      if (!mounted) return;
      if (e.isRateLimited &&
          !e.isTooManyLoginAttempts &&
          e.retryAfterSeconds != null) {
        _startResendCooldown(e.retryAfterSeconds!);
      }
      _showSnackBar(e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleVerifyAndLogin() async {
    String? verificationToken = _emailVerificationToken;

    if (verificationToken == null) {
      final otp = _otpController.text.trim();
      final error = validateOtpCode(otp);
      setState(() => _otpError = error);
      if (error != null) return;
    }

    setState(() => _isLoading = true);

    try {
      if (verificationToken == null) {
        final email = _lastSentEmail.isNotEmpty
            ? _lastSentEmail
            : _emailController.text.trim();
        verificationToken = await ref
            .read(authControllerProvider.notifier)
            .verifyOtp(email: email, otp: _otpController.text.trim());
        _emailVerificationToken = verificationToken;
      }

      // Omit `email` — backend derives it from `emailVerificationToken`.
      final response = await ref
          .read(authControllerProvider.notifier)
          .login(emailVerificationToken: verificationToken);

      _emailVerificationToken = null;

      if (!mounted) return;

      if (response.user.role == 'partner') {
        await _routeAuthenticatedPartner();
      } else {
        _resetToEmailStep();
        _showSnackBar(
          'This email address is registered as a customer account. Please sign in with a partner account.',
          isError: true,
        );
      }
    } on AuthApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized || e.isTooManyOtpAttempts) {
        _resetToEmailStep();
      } else if (e.isRateLimited &&
          !e.isTooManyLoginAttempts &&
          e.retryAfterSeconds != null) {
        _startResendCooldown(e.retryAfterSeconds!);
      }
      _showSnackBar(e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: size.height * 0.12),

                SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              'HELLO,',
                              style: GoogleFonts.archivoBlack(
                                fontSize: 52,
                                fontWeight: FontWeight.w400,
                                height: 1.0,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: Image.asset(
                                'android/assets/LoginDog.png',
                                width: 102,
                                height: 60,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 105,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE85D04),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'WELCOME BACK!',
                          style: GoogleFonts.archivoBlack(
                            fontSize: 35,
                            fontWeight: FontWeight.w400,
                            height: 1.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: size.height * 0.08),

                // Email address field
                _buildTextField(
                  controller: _emailController,
                  focusNode: _emailFocus,
                  hint: 'Email address',
                  icon: Icons.mail_outline,
                  errorText: _emailError,
                  keyboardType: TextInputType.emailAddress,
                  readOnly: _isLoading,
                  isDark: isDark,
                  onChanged: (value) {
                    final normalized = value.trim().toLowerCase();
                    final emailChanged =
                        (_otpSent || _emailVerificationToken != null) &&
                        normalized != _lastSentEmail.trim().toLowerCase();
                    setState(() {
                      if (emailChanged) {
                        _otpSent = false;
                        _lastSentEmail = '';
                        _emailVerificationToken = null;
                        _otpController.clear();
                        _otpError = null;
                      }
                      if (_emailError != null) {
                        _emailError = validateEmailInput(value);
                      }
                    });
                  },
                  onSubmitted: (_) {
                    if (!_otpSent) {
                      _handleSendOtp();
                    } else {
                      _otpFocus.requestFocus();
                    }
                  },
                ),
                const SizedBox(height: 14),

                // OTP verification code field (revealed once OTP is sent)
                if (_otpSent) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 10),
                      child: Text(
                        'Enter the 6-digit verification code sent to $_lastSentEmail',
                        style: GoogleFonts.barlow(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  _buildTextField(
                    controller: _otpController,
                    focusNode: _otpFocus,
                    hint: '6-digit Verification Code',
                    icon: Icons.lock_outline,
                    errorText: _otpError,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    isDark: isDark,
                    onChanged: (_) {
                      if (_otpError != null) {
                        setState(
                          () => _otpError = validateOtpCode(_otpController.text),
                        );
                      }
                    },
                    onSubmitted: (_) => _handleVerifyAndLogin(),
                  ),
                  const SizedBox(height: 14),
                ],

                if (_otpSent)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: (_isLoading || _resendSeconds > 0)
                            ? null
                            : () => _handleSendOtp(isResend: true),
                        child: Text(
                          _resendSeconds > 0
                              ? 'Resend code in ${_resendSeconds}s'
                              : 'Resend OTP',
                          style: GoogleFonts.barlow(
                            color: _resendSeconds > 0
                                ? Colors.grey
                                : const Color(0xFFE85D04),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: _isLoading
                            ? null
                            : () {
                                _resetToEmailStep();
                                _emailFocus.requestFocus();
                              },
                        child: Text(
                          'Change email?',
                          style: GoogleFonts.barlow(
                            color: const Color(0xFFE85D04),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),

                const SizedBox(height: 22),

                ElevatedButton(
                  onPressed: _isLoading
                      ? null
                      : (!_otpSent && _resendSeconds > 0
                          ? null
                          : (_otpSent
                              ? _handleVerifyAndLogin
                              : _handleSendOtp)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE85D04),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(
                      0xFFE85D04,
                    ).withValues(alpha: 0.6),
                    minimumSize: const Size(double.infinity, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _otpSent
                                  ? 'VERIFY & LOGIN'
                                  : (_resendSeconds > 0
                                      ? 'WAIT ${_resendSeconds}S'
                                      : 'SEND OTP'),
                              style: GoogleFonts.barlow(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_outward, size: 18),
                          ],
                        ),
                ),

                // Terms + consent text (email entry step only)
                if (!_otpSent) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: RichText(
                      textAlign: TextAlign.center,
                      text: TextSpan(
                        style: GoogleFonts.barlow(
                          fontSize: 12,
                          height: 1.45,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                        children: [
                          const TextSpan(
                            text: 'By continuing, you agree to our ',
                          ),
                          TextSpan(
                            text: 'Terms of Service',
                            style: GoogleFonts.barlow(
                              color: const Color(0xFFE85D04),
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              decorationColor: const Color(0xFFE85D04),
                            ),
                            recognizer: TapGestureRecognizer()
                              ..onTap = () =>
                                  _showTermsDialog(context, 'Terms of Service'),
                          ),
                          const TextSpan(text: ' and '),
                          TextSpan(
                            text: 'Privacy Policy',
                            style: GoogleFonts.barlow(
                              color: const Color(0xFFE85D04),
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              decorationColor: const Color(0xFFE85D04),
                            ),
                            recognizer: TapGestureRecognizer()
                              ..onTap = () =>
                                  _showTermsDialog(context, 'Privacy Policy'),
                          ),
                          const TextSpan(
                            text:
                                '. You consent to receive email verification codes from ThePawffy.',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 22),

                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CreateAccountScreen(),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: RichText(
                      text: TextSpan(
                        text: "Don't have an account? ",
                        style: GoogleFonts.barlow(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                        ),
                        children: [
                          TextSpan(
                            text: 'Create account',
                            style: GoogleFonts.barlow(
                              color: const Color(0xFFE85D04),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required bool isDark,
    FocusNode? focusNode,
    String? errorText,
    bool readOnly = false,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    final fillColor = isDark
        ? const Color(0xFF232323)
        : const Color(0xFFF2F2F2);
    final textColor = isDark ? Colors.white : Colors.black87;
    final hintColor = Colors.grey;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          focusNode: focusNode,
          readOnly: readOnly,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          textInputAction: TextInputAction.done,
          style: GoogleFonts.barlow(color: textColor),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.barlow(
              color: hintColor,
              fontWeight: FontWeight.w400,
            ),
            prefixIcon: Icon(icon, color: hintColor, size: 20),
            filled: true,
            fillColor: fillColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: errorText != null
                  ? const BorderSide(color: Colors.redAccent, width: 1.2)
                  : BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: errorText != null
                  ? const BorderSide(color: Colors.redAccent, width: 1.5)
                  : const BorderSide(color: Color(0xFFE85D04), width: 1.5),
            ),
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              errorText,
              style: GoogleFonts.barlow(
                color: Colors.redAccent,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
