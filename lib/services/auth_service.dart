import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../data/mock_data.dart';

/// كل عمليات الدخول/الخروج. بعد أي دخول ناجح بنربط AppData بـ uid
/// بتاع المستخدم، فكل واحد يشوف بياناته هو بس.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  User? get currentUser => _auth.currentUser;

  Future<void> _setPersistence(bool remember) async {
    if (!kIsWeb) return; // الموبايل بيفتكر الجلسة لوحده
    await _auth.setPersistence(
        remember ? Persistence.LOCAL : Persistence.SESSION);
  }

  Future<void> signIn({
    required String email,
    required String password,
    bool remember = true,
  }) async {
    await _setPersistence(remember);
    final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(), password: password);
    await AppData.instance.bind(cred.user!.uid);
  }

  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    await _setPersistence(true);
    final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(), password: password);
    final user = cred.user!;
    await user.updateDisplayName(name.trim());
    await _saveProfile(user, name: name.trim(), phone: phone.trim());
    await AppData.instance.bind(user.uid);
  }

  /// الويب: popup. الموبايل: متصفح داخلي من Firebase (من غير باكيج زيادة).
  Future<void> signInWithGoogle() async {
    await _setPersistence(true);
    final provider = GoogleAuthProvider();
    final cred = kIsWeb
        ? await _auth.signInWithPopup(provider)
        : await _auth.signInWithProvider(provider);
    final user = cred.user!;
    if (cred.additionalUserInfo?.isNewUser ?? false) {
      await _saveProfile(user, name: user.displayName ?? '');
    }
    await AppData.instance.bind(user.uid);
  }

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  Future<void> signOut() async {
    await AppData.instance.unbind(); // الأول نقفل الـ listeners
    await _auth.signOut();
  }

  /// الاسم والتليفون بيتحفظوا في ملف الموظف (users/{uid}) أول ما AppData.bind
  /// تعمله، ومعاهم الدور (technician). الكتابة نفسها في AppData عشان الـ Rules
  /// بتسمح بإنشاء الملف بشكل واحد بس.
  Future<void> _saveProfile(User user,
      {required String name, String phone = ''}) async {
    AppData.instance.setPendingProfile(name: name, phone: phone);
  }

  /// رسالة مفهومة للمستخدم. بترجع null لو هو اللي لغى (مفيش داعي نعرض خطأ).
  static String? message(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'popup-closed-by-user':
        case 'cancelled-popup-request':
        case 'web-context-canceled':
          return null;
        case 'invalid-email':
          return 'The email address is not valid.';
        case 'user-disabled':
          return 'This account has been disabled.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Incorrect email or password.';
        case 'email-already-in-use':
          return 'An account already exists with this email.';
        case 'weak-password':
          return 'Password is too weak. Use at least 6 characters.';
        case 'too-many-requests':
          return 'Too many attempts. Please try again later.';
        case 'network-request-failed':
          return 'No internet connection.';
        case 'operation-not-allowed':
          return 'This sign-in method is not enabled in Firebase.';
        case 'popup-blocked':
          return 'The browser blocked the sign-in popup. Allow popups and retry.';
      }
      return error.message ?? 'Authentication failed (${error.code}).';
    }
    return 'Something went wrong. Please try again.';
  }
}