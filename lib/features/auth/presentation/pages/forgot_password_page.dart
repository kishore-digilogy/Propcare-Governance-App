import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../injection_container.dart';
import '../../data/datasources/auth_remote_datasource.dart';

enum _ForgotStep { request, verify, reset, success }

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  final _otpFocus = FocusNode();
  final _passwordFocus = FocusNode();

  _ForgotStep _step = _ForgotStep.request;
  bool _loading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _maskedEmail;
  String? _resetToken;
  String? _successMessage;
  String? _infoMessage;

  AuthRemoteDataSource get _auth => sl<AuthRemoteDataSource>();

  @override
  void initState() {
    super.initState();
    final seed = widget.initialEmail?.trim() ?? '';
    if (seed.isNotEmpty) _emailCtrl.text = seed;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _otpFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Future<void> _requestCode() async {
    if (_formKey.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final res = await _auth.requestForgotPassword(
        email: _emailCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _maskedEmail = res.maskedEmail;
        _infoMessage = res.message;
        _step = _ForgotStep.verify;
        _otpCtrl.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _otpFocus.requestFocus();
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Unable to send reset code. Please try again.');
    }
  }

  Future<void> _verifyOtp() async {
    if (_formKey.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final res = await _auth.verifyForgotPasswordOtp(
        email: _emailCtrl.text.trim(),
        otp: _otpCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _resetToken = res.resetToken;
        _infoMessage = res.message;
        _step = _ForgotStep.reset;
        _passwordCtrl.clear();
        _confirmCtrl.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _passwordFocus.requestFocus();
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Invalid or expired code. Please try again.');
    }
  }

  Future<void> _resetPassword() async {
    if (_formKey.currentState?.validate() != true) return;
    final token = _resetToken;
    if (token == null || token.isEmpty) {
      _showError('Reset session expired. Please request a new code.');
      setState(() => _step = _ForgotStep.request);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final message = await _auth.resetForgotPassword(
        email: _emailCtrl.text.trim(),
        resetToken: token,
        newPassword: _passwordCtrl.text,
        confirmPassword: _confirmCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _successMessage = message;
        _step = _ForgotStep.success;
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Unable to reset password. Please try again.');
    }
  }

  void _goToLogin() {
    context.go(AppRoutes.login);
  }

  Future<void> _onPrimary() async {
    switch (_step) {
      case _ForgotStep.request:
        await _requestCode();
        return;
      case _ForgotStep.verify:
        await _verifyOtp();
        return;
      case _ForgotStep.reset:
        await _resetPassword();
        return;
      case _ForgotStep.success:
        _goToLogin();
        return;
    }
  }

  String get _title => switch (_step) {
        _ForgotStep.request => 'Forgot password',
        _ForgotStep.verify => 'Enter verification code',
        _ForgotStep.reset => 'Set new password',
        _ForgotStep.success => 'Password updated',
      };

  String get _subtitle => switch (_step) {
        _ForgotStep.request =>
          'Enter your work email and we\'ll send a 4-digit code.',
        _ForgotStep.verify =>
          'We sent a code to ${_maskedEmail ?? _emailCtrl.text.trim()}.',
        _ForgotStep.reset =>
          'Choose a new password for ${_emailCtrl.text.trim()}.',
        _ForgotStep.success =>
          _successMessage ??
              'Password updated. Sign in with your new password.',
      };

  String get _buttonLabel => switch (_step) {
        _ForgotStep.request => 'Send Code',
        _ForgotStep.verify => 'Verify Code',
        _ForgotStep.reset => 'Update Password',
        _ForgotStep.success => 'Back to Sign In',
      };

  int get _stepIndex => switch (_step) {
        _ForgotStep.request => 0,
        _ForgotStep.verify => 1,
        _ForgotStep.reset => 2,
        _ForgotStep.success => 3,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Builder(
        builder: (context) {
          final screenSize = MediaQuery.of(context).size;
          final isTabletScreen =
              screenSize.shortestSide >= 600 || screenSize.width >= 768;

          return Stack(
            children: [
              Positioned(
                top: isTabletScreen ? -120 : -60,
                right: isTabletScreen ? -120 : -60,
                child: Container(
                  width: isTabletScreen ? 440 : 240,
                  height: isTabletScreen ? 440 : 240,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.primary.withValues(alpha: 0.05),
                  ),
                ),
              ),
              Positioned(
                bottom: isTabletScreen ? -120 : -60,
                left: isTabletScreen ? -120 : -60,
                child: Container(
                  width: isTabletScreen ? 480 : 240,
                  height: isTabletScreen ? 480 : 240,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.04),
                  ),
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isTablet = constraints.maxWidth >= 600;
                    final formWidget = Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize:
                            isTablet ? MainAxisSize.min : MainAxisSize.max,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _loading
                                  ? null
                                  : () {
                                      if (_step == _ForgotStep.request ||
                                          _step == _ForgotStep.success) {
                                        _goToLogin();
                                      } else if (_step == _ForgotStep.verify) {
                                        setState(
                                          () => _step = _ForgotStep.request,
                                        );
                                      } else {
                                        setState(
                                          () => _step = _ForgotStep.verify,
                                        );
                                      }
                                    },
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _step == _ForgotStep.request ||
                                        _step == _ForgotStep.success
                                    ? 'Back to Sign In'
                                    : 'Back',
                                style: GoogleFonts.outfit(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.primaryDark,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          if (!isTablet) const Spacer(flex: 2),
                          Center(
                            child: Image.asset(
                              AppAssets.appIconLight,
                              width: isTablet ? 200 : 180,
                              fit: BoxFit.contain,
                            )
                                .animate()
                                .fadeIn(duration: 500.ms)
                                .scale(
                                  begin: const Offset(0.92, 0.92),
                                  duration: 600.ms,
                                  curve: Curves.easeOut,
                                ),
                          ),
                          const SizedBox(height: 28),
                          if (_step != _ForgotStep.success) ...[
                            _buildStepIndicator(),
                            const SizedBox(height: 22),
                          ],
                          Center(
                            child: Column(
                              children: [
                                Text(
                                  _title,
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.outfit(
                                    color: AppColors.secondary,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _subtitle,
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.outfit(
                                    color: const Color(0xFF64748B),
                                    fontSize: 14,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 28),
                          if (_step == _ForgotStep.success)
                            _buildSuccessBody()
                          else ...[
                            if (_infoMessage != null &&
                                _step != _ForgotStep.request) ...[
                              _buildInfoBanner(_infoMessage!),
                              const SizedBox(height: 16),
                            ],
                            ..._buildStepFields(),
                            const SizedBox(height: 22),
                          ],
                          _buildPrimaryButton(),
                          if (_step == _ForgotStep.verify) ...[
                            const SizedBox(height: 14),
                            Center(
                              child: TextButton(
                                onPressed: _loading ? null : _requestCode,
                                child: Text(
                                  'Resend code',
                                  style: GoogleFonts.outfit(
                                    color: AppColors.primaryDark,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (!isTablet) ...[
                            const Spacer(flex: 3),
                            const SizedBox(height: 16),
                            Center(
                              child: Text(
                                '© 2026 Casa Grande PropCare Governance',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.outfit(
                                  color: const Color(0xFF94A3B8),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ],
                      ),
                    );

                    if (isTablet) {
                      return Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 36,
                          ),
                          child: Column(
                            children: [
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 520),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 44,
                                    vertical: 40,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF0F172A)
                                            .withValues(alpha: 0.07),
                                        blurRadius: 36,
                                        offset: const Offset(0, 14),
                                      ),
                                    ],
                                  ),
                                  child: formWidget,
                                ),
                              ),
                              const SizedBox(height: 24),
                              Text(
                                '© 2026 Casa Grande PropCare Governance',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.outfit(
                                  color: const Color(0xFF94A3B8),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: IntrinsicHeight(child: formWidget),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStepIndicator() {
    const labels = ['Email', 'Code', 'Password'];
    return Row(
      children: List.generate(3, (i) {
        final active = i <= _stepIndex.clamp(0, 2);
        final current = i == _stepIndex.clamp(0, 2);
        return Expanded(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      height: 4,
                      decoration: BoxDecoration(
                        color: active
                            ? AppColors.primary
                            : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      labels[i],
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight:
                            current ? FontWeight.w700 : FontWeight.w500,
                        color: active
                            ? AppColors.primaryDark
                            : const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
              if (i < 2) const SizedBox(width: 8),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildInfoBanner(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.mark_email_read_outlined,
            size: 18,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                color: const Color(0xFF1E3A5F),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessBody() {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: const Color(0xFFDCFCE7),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFBBF7D0)),
          ),
          child: const Icon(
            Icons.check_rounded,
            color: Color(0xFF16A34A),
            size: 36,
          ),
        ).animate().scale(
              begin: const Offset(0.8, 0.8),
              duration: 420.ms,
              curve: Curves.easeOutBack,
            ),
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FDF4),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFBBF7D0)),
          ),
          child: Text(
            _successMessage ??
                'Password updated. Sign in with your new password.',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              color: const Color(0xFF166534),
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 22),
      ],
    );
  }

  List<Widget> _buildStepFields() {
    switch (_step) {
      case _ForgotStep.request:
        return [
          _buildLabel('Email Address'),
          const SizedBox(height: 8),
          _buildTextField(
            controller: _emailCtrl,
            hintText: 'you@company.com',
            prefixIcon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.isEmpty) return 'Please enter your email';
              if (!value.contains('@') || !value.contains('.')) {
                return 'Enter a valid email address';
              }
              return null;
            },
          ),
        ];
      case _ForgotStep.verify:
        return [
          _buildLabel('4-digit code'),
          const SizedBox(height: 8),
          _buildTextField(
            controller: _otpCtrl,
            focusNode: _otpFocus,
            hintText: '••••',
            prefixIcon: Icons.pin_outlined,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            letterSpacing: 8,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.length != 4) return 'Enter the 4-digit code';
              return null;
            },
          ),
        ];
      case _ForgotStep.reset:
        return [
          _buildLabel('New Password'),
          const SizedBox(height: 8),
          _buildTextField(
            controller: _passwordCtrl,
            focusNode: _passwordFocus,
            hintText: 'Enter new password',
            prefixIcon: Icons.lock_outline_rounded,
            obscureText: _obscurePassword,
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: const Color(0xFF64748B),
                size: 20,
              ),
            ),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Enter a new password';
              if (v.length < 6) return 'Password must be at least 6 characters';
              return null;
            },
          ),
          const SizedBox(height: 16),
          _buildLabel('Confirm Password'),
          const SizedBox(height: 8),
          _buildTextField(
            controller: _confirmCtrl,
            hintText: 'Re-enter new password',
            prefixIcon: Icons.lock_outline_rounded,
            obscureText: _obscureConfirm,
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscureConfirm = !_obscureConfirm),
              icon: Icon(
                _obscureConfirm
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: const Color(0xFF64748B),
                size: 20,
              ),
            ),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Confirm your new password';
              if (v != _passwordCtrl.text) return 'Passwords do not match';
              return null;
            },
          ),
        ];
      case _ForgotStep.success:
        return const [];
    }
  }

  Widget _buildPrimaryButton() {
    return GestureDetector(
      onTap: _loading ? null : _onPrimary,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 54,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: _step == _ForgotStep.success
                ? const [Color(0xFF16A34A), Color(0xFF15803D)]
                : const [AppColors.primary, AppColors.primaryDark],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: (_step == _ForgotStep.success
                      ? const Color(0xFF16A34A)
                      : AppColors.primary)
                  .withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Center(
          child: _loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.5,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _buttonLabel,
                      style: GoogleFonts.outfit(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      _step == _ForgotStep.success
                          ? Icons.login_rounded
                          : Icons.arrow_forward_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: GoogleFonts.outfit(
        color: AppColors.secondary,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hintText,
    required IconData prefixIcon,
    bool obscureText = false,
    Widget? suffixIcon,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    FocusNode? focusNode,
    List<TextInputFormatter>? inputFormatters,
    TextAlign textAlign = TextAlign.start,
    double? letterSpacing,
  }) {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      obscureText: obscureText,
      keyboardType: keyboardType,
      validator: validator,
      inputFormatters: inputFormatters,
      textAlign: textAlign,
      style: GoogleFonts.outfit(
        color: AppColors.secondary,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        letterSpacing: letterSpacing,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: GoogleFonts.outfit(
          color: const Color(0xFF94A3B8),
          fontSize: 15,
          letterSpacing: letterSpacing,
        ),
        prefixIcon: Icon(prefixIcon, color: const Color(0xFF64748B), size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
        errorStyle: GoogleFonts.outfit(color: AppColors.error, fontSize: 12),
      ),
    );
  }
}
