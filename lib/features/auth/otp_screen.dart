
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:tracktify/app/theme.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/core/widgets/recovery_scaffold.dart';

const int recoveryOtpLength = 6;

class OtpScreen extends ConsumerStatefulWidget {
  final String email;

  const OtpScreen({
    super.key,
    required this.email,
  });

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _otp = TextEditingController();
  final _focus = FocusNode();

  bool _loading = false;
  bool _resending = false;

  @override
  void initState() {
    super.initState();
    _otp.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _otp.removeListener(_refresh);
    _otp.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _verify() async {
    if (_otp.text.length != recoveryOtpLength) {
      _showMessage('Masukkan kode OTP lengkap');
      return;
    }

    setState(() => _loading = true);

    try {
      await ref.read(authRepositoryProvider).verifyRecoveryOtp(
        email: widget.email,
        token: _otp.text,
      );

      if (!mounted) return;

      context.push('/set-password');
    } on AuthFailure catch (e) {
      _showMessage(e.message);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _resend() async {
    setState(() => _resending = true);

    try {
      await ref
          .read(authRepositoryProvider)
          .sendPasswordResetEmail(widget.email);

      _otp.clear();
      _showMessage('Kode pemulihan telah dikirim ulang');
    } on AuthFailure catch (e) {
      _showMessage(e.message);
    } finally {
      if (mounted) {
        setState(() => _resending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RecoveryScaffold(
      illustration: const RecoveryIllustration(
        icon: Icons.phone_android,
        secondaryIcon: Icons.lock,
      ),
      title: 'Enter OTP',
      subtitle:
      'Enter the ${recoveryOtpLength}-digit code sent to your registered email address.',
      child: Column(
        children: [
          GestureDetector(
            onTap: () => _focus.requestFocus(),
            child: Stack(
              children: [
                Row(
                  children: List.generate(
                    recoveryOtpLength,
                        (index) {
                      final value = _otp.text;
                      final digit = index < value.length
                          ? value[index]
                          : '';

                      return Expanded(
                        child: Container(
                          height: 64,
                          margin: EdgeInsets.only(
                            right: index == recoveryOtpLength - 1
                                ? 0
                                : 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F4F8),
                            border: Border.all(
                              color: AppColors.fieldBorder,
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            digit,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Positioned.fill(
                  child: Opacity(
                    opacity: 0,
                    child: TextField(
                      controller: _otp,
                      focusNode: _focus,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(
                          recoveryOtpLength,
                        ),
                      ],
                      maxLength: recoveryOtpLength,
                      onSubmitted: (_) => _verify(),
                      decoration: const InputDecoration(
                        counterText: '',
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          PrimaryButton(
            label: 'Verify Code',
            loading: _loading,
            onPressed: _loading ? null : _verify,
          ),
          const Divider(height: 32),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                "Didn't receive a code? ",
                style: TextStyle(
                  color: Colors.grey,
                  fontSize: 13,
                ),
              ),
              TextButton(
                onPressed: _loading || _resending ? null : _resend,
                child: _resending
                    ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
                    : const Text(
                  'Resend OTP',
                  style: TextStyle(
                    decoration: TextDecoration.underline,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
