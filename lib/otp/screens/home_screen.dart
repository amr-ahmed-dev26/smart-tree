
import 'package:flutter/material.dart';

import '../theme.dart';
import 'screen_1_phone.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                "You're in",
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () =>
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute<void>(
                        builder: (_) => const PhoneScreen(),
                      ),
                          (route) => false,
                    ),
                child: const Text(
                  'Back to login',
                  style: TextStyle(
                    color: AppColors.yellow,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
