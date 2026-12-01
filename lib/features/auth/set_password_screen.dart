
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:tracktify/app/theme.dart';
import 'package:tracktify/core/widgets/app_text_field.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/features/auth/validators.dart';
import 'package:tracktify/core/widgets/recovery_scaffold.dart';

class SetPasswordScreen extends ConsumerStatefulWidget {
  const SetPasswordScreen({super.key});

  @override
  ConsumerState<SetPasswordScreen> createState() =>
      _SetPasswordScreenState();
}

class _SetPasswordScreenState
    extends ConsumerState<SetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _loading = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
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
      final auth = ref.read(authRepositoryProvider);

      await auth.updatePassword(_password.text);

      // Akhiri session recovery agar pengguna login kembali
      // menggunakan password yang baru dibuat.
      await auth.signOut();

      if (!mounted) return;

      context.go('/login');

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password berhasil diperbarui'),
        ),
      );
    } on AuthFailure catch (e) {
      _showMessage(e.message);
    } catch (_) {
      _showMessage('Terjadi kesalahan. Silakan coba lagi.');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RecoveryScaffold(
      illustration: const RecoveryIllustration(
        icon: Icons.lock,
        secondaryIcon: Icons.key,
      ),
      title: 'Set New Password',
      subtitle:
      'Enter your new password below to regain access.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppTextField(
              label: 'Enter New Password',
              hint: 'Minimum 6 characters',
              icon: Icons.lock_outline,
              controller: _password,
              isPassword: true,
              validator: validatePassword,
            ),
            const SizedBox(height: 16),
            AppTextField(
              label: 'Confirm Password',
              hint: 'Re-enter password',
              icon: Icons.lock_reset_outlined,
              controller: _confirm,
              isPassword: true,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Konfirmasi password wajib diisi';
                }

                if (value != _password.text) {
                  return 'Password tidak sama';
                }

                return null;
              },
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Update Password',
              loading: _loading,
              onPressed: _loading ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
