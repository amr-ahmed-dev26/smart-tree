// GreenSense – Login / Register (Flutter)
// pubspec.yaml:
//   dependencies:
//     google_fonts: ^6.2.1
//
// Optional assets (لو عندك صور حقيقية حطها وفعّل السطور المعلّقة):
//   assets/images/forest_dark.jpg, assets/images/mountains.jpg

import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'root_shell.dart';
import 'services/auth_service.dart';
import 'otp/screens/screen_1_phone.dart';

/// بعد الدخول (Login / Register) → Home (الـ RootShell بالـ Bottom Navigation).
void _goHome(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const RootShell()),
        (route) => false,
  );
}

/// بيعرض رسالة الخطأ (ومبيعرضش حاجة لو المستخدم هو اللي لغى).
void _showError(BuildContext context, Object error) {
  final msg = AuthService.message(error);
  if (msg == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

void _showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// ---------- Design tokens ----------
class GS {
  static const darkBg = Color(0xFF04140F);
  static const darkBg2 = Color(0xFF0A2A1E);
  static const green = Color(0xFF2E8B63);
  static const greenDeep = Color(0xFF1F6B4A);
  static const greenLight = Color(0xFF5FD39A);
  static const lightBg = Color(0xFFF3F7F4);
  static const ink = Color(0xFF10261C);
}

/// ---------- Shared: Logo ----------
class GSLogo extends StatelessWidget {
  final bool dark;
  const GSLogo({super.key, this.dark = true});
  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : GS.ink;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.eco_rounded, size: 56, color: dark ? GS.greenLight : GS.greenDeep),
      const SizedBox(width: 12),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RichText(
          text: TextSpan(
            style: GoogleFonts.poppins(fontSize: 32, fontWeight: FontWeight.w600, color: base),
            children: [
              const TextSpan(text: 'Green'),
              TextSpan(text: 'Sense', style: TextStyle(color: dark ? GS.greenLight : GS.green)),
            ],
          ),
        ),
        Text('Smart Tree Monitoring &\nIrrigation System',
            style: GoogleFonts.poppins(fontSize: 13, height: 1.35, color: base.withOpacity(.85))),
      ]),
    ]);
  }
}

/// ---------- Shared: Text field ----------
class AuthField extends StatefulWidget {
  final String label, hint;
  final IconData icon;
  final bool dark, isPassword;
  final TextInputType? keyboard;
  final TextEditingController? controller;
  final String? Function(String?)? validator;
  const AuthField({
    super.key,
    required this.label,
    required this.hint,
    required this.icon,
    required this.dark,
    this.isPassword = false,
    this.keyboard,
    this.controller,
    this.validator,
  });
  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) {
    final d = widget.dark;
    final text = d ? Colors.white : GS.ink;
    final hint = d ? Colors.white54 : Colors.black38;
    final field = Container(
      decoration: BoxDecoration(
        color: d ? Colors.white.withOpacity(.05) : Colors.white.withOpacity(.85),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: d ? Colors.white24 : Colors.black12),
      ),
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      child: Row(children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: d ? Colors.white.withOpacity(.08) : GS.lightBg,
          child: Icon(widget.icon, size: 20, color: text),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            controller: widget.controller,
            obscureText: widget.isPassword && _hidden,
            keyboardType: widget.keyboard,
            validator: widget.validator,
            style: GoogleFonts.poppins(color: text, fontSize: 14),
            cursorColor: GS.greenLight,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
              floatingLabelBehavior: FloatingLabelBehavior.always,
              labelStyle: GoogleFonts.poppins(color: text, fontSize: 14),
              hintStyle: GoogleFonts.poppins(color: hint, fontSize: 14),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
        ),
        if (widget.isPassword)
          IconButton(
            onPressed: () => setState(() => _hidden = !_hidden),
            icon: Icon(_hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                size: 20, color: d ? Colors.white70 : Colors.black54),
          ),
      ]),
    );
    if (!d) return field;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: field),
    );
  }
}

