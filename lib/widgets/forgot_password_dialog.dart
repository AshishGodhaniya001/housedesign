import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils/utils.dart';

class ForgotPasswordDialog extends StatefulWidget {
  const ForgotPasswordDialog({super.key, required this.initialEmail});

  final String initialEmail;

  @override
  State<ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<ForgotPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailCtrl = TextEditingController(
    text: widget.initialEmail.trim(),
  );
  final _otpCtrl = TextEditingController();
  final _newPasswordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _loading = false;
  bool _otpSent = false;
  bool _otpVerified = false;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  String? _error;
  String? _info;
  String? _resetToken;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPasswordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    FocusScope.of(context).unfocus();
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });

    try {
      final result = await ApiService.sendForgotPasswordOtp(
        email: _emailCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _otpSent = true;
        _otpVerified = false;
        _resetToken = null;
        _otpCtrl.clear();
        _newPasswordCtrl.clear();
        _confirmPasswordCtrl.clear();
        _info = (result['message'] ?? 'OTP sent. Check your email.').toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyApiError(e));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _verifyOtp() async {
    FocusScope.of(context).unfocus();
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });

    try {
      final result = await ApiService.verifyForgotPasswordOtp(
        email: _emailCtrl.text.trim(),
        otp: _otpCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _otpVerified = true;
        _resetToken = (result['resetToken'] ?? '').toString();
        _info = (result['message'] ?? 'OTP verified. Set a new password.')
            .toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyApiError(e));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _resetPassword() async {
    FocusScope.of(context).unfocus();
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;
    if (_resetToken == null) {
      setState(() => _error = 'Verify OTP first');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });

    try {
      await ApiService.resetForgotPassword(
        email: _emailCtrl.text.trim(),
        resetToken: _resetToken!,
        newPassword: _newPasswordCtrl.text,
      );
      if (!mounted) return;
      Navigator.pop(context, _emailCtrl.text.trim());
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyApiError(e));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _resetFlow() {
    setState(() {
      _otpSent = false;
      _otpVerified = false;
      _resetToken = null;
      _error = null;
      _info = null;
      _otpCtrl.clear();
      _newPasswordCtrl.clear();
      _confirmPasswordCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dialogWidth = math.min(430.0, media.size.width - 48);
    final maxContentHeight = math.max(
      240.0,
      math.min(560.0, media.size.height - media.viewInsets.bottom - 170),
    );

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      title: const Text('Forgot Password'),
      content: SizedBox(
        width: dialogWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxContentHeight),
          child: Form(
            key: _formKey,
            child: GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'First verify your email, then set a new password',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _emailCtrl,
                      readOnly: _otpSent,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: _otpSent
                          ? TextInputAction.next
                          : TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Email Address',
                      ),
                      validator: (value) {
                        final email = (value ?? '').trim();
                        if (email.isEmpty) return 'Email is required';
                        if (!isValidEmail(email)) return 'Enter a valid email';
                        return null;
                      },
                    ),
                    if (_otpSent) ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _otpCtrl,
                        readOnly: _otpVerified,
                        keyboardType: TextInputType.number,
                        textInputAction: _otpVerified
                            ? TextInputAction.next
                            : TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: 'Email OTP',
                          hintText: 'Enter 6-digit code',
                        ),
                        validator: (value) {
                          if (!_otpSent) return null;
                          final otp = (value ?? '').trim();
                          if (otp.isEmpty) return 'OTP is required';
                          if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
                            return 'Enter a valid 6-digit OTP';
                          }
                          return null;
                        },
                      ),
                    ],
                    if (_otpVerified) ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _newPasswordCtrl,
                        obscureText: _obscureNewPassword,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'New Password',
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () =>
                                  _obscureNewPassword = !_obscureNewPassword,
                            ),
                            icon: Icon(
                              _obscureNewPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (!_otpVerified) return null;
                          if ((value ?? '').isEmpty) {
                            return 'New password is required';
                          }
                          if ((value ?? '').length < 6) {
                            return 'Password must be at least 6 characters';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _confirmPasswordCtrl,
                        obscureText: _obscureConfirmPassword,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Confirm New Password',
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscureConfirmPassword =
                                  !_obscureConfirmPassword,
                            ),
                            icon: Icon(
                              _obscureConfirmPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (!_otpVerified) return null;
                          if ((value ?? '').isEmpty) {
                            return 'Please confirm your password';
                          }
                          if (value != _newPasswordCtrl.text) {
                            return 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _info!,
                        style: const TextStyle(
                          color: Color(0xFF0A7A3E),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFB42318),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (_otpSent)
          TextButton(
            onPressed: _loading ? null : _resetFlow,
            child: const Text('Start Over'),
          ),
        ElevatedButton(
          onPressed: _loading
              ? null
              : (_otpVerified
                    ? _resetPassword
                    : (_otpSent ? _verifyOtp : _sendOtp)),
          child: Text(
            _loading
                ? 'Please wait...'
                : (_otpVerified
                      ? 'Update Password'
                      : (_otpSent ? 'Verify OTP' : 'Send OTP')),
          ),
        ),
      ],
    );
  }
}
