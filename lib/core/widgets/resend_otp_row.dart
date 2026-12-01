import 'dart:async';
import 'package:flutter/material.dart';

class ResendOtpRow extends StatefulWidget {
  /// Return true kalau kode berhasil dikirim ulang (cooldown diulang).
  final Future<bool> Function() onResend;
  final int cooldownSeconds;

  const ResendOtpRow({
    super.key,
    required this.onResend,
    this.cooldownSeconds = 60,
  });

  @override
  State<ResendOtpRow> createState() => _ResendOtpRowState();
}

class _ResendOtpRowState extends State<ResendOtpRow> {
  late int _left;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _left = widget.cooldownSeconds;
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  Future<void> _resend() async {
    final sent = await widget.onResend();
    if (sent && mounted) {
      setState(() => _left = widget.cooldownSeconds);
      _startTimer();
    }
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF0B3B7D);
    final waiting = _left > 0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          "Didn't receive a code? ",
          style: TextStyle(fontSize: 13, color: Color(0xFF4A5568)),
        ),
        GestureDetector(
          onTap: waiting ? null : _resend,
          child: Text(
            waiting ? 'Resend in ${_left}s' : 'Resend OTP',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: waiting ? Colors.grey : navy,
              decoration: waiting ? null : TextDecoration.underline,
            ),
          ),
        ),
      ],
    );
  }
}