/// ---------- Shared: buttons ----------
class PrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final bool busy;
  const PrimaryButton(
      {super.key, required this.text, required this.onTap, this.busy = false});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 54,
    child: ElevatedButton(
      onPressed: busy ? null : onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: GS.green,
        disabledBackgroundColor: GS.green.withOpacity(.6),
        foregroundColor: Colors.white,
        elevation: 0,
        shape: const StadiumBorder(),
      ),
      child: busy
          ? const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
          : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(text, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w500)),
        const SizedBox(width: 8),
        const Icon(Icons.arrow_forward_rounded, size: 20),
      ]),
    ),
  );
}

class GoogleButton extends StatelessWidget {
  final bool dark;
  final VoidCallback onTap;
  const GoogleButton({super.key, required this.dark, required this.onTap});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 52,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        backgroundColor: dark ? Colors.black.withOpacity(.35) : Colors.white,
        side: BorderSide(color: dark ? Colors.white30 : GS.green.withOpacity(.4)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        // بدّلها بـ Image.asset('assets/google.png', height: 22) لو عندك اللوجو
        Text('G',
            style: GoogleFonts.poppins(
                fontSize: 22, fontWeight: FontWeight.w700, color: const Color(0xFF4285F4))),
        const SizedBox(width: 12),
        Text('Continue with Google',
            style: GoogleFonts.poppins(color: dark ? Colors.white : GS.ink, fontSize: 15)),
      ]),
    ),
  );
}

class OrDivider extends StatelessWidget {
  final bool dark;
  const OrDivider({super.key, required this.dark});
  @override
  Widget build(BuildContext context) {
    final c = dark ? Colors.white24 : Colors.black12;
    return Row(children: [
      Expanded(child: Divider(color: c)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Text('or', style: TextStyle(color: dark ? Colors.white70 : Colors.black54)),
      ),
      Expanded(child: Divider(color: c)),
    ]);
  }
}

