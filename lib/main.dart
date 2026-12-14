import 'package:flutter/material.dart';
import 'language_manager.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const SmartCropAdvisorApp());
}

class SmartCropAdvisorApp extends StatefulWidget {
  const SmartCropAdvisorApp({super.key});

  @override
  State<SmartCropAdvisorApp> createState() => _SmartCropAdvisorAppState();
}

class _SmartCropAdvisorAppState extends State<SmartCropAdvisorApp> {
  final LanguageManager languageManager = LanguageManager();

  @override
  void initState() {
    super.initState();
    languageManager.loadSavedLanguage();
  }

  @override
  void dispose() {
    languageManager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LanguageScope(
      languageManager: languageManager,
      child: AnimatedBuilder(
        animation: languageManager,
        builder: (context, child) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            title: languageManager.getText(
              'Smart Crop Advisor',
              'स्मार्ट क्रॉप ॲडव्हायझर',
            ),
            theme: AppTheme.lightTheme,
            home: SplashScreen(languageManager: languageManager),
          );
        },
      ),
    );
  }
}
