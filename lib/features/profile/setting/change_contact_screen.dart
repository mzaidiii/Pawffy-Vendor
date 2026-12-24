import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:pawffy/main.dart';
import 'package:pawffy/features/auth/data/models/auth_api_exception.dart';
import 'package:pawffy/features/auth/providers/auth_provider.dart';
import 'package:pawffy/features/auth/providers/current_user_provider.dart';
import 'package:pawffy/features/auth/utils/phone_utils.dart';
import 'package:pawffy/core/Storage/storage_service.dart';

class ChangeContactScreen extends ConsumerStatefulWidget {
  final bool isPhone;

  const ChangeContactScreen({super.key, required this.isPhone});

  @override
  ConsumerState<ChangeContactScreen> createState() =>
      _ChangeContactScreenState();
}

class _ChangeContactScreenState extends ConsumerState<ChangeContactScreen> {
  final _inputCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController(); // Only for email updates

  // OTP inputs
  final List<TextEditingController> _otpCtrls =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFocuses = List.generate(6, (_) => FocusNode());

  String _lastSentValue = '';
  Timer? _resendTimer;
  int _resendSeconds = 0;

  bool _isOtpSent = false;
  bool _isProcessing = false;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _inputCtrl.dispose();
    _passwordCtrl.dispose();
    for (var ctrl in _otpCtrls) {
      ctrl.dispose();
    }
    for (var node in _otpFocuses) {
      node.dispose();
    }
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

  void _clearOtpFields() {
    for (final ctrl in _otpCtrls) {
      ctrl.clear();
    }
  }

