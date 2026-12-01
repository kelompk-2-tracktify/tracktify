
import 'package:flutter/material.dart';
import 'package:tracktify/app/theme.dart';

class RecoveryScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? illustration;
  final Widget child;

  const RecoveryScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.illustration,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (illustration != null) ...[
                  illustration!,
                  const SizedBox(height: 32),
                ],
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 32),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RecoveryIllustration extends StatelessWidget {
  final IconData icon;
  final IconData? secondaryIcon;

  const RecoveryIllustration({
    super.key,
    required this.icon,
    this.secondaryIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 150,
      height: 150,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            icon,
            size: 90,
            color: AppColors.navy,
          ),
          if (secondaryIcon != null)
            Positioned(
              bottom: 24,
              right: 24,
              child: Icon(
                secondaryIcon,
                size: 42,
                color: AppColors.navy,
              ),
            ),
        ],
      ),
    );
  }
}