/// ============================================================
/// LOGIN – dark nature + glass form
/// ============================================================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _remember = true;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthService.instance
          .signIn(email: _email.text, password: _pass.text, remember: _remember);
      if (!mounted) return;
      _goHome(context);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AuthService.instance.signInWithGoogle();
      if (!mounted) return;
      _goHome(context);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      _showInfo(context, 'Type your email above first, then tap "Forgot password?".');
      return;
    }
    try {
      await AuthService.instance.sendPasswordReset(email);
      if (mounted) _showInfo(context, 'Password reset link sent to $email');
    } catch (e) {
      if (mounted) _showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GS.darkBg,
      body: Stack(children: [
        // Background: dark gradient (+ صورة الغابة لو موجودة)
        Positioned.fill(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [GS.darkBg2, GS.darkBg, Color(0xFF020B08)],
              ),
              // image: DecorationImage(image: AssetImage('assets/images/forest_dark.jpg'), fit: BoxFit.cover),
            ),
          ),
        ),
        Positioned(
          top: -40,
          right: -60,
          child: Icon(Icons.eco_rounded, size: 260, color: GS.green.withOpacity(.18)),
        ),
        SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 28),
                const GSLogo(dark: true),
                const SizedBox(height: 56),
                Row(children: [
                  const Icon(Icons.eco_rounded, color: GS.greenLight, size: 34),
                  const SizedBox(width: 10),
                  Text('Welcome Back',
                      style: GoogleFonts.poppins(
                          fontSize: 28, fontWeight: FontWeight.w600, color: Colors.white)),
                ]),
                const SizedBox(height: 10),
                Text('Sign in to your account and continue\nmanaging your green spaces.',
                    style: GoogleFonts.poppins(fontSize: 15, height: 1.5, color: Colors.white)),
                const SizedBox(height: 28),
                AuthField(
                  dark: true,
                  label: 'Email Address',
                  hint: 'you@example.com',
                  icon: Icons.mail_outline_rounded,
                  keyboard: TextInputType.emailAddress,
                  controller: _email,
                  validator: (v) =>
                  (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                ),
                const SizedBox(height: 14),
                AuthField(
                  dark: true,
                  label: 'Password',
                  hint: 'Enter your password',
                  icon: Icons.lock_outline_rounded,
                  isPassword: true,
                  controller: _pass,
                  validator: (v) => (v == null || v.length < 6) ? 'At least 6 characters' : null,
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Checkbox(
                    value: _remember,
                    onChanged: (v) => setState(() => _remember = v ?? false),
                    activeColor: GS.green,
                    side: const BorderSide(color: Colors.white54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                  ),
                  Text('Remember me', style: GoogleFonts.poppins(color: Colors.white, fontSize: 13)),
                  const Spacer(),
                  TextButton(
                    onPressed: _forgotPassword,
                    child: Text('Forgot password?',
                        style: GoogleFonts.poppins(color: GS.greenLight, fontSize: 13)),
                  ),
                ]),
                const SizedBox(height: 14),
                PrimaryButton(text: 'Sign In', onTap: _signIn, busy: _busy),
                const SizedBox(height: 22),
                const OrDivider(dark: true),
                const SizedBox(height: 22),
                GoogleButton(dark: true, onTap: _google),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PhoneScreen(),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      backgroundColor: Colors.white.withOpacity(.06),
                      side: const BorderSide(color: Colors.white30),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.phone_iphone_rounded, size: 20),
                    label: Text(
                      'Continue with Phone',
                      style: GoogleFonts.poppins(fontSize: 15),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                Center(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text("Don't have an account?",
                        style: GoogleFonts.poppins(color: Colors.white, fontSize: 13)),
                    TextButton(
                      onPressed: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const RegisterScreen())),
                      child: Text('Register',
                          style: GoogleFonts.poppins(
                              color: GS.greenLight, fontWeight: FontWeight.w500)),
                    ),
                  ]),
                ),
                const SizedBox(height: 24),
                Center(
                  child: Column(children: [
                    const Icon(Icons.eco_rounded, color: GS.greenLight, size: 18),
                    Text('Healthier Trees\nA Greener Tomorrow',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
                const SizedBox(height: 20),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// ============================================================
/// REGISTER – light nature + mountains header
/// ============================================================
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _agree = true;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _pass, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    if (!_agree) {
      _showInfo(context, 'Please accept the Terms of Service and Privacy Policy');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthService.instance.register(
        name: _name.text,
        email: _email.text,
        phone: _phone.text,
        password: _pass.text,
      );
      if (!mounted) return;
      _goHome(context);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AuthService.instance.signInWithGoogle();
      if (!mounted) return;
      _goHome(context);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GS.lightBg,
      body: Stack(children: [
        // Header: sky + mountains + trees
        SizedBox(
          height: 340,
          width: double.infinity,
          child: Stack(fit: StackFit.expand, children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF8EC5EE), Color(0xFFD9ECF7)],
                ),
                // image: DecorationImage(image: AssetImage('assets/images/mountains.jpg'), fit: BoxFit.cover),
              ),
            ),
            CustomPaint(painter: _MountainPainter()),
          ]),
        ),
        SafeArea(
          child: SingleChildScrollView(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: CircleAvatar(
                    backgroundColor: Colors.white,
                    child: IconButton(
                      icon: const Icon(Icons.chevron_left_rounded, color: GS.ink),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ),
              ),
              const GSLogo(dark: false),
              const SizedBox(height: 44),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
                decoration: const BoxDecoration(
                  color: GS.lightBg,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
                ),
                child: Form(
                  key: _form,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.eco_rounded, color: GS.green, size: 30),
                      const SizedBox(width: 8),
                      Text('Create Your Account',
                          style: GoogleFonts.poppins(
                              fontSize: 25, fontWeight: FontWeight.w600, color: GS.ink)),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                        'Join GreenSense and start monitoring\nyour trees and irrigation system.',
                        style: GoogleFonts.poppins(fontSize: 14, height: 1.5, color: GS.ink)),
                    const SizedBox(height: 20),
                    AuthField(
                      dark: false,
                      label: 'Full Name',
                      hint: 'Enter your full name',
                      icon: Icons.person_outline_rounded,
                      controller: _name,
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter your name' : null,
                    ),
                    const SizedBox(height: 12),
                    AuthField(
                      dark: false,
                      label: 'Email Address',
                      hint: 'you@example.com',
                      icon: Icons.mail_outline_rounded,
                      keyboard: TextInputType.emailAddress,
                      controller: _email,
                      validator: (v) =>
                      (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                    ),
                    const SizedBox(height: 12),
                    AuthField(
                      dark: false,
                      label: 'Phone Number',
                      hint: '+20 1 234 56789',
                      icon: Icons.phone_outlined,
                      keyboard: TextInputType.phone,
                      controller: _phone,
                      validator: (v) => (v == null || v.length < 8) ? 'Enter a valid phone' : null,
                    ),
                    const SizedBox(height: 12),
                    AuthField(
                      dark: false,
                      label: 'Password',
                      hint: 'Create a strong password',
                      icon: Icons.lock_outline_rounded,
                      isPassword: true,
                      controller: _pass,
                      validator: (v) => (v == null || v.length < 8) ? 'At least 8 characters' : null,
                    ),
                    const SizedBox(height: 12),
                    AuthField(
                      dark: false,
                      label: 'Confirm Password',
                      hint: 'Re-enter your password',
                      icon: Icons.lock_outline_rounded,
                      isPassword: true,
                      controller: _confirm,
                      validator: (v) => v != _pass.text ? 'Passwords do not match' : null,
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Checkbox(
                        value: _agree,
                        onChanged: (v) => setState(() => _agree = v ?? false),
                        activeColor: GS.greenDeep,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                      ),
                      Expanded(
                        child: Wrap(children: [
                          Text('I agree to the ', style: GoogleFonts.poppins(fontSize: 12)),
                          _link('Terms of Service'),
                          Text(' and ', style: GoogleFonts.poppins(fontSize: 12)),
                          _link('Privacy Policy'),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    PrimaryButton(text: 'Create Account', onTap: _create, busy: _busy),
                    const SizedBox(height: 16),
                    const OrDivider(dark: false),
                    const SizedBox(height: 16),
                    GoogleButton(dark: false, onTap: _google),
                    const SizedBox(height: 16),
                    Center(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('Already have an account? ',
                            style: GoogleFonts.poppins(fontSize: 12.5)),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Text('Login',
                              style: GoogleFonts.poppins(
                                  fontSize: 12.5,
                                  color: GS.greenDeep,
                                  fontWeight: FontWeight.w600)),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _link(String t) => GestureDetector(
    onTap: () => _showLegalDocument(context, t),
    child: Text(t,
        style: GoogleFonts.poppins(
            fontSize: 12, color: GS.greenDeep, decoration: TextDecoration.underline)),
  );

  void _showLegalDocument(BuildContext context, String title) {
    final isPrivacy = title == 'Privacy Policy';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(isPrivacy
              ? 'GreenSense stores the account profile and garden data you add, including trees, zones, sensor readings and irrigation history, in Firebase for your signed-in account. Location is used only after permission to show your position on the map. Do not use this service to control real irrigation equipment until its device integration and safety controls are configured.'
              : 'Use GreenSense only with data and gardens you are authorized to manage. The current irrigation controls can create requests in the connected workspace; verify equipment setup and safety limits before relying on them for real-world watering. You can contact the project owner to request account or data removal.'),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close'))],
      ),
    );
  }
}

/// Simple layered mountains + tree line (استبدلها بصورة حقيقية لو حابب)
class _MountainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    Path ridge(double base, List<double> ys) {
      final p = Path()..moveTo(0, s.height);
      final step = s.width / (ys.length - 1);
      for (var i = 0; i < ys.length; i++) {
        final x = i * step;
        final y = base + ys[i];
        if (i == 0) {
          p.lineTo(0, y);
        } else {
          p.quadraticBezierTo(x - step / 2, y - 18, x, y);
        }
      }
      return p..lineTo(s.width, s.height)..close();
    }

    canvas.drawPath(ridge(s.height * .45, [10, -30, 0, -45, -5, -25]),
        Paint()..color = const Color(0xFF9DB8CF));
    canvas.drawPath(ridge(s.height * .58, [0, -25, 10, -30, 5, -15]),
        Paint()..color = const Color(0xFF6E9A85));
    // trees
    final tree = Paint()..color = const Color(0xFF2F6B45);
    for (double x = 8; x < s.width; x += 22) {
      final h = 26 + (x * 7 % 18);
      final y = s.height * .78 + (x * 3 % 14);
      canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(x + 9, y - h)
            ..lineTo(x + 18, y)
            ..close(),
          tree);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