  String _normalizePhone(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (cleaned.startsWith('+')) {
      return '+${cleaned.substring(1).replaceAll(RegExp(r'\D'), '')}';
    }
    return cleaned.replaceAll(RegExp(r'\D'), '');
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

  Future<void> _handleSendOtp({bool isResend = false}) async {
    if (_resendSeconds > 0 && isResend) return;

    final rawValue =
        isResend && _lastSentValue.isNotEmpty ? _lastSentValue : _inputCtrl.text.trim();
    if (rawValue.isEmpty) {
      _showSnackBar(
        widget.isPhone
            ? 'Please enter a mobile number'
            : 'Please enter an email address',
        isError: true,
      );
      return;
    }

    String targetValue = rawValue;
    if (widget.isPhone) {
      final normalized = _normalizePhone(rawValue);
      if (!normalized.startsWith('+')) {
        _showSnackBar(
          'Include country code (e.g. +919876543210)',
          isError: true,
        );
        return;
      }
      final err = validatePhoneInput(normalized);
      if (err != null) {
        _showSnackBar(err, isError: true);
        return;
      }
      targetValue = normalized;
    }

    setState(() => _isProcessing = true);
    final token = await StorageService.getToken();
    if (token == null) {
      if (mounted) setState(() => _isProcessing = false);
      return;
    }

    try {
      if (widget.isPhone) {
        await ref
            .read(authServiceProvider)
            .requestPhoneChange(newPhone: targetValue, token: token);
      } else {
        await ref.read(authServiceProvider).requestEmailChange(
              newEmail: targetValue,
              token: token,
            );
      }

      if (!mounted) return;

      _clearOtpFields();
      setState(() {
        _lastSentValue = targetValue;
        _isOtpSent = true;
        _isProcessing = false;
      });
      _startResendCooldown(60);
      _showSnackBar('Verification code sent successfully!', isError: false);
    } on AuthApiException catch (e) {
      if (!mounted) return;
      if (e.isRateLimited && e.retryAfterSeconds != null) {
        _startResendCooldown(e.retryAfterSeconds!);
      }
      setState(() => _isProcessing = false);
      _showSnackBar(e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnackBar(
        e.toString().replaceAll('Exception:', '').trim(),
        isError: true,
      );
    }
  }

  Future<void> _handleVerifyOtp() async {
    final otp = _otpCtrls.map((ctrl) => ctrl.text.trim()).join();
    final otpErr = validateOtpCode(otp);
    if (otpErr != null) {
      _showSnackBar('Please enter a 6-digit code', isError: true);
      return;
    }

    setState(() => _isProcessing = true);
    final token = await StorageService.getToken();
    if (token == null) {
      if (mounted) setState(() => _isProcessing = false);
      return;
    }

    final targetValue = _lastSentValue.isNotEmpty
        ? _lastSentValue
        : (widget.isPhone
            ? _normalizePhone(_inputCtrl.text.trim())
            : _inputCtrl.text.trim());

    try {
      String freshToken;
      if (widget.isPhone) {
        freshToken = await ref.read(authServiceProvider).verifyPhoneChange(
              newPhone: targetValue,
              otp: otp,
              token: token,
            );
      } else {
        freshToken = await ref.read(authServiceProvider).verifyEmailChange(
              newEmail: targetValue,
              verificationToken: otp,
              token: token,
            );
      }

      // Replace saved JWT — old token stops working because tokenVersion increments.
      await StorageService.saveToken(freshToken);

      // Refresh current user profile notifier
      ref.invalidate(currentUserProvider);

      if (mounted) {
        _showSnackBar(
          widget.isPhone
              ? 'Phone number updated successfully!'
              : 'Email address updated successfully!',
          isError: false,
        );
        Navigator.pop(context); // Pop back to settings screen
      }
    } on AuthApiException catch (e) {
      if (!mounted) return;
      if (e.isTooManyOtpAttempts) {
        _clearOtpFields();
        setState(() {
          _isOtpSent = false;
          _isProcessing = false;
        });
      } else {
        if (e.isRateLimited && e.retryAfterSeconds != null) {
          _startResendCooldown(e.retryAfterSeconds!);
        }
        setState(() => _isProcessing = false);
      }
      _showSnackBar(e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnackBar(
        e.toString().replaceAll('Exception:', '').trim(),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = widget.isPhone ? 'MOBILE NUMBER' : 'EMAIL ADDRESS';
    final label = widget.isPhone ? 'Mobile Number' : 'Email Address';
    final placeholder = widget.isPhone ? '+91XXXXXXXXXX' : 'Enter new email';

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: isDark ? AppColors.white : AppColors.black,
            size: 20,
          ),
          onPressed: () {
            if (_isOtpSent) {
              _clearOtpFields();
              setState(() => _isOtpSent = false);
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: Text(
          title,
          style: GoogleFonts.barlow(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: isDark ? AppColors.white : AppColors.black,
            letterSpacing: 0.5,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(
                  children: [
                    const SizedBox(height: 20),
                    // Contact Change Visual Header
                    Container(
                      width: 90,
                      height: 90,
                      decoration: const BoxDecoration(
                        color: Color(0x15E85D04),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          widget.isPhone
                              ? Icons.phone_iphone_outlined
                              : Icons.mail_outline_rounded,
                          color: AppColors.orange,
                          size: 46,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.isPhone
                          ? 'Update your Mobile Number'
                          : 'Update your Email Address',
                      style: GoogleFonts.barlow(
                        fontSize: 16,
                        color: isDark ? Colors.white : Colors.black,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.isPhone
                          ? 'We will send a verification code\nto your new number.'
                          : 'We will send a verification code\nto your new email.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 36),

                    if (!_isOtpSent) ...[
                      // Input Form View
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _buildLabel(label),
                      ),
                      TextField(
                        controller: _inputCtrl,
                        keyboardType: widget.isPhone
                            ? TextInputType.phone
                            : TextInputType.emailAddress,
                        decoration: InputDecoration(
                          hintText: placeholder,
                        ),
                      ),
                    ] else ...[
                      // OTP Digit Verification View
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _buildLabel('Enter OTP'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: List.generate(6, (index) {
                          return SizedBox(
                            width: 46,
                            height: 52,
                            child: TextField(
                              controller: _otpCtrls[index],
                              focusNode: _otpFocuses[index],
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              textAlign: TextAlign.center,
                              maxLength: 1,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold),
                              decoration: const InputDecoration(
                                counterText: '',
                                contentPadding:
                                    EdgeInsets.symmetric(vertical: 12),
                              ),
                              onChanged: (value) {
                                if (value.isNotEmpty) {
                                  if (index < 5) {
                                    _otpFocuses[index + 1].requestFocus();
                                  } else {
                                    _otpFocuses[index].unfocus();
                                  }
                                } else {
                                  if (index > 0) {
                                    _otpFocuses[index - 1].requestFocus();
                                  }
                                }
                              },
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: GestureDetector(
                          onTap: (_isProcessing || _resendSeconds > 0)
                              ? null
                              : () => _handleSendOtp(isResend: true),
                          child: Text(
                            _resendSeconds > 0
                                ? 'Resend code in ${_resendSeconds}s'
                                : 'Resend OTP',
                            style: GoogleFonts.barlow(
                              color: _resendSeconds > 0
                                  ? Colors.grey
                                  : AppColors.orange,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Submit Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _isProcessing
                      ? null
                      : (!_isOtpSent && _resendSeconds > 0
                          ? null
                          : (_isOtpSent ? _handleVerifyOtp : _handleSendOtp)),
                  child: _isProcessing
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Text(
                          _isOtpSent
                              ? 'VERIFY & UPDATE'
                              : (_resendSeconds > 0
                                  ? 'WAIT ${_resendSeconds}S'
                                  : 'SEND OTP'),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
        ),
      ),
    );
  }
}
