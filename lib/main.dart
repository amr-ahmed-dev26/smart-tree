import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/app_theme.dart';
import 'firebase_options.dart';
import 'splash.dart' show SplashScreen;
import 'data/mock_data.dart';

/// بيعرض رسايل AppData.notice (زي "مش مسموح لدورك") في أي شاشة.
final GlobalKey<ScaffoldMessengerState> appMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void _showNotice() {
  final message = AppData.instance.notice.value;
  if (message == null) return;
  appMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
    ));
}

/// الترتيب: Splash → (لو داخل: Home) أو Onboarding 1 → 2 → 3 → Login → Home
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  // مفيش AppData.init هنا: الداتا بتتحمّل بعد تسجيل الدخول (AppData.bind).
  AppData.instance.notice.addListener(_showNotice);
  runApp(const GreenSenseApp());
}

class GreenSenseApp extends StatelessWidget {
  const GreenSenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppData.instance,
      builder: (context, _) {
        final base = AppData.instance.darkMode ? AppTheme.dark : AppTheme.light;
        return MaterialApp(
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: appMessengerKey,
      title: 'GreenSense',
      theme: base.copyWith(
        textTheme: GoogleFonts.poppinsTextTheme(base.textTheme),
      ),
      darkTheme: AppTheme.dark,
      themeMode: AppData.instance.darkMode ? ThemeMode.dark : ThemeMode.light,
      home: const SplashScreen(),
        );
      },
    );
  }
}
