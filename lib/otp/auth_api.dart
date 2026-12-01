import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class AuthApi {
  AuthApi._();

  static final FirebaseAuth _auth = FirebaseAuth.instance;

  static String? _verificationId;
  static ConfirmationResult? _webConfirmation;
  static bool _autoVerified = false;

  static Future<void> sendCode(String phone) async {
    _verificationId = null;
    _webConfirmation = null;
    _autoVerified = false;

    if (kIsWeb) {
      _webConfirmation = await _auth.signInWithPhoneNumber(phone);
      return;
    }

    final completer = Completer<void>();

    await _auth.verifyPhoneNumber(
      phoneNumber: phone,
      timeout: const Duration(seconds: 60),
      verificationCompleted: (PhoneAuthCredential credential) async {
        try {
          await _auth.signInWithCredential(credential);
          _autoVerified = true;

          if (!completer.isCompleted) {
            completer.complete();
          }
        } catch (e) {
          if (!completer.isCompleted) {
            completer.completeError(e);
          }
        }
      },
      verificationFailed: (FirebaseAuthException e) {
        if (!completer.isCompleted) {
          completer.completeError(e);
        }
      },
      codeSent: (String verificationId, int? resendToken) {
        _verificationId = verificationId;

        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      codeAutoRetrievalTimeout: (String verificationId) {
        _verificationId = verificationId;
      },
    );

    await completer.future;
  }

  static Future<bool> verifyCode(String phone, String code) async {
    if (_autoVerified) return true;

    if (kIsWeb) {
      final confirmation = _webConfirmation;

      if (confirmation == null) {
        throw StateError('Send the verification code first.');
      }

      await confirmation.confirm(code);
      return true;
    }

    final id = _verificationId;

    if (id == null) {
      throw StateError('Verification ID is missing. Send the code again.');
    }

    final credential = PhoneAuthProvider.credential(
      verificationId: id,
      smsCode: code,
    );

    await _auth.signInWithCredential(credential);
    return true;
  }
}