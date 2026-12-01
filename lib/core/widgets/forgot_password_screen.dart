
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:tracktify/app/theme.dart';
import 'package:tracktify/core/widgets/app_text_field.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/features/auth/validators.dart';
import 'package:tracktify/core/widgets/recovery_scaffold.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState
    extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();

  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;

    setState(() => _loading = true);

    try {
      final email = _email.text.trim();

      await ref
          .read(authRepositoryProvider)
          .sendPasswordResetEmail(email);

      if (!mounted) return;

      context.push('/otp', extra: email);
    } on AuthFailure catch (e) {
      _showMessage(e.message);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RecoveryScaffold(
      title: 'Forgot Password',
      subtitle:
      'Enter your email address to receive a reset link and regain access to your account.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppTextField(
              label: 'Registered Email',
              hint: 'name@kampus.ac.id',
              icon: Icons.mail_outline,
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              validator: validateEmail,
            ),
            const SizedBox(height: 8),
            const Text(
              'Make sure you have access to this email inbox.',
              style: TextStyle(
                color: Colors.grey,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: 'Send Reset Link',
              loading: _loading,
              onPressed: _loading ? null : _submit,
            ),
            const Divider(height: 32),
            Center(
              child: TextButton.icon(
                onPressed: _loading
                    ? null
                    : () => context.go('/login'),
                icon: const Icon(
                  Icons.arrow_back,
                  size: 18,
                ),
                label: const Text('Back to Login'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.navy,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
