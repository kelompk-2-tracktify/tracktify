import 'package:flutter/material.dart';

class AuthIconCircle extends StatelessWidget {
  final IconData icon;
  const AuthIconCircle(this.icon, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 150,
      height: 150,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      // Ganti dengan Image.asset(...) kalau sudah punya ilustrasi
      child: Icon(icon, size: 72, color: const Color(0xFF0057C8)),
    );
  }
}