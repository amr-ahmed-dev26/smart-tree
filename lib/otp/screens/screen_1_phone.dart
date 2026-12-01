
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../auth_api.dart';
import '../country.dart';
import '../theme.dart';
import 'screen_2_sending.dart';
import 'screen_3_confirmation.dart';

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({super.key});

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  Country _country = kCountries.first;
  bool _sending = false;

  bool get _isValid => _country.isValid(_controller.text);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onPhoneChanged);
  }

  void _onPhoneChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onPhoneChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pickCountry() async {
    _focusNode.unfocus();

    final Country? picked = await showModalBottomSheet<Country>(
      context: context,
      backgroundColor: AppColors.field,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final country in kCountries)
                ListTile(
                  title: Text(
                    country.name,
                    style: const TextStyle(color: Colors.white),
                  ),
                  trailing: Text(
                    country.dial,
                    style: const TextStyle(color: AppColors.grey),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext, country);
                  },
                ),
            ],
          ),
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _country = picked;
        _controller.clear();
      });
    }
  }

  Future<void> _submit() async {
    if (!_isValid || _sending) return;

    _focusNode.unfocus();

    setState(() {
      _sending = true;
    });

    // صيغة الرقم الدولية، مثل +201xxxxxxxxx
    final String full = '${_country.dial}${_controller.text}';

    try {
      await AuthApi.sendCode(full);

      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Screen3Confirmation(
            phoneFull: full,
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      debugPrint('Firebase Auth error code: ${e.code}');
      debugPrint('Firebase Auth error message: ${e.message}');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Firebase error: ${e.code}\n'
                '${e.message ?? "Unknown error"}',
          ),
          duration: const Duration(seconds: 8),
        ),
      );
    } catch (e, stackTrace) {
      debugPrint('Phone verification error: $e');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unexpected error: $e'),
          duration: const Duration(seconds: 8),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101512),
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "What's your\nphone number?",
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    "We'll text you a 6-digit code to verify it's you.",
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.grey,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Row(
                    children: [
                      _CountryButton(
                        country: _country,
                        onTap: _pickCountry,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(
                              _country.digits,
                            ),
                          ],
                          cursorColor: AppColors.yellow,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                          ),
                          decoration: InputDecoration(
                            hintText: _country.hint,
                            hintStyle: const TextStyle(
                              color: AppColors.grey,
                            ),
                            filled: true,
                            fillColor: AppColors.field,
                            contentPadding:
                            const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 18,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: const BorderSide(
                                color: AppColors.fieldBorder,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: const BorderSide(
                                color: AppColors.yellow,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Standard message and data rates may apply.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.grey,
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    height: 58,
                    child: FilledButton(
                      onPressed: _isValid && !_sending ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.yellow,
                        foregroundColor: Colors.black,
                        disabledBackgroundColor: AppColors.fieldBorder,
                        disabledForegroundColor: AppColors.grey,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(
                        _sending ? 'Sending code...' : 'Continue',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_sending) const SendingOverlay(),
        ],
      ),
    );
  }
}

class _CountryButton extends StatelessWidget {
  const _CountryButton({
    required this.country,
    required this.onTap,
  });

  final Country country;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.field,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 100,
          height: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.fieldBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  '${country.code} ${country.dial}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: AppColors.grey,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
