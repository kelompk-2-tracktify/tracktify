import 'package:flutter/material.dart';

class AuthTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool isPassword;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final String? Function(String?)? validator;

  const AuthTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.isPassword = false,
    this.keyboardType,
    this.autofillHints,
    this.validator,
  });

  @override
  State<AuthTextField> createState() => _AuthTextFieldState();
}

class _AuthTextFieldState extends State<AuthTextField> {
  static const _navy = Color(0xFF0B3B7D);
  static const _border = Color(0xFFD3DAE6);
  static const _hint = Color(0xFF9AA5B8);
  static const _icon = Color(0xFF2B3A55);

  bool _hidden = true;

  OutlineInputBorder _outline(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: widget.controller,
          obscureText: widget.isPassword && _hidden,
          keyboardType: widget.keyboardType,
          autofillHints: widget.autofillHints,
          validator: widget.validator,
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: const TextStyle(color: _hint),
            prefixIcon: Icon(widget.icon, size: 20, color: _icon),
            suffixIcon: widget.isPassword
                ? IconButton(
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
                color: _icon,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            )
                : null,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            enabledBorder: _outline(_border),
            focusedBorder: _outline(_navy),
            errorBorder: _outline(Colors.red),
            focusedErrorBorder: _outline(Colors.red),
          ),
        ),
      ],
    );
  }
}