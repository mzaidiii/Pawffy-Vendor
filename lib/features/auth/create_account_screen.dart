import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pawffy/main.dart';
import 'package:pawffy/features/auth/data/models/auth_api_exception.dart';
import 'package:pawffy/features/auth/providers/auth_controller.dart';
import 'package:pawffy/features/auth/utils/phone_utils.dart';
import 'package:pawffy/features/onboarding/providers/onboarding_provider.dart';
import 'package:pawffy/features/onboarding/screens/onboarding_flow_screen.dart';
import 'package:pawffy/features/home/home_screen.dart';

class CreateAccountScreen extends ConsumerStatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  ConsumerState<CreateAccountScreen> createState() =>
      _CreateAccountScreenState();
}

class _CreateAccountScreenState extends ConsumerState<CreateAccountScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();

  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _otpFocus = FocusNode();

  Country _selectedCountry = kCountries.first;
  String _lastSentEmail = '';
  // Held in memory only — never persisted to secure storage or disk.
  String? _emailVerificationToken;
  bool _phoneConflictPending = false;

  Timer? _resendTimer;
  int _resendSeconds = 0;

  bool _acceptTerms = false;
  bool _otpSent = false;
  bool _isLoading = false;

  String? _nameError;
  String? _emailError;
  String? _phoneError;
  String? _otpError;

  @override
  void initState() {
    super.initState();
    _phoneFocus.addListener(_onPhoneFocusChange);
  }

  void _onPhoneFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneFocus.removeListener(_onPhoneFocusChange);
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _phoneFocus.dispose();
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

  void _resetToDetailsStep() {
    setState(() {
      _otpSent = false;
      _lastSentEmail = '';
      _emailVerificationToken = null;
      _phoneConflictPending = false;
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

  String? _validateName(String value) {
    if (value.trim().isEmpty) return 'Full name is required';
    return null;
  }

  String? _validateOptionalPhone(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return validatePhoneInput(trimmed);
  }

  bool _validateInitialInputs() {
    final nameErr = _validateName(_nameController.text);
    final emailErr = validateEmailInput(_emailController.text.trim());
    final phoneErr = _validateOptionalPhone(_phoneController.text.trim());

    setState(() {
      _nameError = nameErr;
      _emailError = emailErr;
      _phoneError = phoneErr;
    });

    if (nameErr != null || emailErr != null || phoneErr != null) {
      return false;
    }

    if (!_acceptTerms) {
      _showSnackBar(
        'You must accept the terms and conditions',
        isError: true,
      );
      return false;
    }

    return true;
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
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const HomeScreen()),
            (route) => false,
          );
          return;
        }
      }
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const OnboardingFlowScreen()),
        (route) => false,
      );
    } catch (_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const OnboardingFlowScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _handleSendOtp({bool isResend = false}) async {
    if (_resendSeconds > 0 && isResend) return;

    if (!_otpSent && !_validateInitialInputs()) return;

    final email = _otpSent && isResend && _lastSentEmail.isNotEmpty
        ? _lastSentEmail
        : _emailController.text.trim();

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
        _phoneConflictPending = false;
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

  Future<void> _handleVerifyAndRegister() async {
    final name = _nameController.text.trim();
    final rawPhone = _phoneController.text.trim();

    if (_phoneConflictPending) {
      final phoneErr = _validateOptionalPhone(rawPhone);
      setState(() => _phoneError = phoneErr);
      if (phoneErr != null) return;
    }

    final optionalPhone = rawPhone.isEmpty
        ? null
        : formatToE164(rawPhone, dialCode: _selectedCountry.dialCode);

    String? verificationToken = _emailVerificationToken;

    if (verificationToken == null) {
      final otp = _otpController.text.trim();
      final error = validateOtpCode(otp);
      setState(() => _otpError = error);
      if (error != null) return;
    }

    setState(() => _isLoading = true);

    try {
      // Step 2: Verify OTP via email to get single-use in-memory emailVerificationToken.
      if (verificationToken == null) {
        final email = _lastSentEmail.isNotEmpty
            ? _lastSentEmail
            : _emailController.text.trim();
        verificationToken = await ref
            .read(authControllerProvider.notifier)
            .verifyOtp(email: email, otp: _otpController.text.trim());
        _emailVerificationToken = verificationToken;
      }

      // Step 3: Brand-new vendor calls /api/auth/vendor/register directly.
      // Never call /api/auth/session before register for a new vendor.
      await ref.read(authControllerProvider.notifier).register(
            name: name,
            emailVerificationToken: verificationToken,
            phone: optionalPhone,
            acceptTerms: _acceptTerms,
          );

      _emailVerificationToken = null;
      _phoneConflictPending = false;

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const OnboardingFlowScreen()),
        (route) => false,
      );
    } on AuthApiException catch (e) {
      if (!mounted) return;

      if (e.isPhoneConflict) {
        // Email proof is still valid — keep _emailVerificationToken and let user edit or clear phone.
        setState(() {
          _phoneConflictPending = true;
          _phoneError = e.message;
        });
        _phoneFocus.requestFocus();
        _showSnackBar(e.message, isError: true);
      } else if (e.isEmailConflict && _emailVerificationToken != null) {
        // Email already exists — consume the same emailVerificationToken via /api/auth/session.
        try {
          final sessionRes = await ref
              .read(authControllerProvider.notifier)
              .login(emailVerificationToken: _emailVerificationToken!);
          _emailVerificationToken = null;
          _phoneConflictPending = false;

          if (!mounted) return;

          if (sessionRes.user.role == 'partner') {
            await _routeAuthenticatedPartner();
          } else {
            _resetToDetailsStep();
            _showSnackBar(
              'This email address is already registered as a customer account. Please use a different email address.',
              isError: true,
            );
          }
        } on AuthApiException catch (sessionErr) {
          if (!mounted) return;
          if (sessionErr.isUnauthorized) {
            _resetToDetailsStep();
          }
          _showSnackBar(sessionErr.message, isError: true);
        }
      } else if (e.isUnauthorized || e.isTooManyOtpAttempts) {
        _resetToDetailsStep();
        _showSnackBar(e.message, isError: true);
      } else if (e.isRateLimited &&
          !e.isTooManyLoginAttempts &&
          e.retryAfterSeconds != null) {
        _startResendCooldown(e.retryAfterSeconds!);
        _showSnackBar(e.message, isError: true);
      } else {
        _showSnackBar(e.message, isError: true);
      }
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
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: size.height * 0.05),

                // Top Header Text
                SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: 24),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'CREATE',
                          style: GoogleFonts.archivoBlack(
                            fontSize: 48,
                            fontWeight: FontWeight.w400,
                            height: 1.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'YOUR PARTNER ACCOUNT',
                          style: GoogleFonts.archivoBlack(
                            fontSize: 32,
                            fontWeight: FontWeight.w400,
                            height: 1.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: size.height * 0.05),

                // Full Name field
                _buildTextField(
                  controller: _nameController,
                  focusNode: _nameFocus,
                  hint: 'Full Name',
                  icon: Icons.person_outline,
                  errorText: _nameError,
                  isDark: isDark,
                  readOnly: _otpSent && !_isLoading,
                  onChanged: (_) {
                    if (_nameError != null) {
                      setState(
                        () => _nameError = _validateName(_nameController.text),
                      );
                    }
                  },
                  onSubmitted: (_) => _emailFocus.requestFocus(),
                ),
                const SizedBox(height: 14),

                // Email field (changing email clears emailVerificationToken and resets to SEND OTP)
                _buildTextField(
                  controller: _emailController,
                  focusNode: _emailFocus,
                  hint: 'Email Address',
                  icon: Icons.mail_outline,
                  errorText: _emailError,
                  keyboardType: TextInputType.emailAddress,
                  isDark: isDark,
                  readOnly: _isLoading,
                  onChanged: (value) {
                    final normalized = value.trim().toLowerCase();
                    final emailChanged =
                        (_otpSent ||
                            _emailVerificationToken != null ||
                            _phoneConflictPending) &&
                        normalized != _lastSentEmail.trim().toLowerCase();
                    setState(() {
                      if (emailChanged) {
                        _otpSent = false;
                        _lastSentEmail = '';
                        _emailVerificationToken = null;
                        _phoneConflictPending = false;
                        _otpController.clear();
                        _otpError = null;
                      }
                      if (_emailError != null) {
                        _emailError = validateEmailInput(value);
                      }
                    });
                  },
                  onSubmitted: (_) => _phoneFocus.requestFocus(),
                ),
                const SizedBox(height: 14),

                // Optional phone field with country dropdown (stays editable if phone 409 conflict occurred)
                _buildPhoneField(
                  isDark: isDark,
                  readOnly: _otpSent && !_phoneConflictPending && !_isLoading,
                ),
                const SizedBox(height: 14),

                // OTP verification code field (revealed once OTP is sent)
                if (_otpSent && !_phoneConflictPending) ...[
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
                    onSubmitted: (_) => _handleVerifyAndRegister(),
                  ),
                  const SizedBox(height: 14),
                ],

                if (_otpSent)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (!_phoneConflictPending)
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
                        )
                      else
                        Flexible(
                          child: Text(
                            'Email verified — edit or clear phone',
                            style: GoogleFonts.barlow(
                              color: AppColors.success,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      GestureDetector(
                        onTap: _isLoading ? null : _resetToDetailsStep,
                        child: Text(
                          'Change details?',
                          style: GoogleFonts.barlow(
                            color: const Color(0xFFE85D04),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),

                const SizedBox(height: 14),

                // Terms Acceptance Checkbox
                Row(
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: Checkbox(
                        value: _acceptTerms,
                        onChanged: (_otpSent && !_isLoading)
                            ? null
                            : (val) =>
                                setState(() => _acceptTerms = val ?? false),
                        activeColor: const Color(0xFFE85D04),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        side: const BorderSide(
                          color: Color(0xFFE85D04),
                          width: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RichText(
                        text: TextSpan(
                          text: 'I agree to the ',
                          style: GoogleFonts.barlow(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                          children: [
                            TextSpan(
                              text: 'Terms of Service',
                              style: GoogleFonts.barlow(
                                color: const Color(0xFFE85D04),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const TextSpan(text: ' & '),
                            TextSpan(
                              text: 'Privacy Policy',
                              style: GoogleFonts.barlow(
                                color: const Color(0xFFE85D04),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // Submit Button
                ElevatedButton(
                  onPressed: _isLoading
                      ? null
                      : (!_otpSent && _resendSeconds > 0
                          ? null
                          : (_otpSent
                              ? _handleVerifyAndRegister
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
                              _phoneConflictPending
                                  ? 'CONTINUE'
                                  : (_otpSent
                                      ? 'VERIFY & REGISTER'
                                      : (_resendSeconds > 0
                                          ? 'WAIT ${_resendSeconds}S'
                                          : 'SEND OTP')),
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
                const SizedBox(height: 24),

                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: RichText(
                      text: TextSpan(
                        text: 'Already have an account? ',
                        style: GoogleFonts.barlow(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                        ),
                        children: [
                          TextSpan(
                            text: 'Log In',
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

  Widget _buildPhoneField({required bool isDark, bool readOnly = false}) {
    final fillColor = isDark
        ? const Color(0xFF232323)
        : const Color(0xFFF2F2F2);
    final textColor = isDark ? Colors.white : Colors.black87;
    final hintColor = Colors.grey;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _phoneError != null
                  ? Colors.redAccent
                  : (_phoneFocus.hasFocus
                      ? const Color(0xFFE85D04)
                      : Colors.transparent),
              width: _phoneError != null ? 1.2 : 1.5,
            ),
          ),
          padding: const EdgeInsets.only(left: 12, right: 12),
          child: Row(
            children: [
              DropdownButtonHideUnderline(
                child: DropdownButton<Country>(
                  value: _selectedCountry,
                  isDense: true,
                  dropdownColor: const Color(0xFF232323),
                  borderRadius: BorderRadius.circular(12),
                  menuMaxHeight: 350,
                  icon: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.grey,
                    size: 18,
                  ),
                  items: kCountries.map((country) {
                    return DropdownMenuItem<Country>(
                      value: country,
                      child: Text(
                        '${countryFlag(country.code)}  ${country.dialCode}',
                        style: GoogleFonts.barlow(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    );
                  }).toList(),
                  onChanged: readOnly
                      ? null
                      : (val) {
                          if (val != null) {
                            setState(() => _selectedCountry = val);
                          }
                        },
                ),
              ),
              Container(
                height: 22,
                width: 1,
                color: Colors.grey.withValues(alpha: 0.3),
                margin: const EdgeInsets.symmetric(horizontal: 10),
              ),
              Expanded(
                child: TextField(
                  controller: _phoneController,
                  focusNode: _phoneFocus,
                  readOnly: readOnly,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  style: GoogleFonts.barlow(color: textColor, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Phone number (optional)',
                    hintStyle: GoogleFonts.barlow(
                      color: hintColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                    ),
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onChanged: (_) {
                    if (_phoneError != null) {
                      setState(() {
                        _phoneError = _validateOptionalPhone(
                          _phoneController.text.trim(),
                        );
                      });
                    }
                  },
                  onSubmitted: (_) {
                    if (_phoneConflictPending) {
                      _handleVerifyAndRegister();
                    } else if (!_otpSent) {
                      _handleSendOtp();
                    } else {
                      _otpFocus.requestFocus();
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        if (_phoneError != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              _phoneError!,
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
          textInputAction: TextInputAction.next,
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
