import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/core/widgets/auth_scaffold.dart';
import 'package:tracktify/core/widgets/auth_text_field.dart';
import 'package:tracktify/core/widgets/primary_button.dart';

import 'auth_repository.dart';
import 'otp_screen.dart';
import 'validators.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  static const _navy = Color(0xFF0B3B7D);

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _msg(Object message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message.toString())));
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await ref.read(authRepositoryProvider).sendResetOtp(_email.text);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => OtpScreen(email: _email.text.trim())),
      );
    } catch (e) {
      if (mounted) _msg(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Forgot Password',
      subtitle:
      'Enter your email address to receive a reset code\nand regain access to your account.',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AuthTextField(
              controller: _email,
              label: 'Registered Email',
              hint: 'name@gmail.com',
              icon: Icons.mail_outline,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              validator: validateEmail,
            ),
            const SizedBox(height: 6),
            const Text(
              'Make sure you have access to this email inbox.',
              style: TextStyle(fontSize: 12, color: Color(0xFF4A5568)),
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: 'Send Reset Code',
              loading: _loading,
              onPressed: _submit,
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            Center(
              child: TextButton.icon(
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back, size: 16, color: _navy),
                label: const Text(
                  'Back to Login',
                  style: TextStyle(
                    color: _navy,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}