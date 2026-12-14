import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../services/api_client.dart';
import '../services/app_preferences.dart';
import '../theme/app_theme.dart';
import 'home_screen.dart';
import 'login_screen.dart';

class SplashScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final http.Client? httpClient;

  const SplashScreen({
    super.key,
    required this.languageManager,
    this.httpClient,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _bootstrapAndNavigate();
  }

  Future<UserSession?> _resolveActiveSession() async {
    final saved = await AppPreferences.loadSession();
    if (saved == null) return null;

    try {
      final response = await ApiClient.get(
        ApiConfig.uri('/auth/session/${Uri.encodeComponent(saved.userId)}'),
        timeout: const Duration(seconds: 5),
        maxRetries: 1,
        initialBackoff: const Duration(milliseconds: 200),
        client: widget.httpClient,
      );

      if (response.statusCode == 401 || response.statusCode == 404) {
        await AppPreferences.clearSession();
        return null;
      }

      if (response.statusCode == 200) {
        final decoded = ApiClient.tryDecodeJsonMap(response.body);
        if (decoded != null && decoded['success'] == true) {
          final user = decoded['user'] is Map
              ? Map<String, dynamic>.from(decoded['user'] as Map)
              : null;
          if (user != null) {
            final refreshed = UserSession(
              userId: (user['id'] ?? saved.userId).toString(),
              userName: (user['name'] ?? saved.userName).toString(),
              userEmail: (user['email'] ?? saved.userEmail).toString(),
            );
            await AppPreferences.saveSession(
              userId: refreshed.userId,
              userName: refreshed.userName,
              userEmail: refreshed.userEmail,
            );
            return refreshed;
          }
        }
      }
    } catch (_) {
      // Preserve saved session on temporary network errors, timeouts, or 5xx outages.
    }

    return saved;
  }

  Future<void> _bootstrapAndNavigate() async {
    final results = await Future.wait([
      Future<void>.delayed(const Duration(seconds: 3)),
      widget.languageManager.loadSavedLanguage(),
      _resolveActiveSession(),
    ]);

    if (!mounted) return;

    final session = results[2] as UserSession?;
    final Widget destination = session != null
        ? HomeScreen(
            languageManager: widget.languageManager,
            userId: session.userId,
            userName: session.userName,
            userEmail: session.userEmail,
          )
        : LoginScreen(
            languageManager: widget.languageManager,
          );

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => destination,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.languageManager;

    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.primary,
              AppColors.primaryMedium,
              Color(0xFF388E3C),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              children: [
                const Spacer(flex: 2),
                Container(
                  width: 128,
                  height: 128,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.eco_rounded,
                      size: 72,
                      color: AppColors.primaryMedium,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  lang.getText('Smart Crop Advisor', 'स्मार्ट क्रॉप ॲडव्हायझर'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  lang.getText(
                    'And Disease Detector',
                    'आणि पीक रोग ओळख प्रणाली',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.92),
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Text(
                    lang.getText(
                      'AI Companion for Smart Farming',
                      'स्मार्ट शेतीसाठी तुमचा AI सोबती',
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Spacer(flex: 2),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.6,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  lang.getText('Loading...', 'सुरू होत आहे...'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13,
                  ),
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
