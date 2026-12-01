import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const kOtpLength = 6; // default Supabase

class OtpField extends StatelessWidget {
  final int length;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  const OtpField({
    super.key,
    this.length = kOtpLength,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF0B3B7D);
    const fill = Color(0xFFF0F3F8);
    const border = Color(0xFFD3DAE6);

    return GestureDetector(
      onTap: focusNode.requestFocus,
      child: Stack(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([controller, focusNode]),
            builder: (_, __) {
              final text = controller.text;
              final activeIndex =
              text.length < length ? text.length : length - 1;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(length, (i) {
                  final active = focusNode.hasFocus && i == activeIndex;
                  return Container(
                    width: 48,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? navy : border,
                        width: active ? 1.5 : 1,
                      ),
                    ),
                    child: Text(
                      i < text.length ? text[i] : '',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                }),
              );
            },
          ),
          // TextField tersembunyi: urus keyboard, paste, dan autofill OTP
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                keyboardType: TextInputType.number,
                maxLength: length,
                autofillHints: const [AutofillHints.oneTimeCode],
                enableInteractiveSelection: false,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}