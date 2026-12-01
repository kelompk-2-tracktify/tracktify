import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/core/widgets/auth_icon_circle.dart';
import 'package:tracktify/core/widgets/auth_scaffold.dart';
import 'package:tracktify/core/widgets/otp_field.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/core/widgets/resend_otp_row.dart';
import 'package:go_router/go_router.dart';
import 'auth_repository.dart';
import 'set_password_screen.dart';

class OtpScreen extends ConsumerStatefulWidget {
  final String email;
  final bool isSignup;

  const OtpScreen({
    super.key,
    required this.email,
    this.isSignup = false,
  });

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _msg(Object message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message.toString())));
  }

  Future<void> _verify() async {
    if (_loading) return;
    if (_code.text.length != kOtpLength) {
      _msg('Masukkan $kOtpLength digit kode');
      return;
    }
    setState(() => _loading = true);
    try {
      if (widget.isSignup) {
        await ref
            .read(authRepositoryProvider)
            .verifySignupOtp(widget.email, _code.text);
      } else {
        await ref
            .read(authRepositoryProvider)
            .verifyResetOtp(widget.email, _code.text);
        if (!mounted) return;
        context.go('/set-password');
      }
    } catch (e) {
      if (mounted) {
        _code.clear();
        _msg(e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _resend() async {
    try {
      if (widget.isSignup) {
        await ref.read(authRepositoryProvider).resendSignupOtp(widget.email);
      } else {
        await ref.read(authRepositoryProvider).sendResetOtp(widget.email);
      }
      _code.clear();
      if (mounted) _msg('Kode baru telah dikirim');
      return true;
    } catch (e) {
      if (mounted) _msg(e);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      header: const AuthIconCircle(Icons.phonelink_lock_outlined),
      title: 'Enter OTP',
      subtitle:
      'Enter the $kOtpLength-digit code sent to your registered\nemail address',
      child: Column(
        children: [
          OtpField(
            controller: _code,
            focusNode: _focus,
            onChanged: (v) {
              if (v.length == kOtpLength) _verify();
            },
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            label: 'Verify Code',
            loading: _loading,
            onPressed: _verify,
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 12),
          ResendOtpRow(onResend: _resend),

          if (widget.isSignup) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loading ? null : () => context.pop(),
              child: const Text('Wrong email address? Change it'),
            ),
          ],
        ],
      ),
    );
  }
}