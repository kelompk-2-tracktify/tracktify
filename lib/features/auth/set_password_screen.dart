import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/core/widgets/auth_icon_circle.dart';
import 'package:tracktify/core/widgets/auth_scaffold.dart';
import 'package:tracktify/core/widgets/auth_text_field.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:go_router/go_router.dart';
import 'auth_repository.dart';
import 'validators.dart';

class SetPasswordScreen extends ConsumerStatefulWidget {
  const SetPasswordScreen({super.key});

  @override
  ConsumerState<SetPasswordScreen> createState() => _SetPasswordScreenState();
}

class _SetPasswordScreenState extends ConsumerState<SetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _pass.dispose();
    _confirm.dispose();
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
      final repo = ref.read(authRepositoryProvider);
      await repo.updatePassword(_pass.text); // Menyimpan password baru ke database
      await repo.signOut(); // Mengakhiri sesi sementara agar user login ulang
      if (!mounted) return;
      _msg('Password berhasil diubah. Silakan login.');
      context.go('/login'); // <-- 2. Ganti Navigator.popUntil jadi ini
    } catch (e) {
      if (mounted) _msg(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      header: const AuthIconCircle(Icons.vpn_key_outlined),
      title: 'Set New Password',
      subtitle: 'Enter your new password below to regain\naccess.',
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            AuthTextField(
              controller: _pass,
              label: 'Enter New Password',
              hint: 'Minimum 6 characters',
              icon: Icons.lock_outline,
              isPassword: true,
              validator: validatePassword,
            ),
            const SizedBox(height: 16),
            AuthTextField(
              controller: _confirm,
              label: 'Confirm Password',
              hint: 'Re-enter password',
              icon: Icons.lock_reset,
              isPassword: true,
              validator: (v) => v != _pass.text ? 'Password tidak sama' : null,
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: 'Reset Password',
              loading: _loading,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}