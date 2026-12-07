import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils/utils.dart';
import 'forgot_password_dialog.dart';
import 'server_settings_dialog.dart';

class AuthDialog extends StatefulWidget {
  const AuthDialog({super.key, required this.registerMode});

  final bool registerMode;

  @override
  State<AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends State<AuthDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  late bool _registerMode;
  bool _rememberMe = true;
  bool _acceptTerms = true;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _loading = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _registerMode = widget.registerMode;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  void _switchMode(bool registerMode) {
    if (_registerMode == registerMode) return;
    setState(() {
      _registerMode = registerMode;
      _error = null;
      _info = null;
    });
  }

  Future<void> _openForgotPassword() async {
    final email = await showDialog<String>(
      context: context,
      builder: (_) => ForgotPasswordDialog(initialEmail: _emailCtrl.text),
    );

    if (!mounted || email == null) return;

    setState(() {
      _registerMode = false;
      _emailCtrl.text = email;
      _passwordCtrl.clear();
      _confirmPasswordCtrl.clear();
      _error = null;
      _info = 'Password reset complete. Please sign in.';
    });
  }

  Future<void> _openServerSettings() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const ServerSettingsDialog(),
    );
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    if (_registerMode && !_acceptTerms) {
      setState(() => _error = 'Please accept terms to create your account.');
      return;
    }

    if (ApiService.needsLanServerOnPhone &&
        ApiService.runtimeBaseUrl.trim().isEmpty) {
      setState(() {
        _error =
            'On a real phone you must set the PC address first.\n'
            'Tap "Fix connection" below.';
      });
      return;
    }

    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    setState(() {
      _loading = true;
      _error = null;
      _info = null;
    });

    try {
      final response = _registerMode
          ? await ApiService.register(
              name: name,
              email: email,
              password: password,
            )
          : await ApiService.login(email: email, password: password);

      if (!mounted) return;
      Navigator.pop(context, {
        'token': response['token'],
        'user': response['user'],
        'persistSession': _registerMode ? true : _rememberMe,
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyApiError(e));
      if (isConnectionError(e) || ApiService.needsLanServerOnPhone) {
        // Guide the user straight into the fix dialog.
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (mounted) await _openServerSettings();
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _registerMode ? 'Create Account' : 'Sign In';
    final media = MediaQuery.of(context);
    final dialogWidth = math.min(430.0, media.size.width - 48);
    final maxContentHeight = math.max(
      260.0,
      math.min(620.0, media.size.height - media.viewInsets.bottom - 170),
    );

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Account Access'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _loading ? null : () => _switchMode(false),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: !_registerMode
                        ? Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.14)
                        : null,
                  ),
                  child: const Text('Sign In'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: _loading ? null : () => _switchMode(true),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _registerMode
                        ? Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.14)
                        : null,
                  ),
                  child: const Text('Sign Up'),
                ),
              ),
            ],
          ),
        ],
      ),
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
                    if (_registerMode) ...[
                      TextFormField(
                        controller: _nameCtrl,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                        ),
                        validator: (value) {
                          final name = (value ?? '').trim();
                          if (name.isEmpty) return 'Name is required';
                          if (name.length < 2) return 'Name is too short';
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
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
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscurePassword,
                      textInputAction: _registerMode
                          ? TextInputAction.next
                          : TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: _registerMode
                            ? 'Create Password'
                            : 'Password',
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if ((value ?? '').isEmpty) {
                          return 'Password is required';
                        }
                        if ((value ?? '').length < 6) {
                          return 'Password must be at least 6 characters';
                        }
                        return null;
                      },
                    ),
                    if (_registerMode) ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _confirmPasswordCtrl,
                        obscureText: _obscureConfirmPassword,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Confirm Password',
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
                          if ((value ?? '').isEmpty) {
                            return 'Please confirm password';
                          }
                          if (value != _passwordCtrl.text) {
                            return 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (_registerMode)
                      CheckboxListTile(
                        value: _acceptTerms,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        onChanged: _loading
                            ? null
                            : (value) =>
                                  setState(() => _acceptTerms = value ?? false),
                        title: const Text(
                          'I agree to create an account with these details',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                      )
                    else ...[
                      CheckboxListTile(
                        value: _rememberMe,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        onChanged: _loading
                            ? null
                            : (value) =>
                                  setState(() => _rememberMe = value ?? true),
                        title: const Text(
                          'Remember me on this device',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _loading ? null : _openForgotPassword,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _info!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFB42318),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.center,
                      child: TextButton.icon(
                        onPressed: _loading ? null : _openServerSettings,
                        icon: const Icon(Icons.dns_rounded, size: 17),
                        label: const Text('Fix connection'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Using: ${ApiService.baseUrl}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Theme.of(context).colorScheme.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
        ElevatedButton(
          onPressed: _loading ? null : _submit,
          child: Text(_loading ? 'Please wait...' : title),
        ),
      ],
    );
  }
}
