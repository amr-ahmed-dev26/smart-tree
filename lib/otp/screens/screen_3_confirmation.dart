
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/mock_data.dart';
import '../../root_shell.dart';
import '../auth_api.dart';
import 'screen_4_verifying.dart';

enum _Stage {
  typing,
  verifying,
  verified,
}

class Screen3Confirmation extends StatefulWidget {
  final String phoneFull;

  const Screen3Confirmation({
    super.key,
    required this.phoneFull,
  });

  @override
  State<Screen3Confirmation> createState() =>
      _Screen3ConfirmationState();
}

class _Screen3ConfirmationState
    extends State<Screen3Confirmation> {
  final TextEditingController _controller =
  TextEditingController();

  final FocusNode _focusNode = FocusNode();

  _Stage _stage = _Stage.typing;
  bool _isResending = false;
  String? _errorMessage;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_stage != _Stage.typing) return;

    final code = _controller.text.trim();

    if (code.length != 6) {
      setState(() {
        _errorMessage = 'اكتب كود التحقق المكون من 6 أرقام';
      });
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _stage = _Stage.verifying;
      _errorMessage = null;
    });

    try {
      final success = await AuthApi.verifyCode(
        widget.phoneFull,
        code,
      );

      if (!mounted) return;

      if (!success) {
        setState(() {
          _stage = _Stage.typing;
          _errorMessage = 'الكود غير صحيح، جرّب تاني';
        });
        return;
      }

      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        setState(() {
          _stage = _Stage.typing;
          _errorMessage =
          'لم يكتمل تسجيل الدخول، حاول مرة تانية';
        });
        return;
      }

      await AppData.instance.bind(user.uid);

      if (!mounted) return;

      setState(() {
        _stage = _Stage.verified;
        _errorMessage = null;
      });

      await Future.delayed(
        const Duration(milliseconds: 1200),
      );

      if (!mounted) return;

      await Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const RootShell(),
        ),
            (route) => false,
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _stage = _Stage.typing;
        _errorMessage =
        'حصلت مشكلة أثناء التحقق، حاول تاني';
      });
    }
  }

  Future<void> _resendCode() async {
    if (_isResending || _stage != _Stage.typing) return;

    setState(() {
      _isResending = true;
      _errorMessage = null;
    });

    try {
      await AuthApi.sendCode(widget.phoneFull);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم إرسال كود جديد'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'فشل إرسال الكود، حاول تاني';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isResending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor:
      Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _stage == _Stage.verifying
              ? null
              : () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: 430,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(
                        alpha: 0.12,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _stage == _Stage.verified
                          ? Icons.check_circle_outline
                          : Icons.sms_outlined,
                      size: 42,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _stage == _Stage.verified
                        ? 'تم التحقق بنجاح'
                        : 'تأكيد رقم الموبايل',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _stage == _Stage.verified
                        ? 'جاري فتح حسابك'
                        : 'اكتب كود التحقق اللي اتبعت على',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      widget.phoneFull,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),

                  if (_stage == _Stage.verifying)
                    const VerifyingOverlay()
                  else if (_stage == _Stage.verified)
                    Icon(
                      Icons.check_circle,
                      color: colors.primary,
                      size: 48,
                    )
                  else ...[
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          maxLength: 6,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontSize: 28,
                            letterSpacing: 12,
                            fontWeight: FontWeight.bold,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: '------',
                            hintStyle: TextStyle(
                              color: colors.outline,
                              letterSpacing: 8,
                            ),
                            filled: true,
                            fillColor: colors.surface,
                            border: OutlineInputBorder(
                              borderRadius:
                              BorderRadius.circular(16),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius:
                              BorderRadius.circular(16),
                              borderSide: BorderSide(
                                color: colors.outline.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius:
                              BorderRadius.circular(16),
                              borderSide: BorderSide(
                                color: colors.primary,
                                width: 2,
                              ),
                            ),
                          ),
                          onChanged: (_) {
                            if (_errorMessage != null) {
                              setState(() {
                                _errorMessage = null;
                              });
                            }
                          },
                          onSubmitted: (_) => _verify(),
                        ),
                      ),
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: _verify,
                          child: const Text(
                            'تأكيد الكود',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      TextButton(
                        onPressed: _isResending
                            ? null
                            : _resendCode,
                        child: _isResending
                            ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                            : const Text('إعادة إرسال الكود'),
                      ),
                    ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
