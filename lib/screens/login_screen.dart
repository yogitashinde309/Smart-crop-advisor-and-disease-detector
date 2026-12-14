import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../services/api_client.dart';
import '../services/app_preferences.dart';
import '../services/auth_validators.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/language_switch.dart';
import 'home_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final http.Client? httpClient;

  const LoginScreen({
    super.key,
    required this.languageManager,
    this.httpClient,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool isLoading = false;
  bool obscurePassword = true;

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final lang = widget.languageManager;
    if (isLoading || !_formKey.currentState!.validate()) {
      return;
    }

    setState(() => isLoading = true);

    try {
      final normalizedEmail = AuthValidators.normalizeEmail(
        emailController.text,
      );
      final response = await ApiClient.postJson(
        ApiConfig.uri('/login'),
        {
          'email': normalizedEmail,
          'password': passwordController.text,
        },
        timeout: const Duration(seconds: 15),
        client: widget.httpClient,
      );

      final data = ApiClient.tryDecodeJsonMap(response.body);

      if (!mounted) return;

      if (response.statusCode == 200 &&
          data != null &&
          data['success'] == true) {
        final user = data['user'] is Map
            ? Map<String, dynamic>.from(data['user'] as Map)
            : <String, dynamic>{};
        final String userId = (user['id'] ?? data['userId'] ?? '').toString();
        final String userName = (user['name'] ?? '').toString();
        final String userEmail = AuthValidators.normalizeEmail(
          (user['email'] ?? normalizedEmail).toString(),
        );

        await AppPreferences.saveSession(
          userId: userId,
          userName: userName,
          userEmail: userEmail,
        );
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              lang.getText(
                'Welcome ${userName.isEmpty ? 'Farmer' : userName}! Login successful.',
                'स्वागत आहे ${userName.isEmpty ? 'शेतकरी' : userName}! लॉगिन यशस्वी झाले.',
              ),
            ),
            backgroundColor: AppColors.success,
          ),
        );

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => HomeScreen(
              languageManager: lang,
              userId: userId,
              userName: userName,
              userEmail: userEmail,
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ApiClient.extractErrorMessage(
                response,
                lang,
                fallbackEn: 'Login failed. Please try again.',
                fallbackMr: 'लॉगिन अयशस्वी झाले. कृपया पुन्हा प्रयत्न करा.',
              ),
            ),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.formatException(
              e,
              lang,
              fallbackEn: 'Server connection failed. Please check the backend.',
              fallbackMr: 'सर्व्हरशी कनेक्ट होता आले नाही. कृपया बॅकएंड तपासा.',
            ),
          ),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Login', 'लॉगिन')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: LanguageSwitchButton(
                languageManager: lang,
                onDarkBackground: true,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 24,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: BorderRadius.circular(AppRadius.xl),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.agriculture_rounded,
                            size: 46,
                            color: AppColors.primaryMedium,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          lang.getText(
                            'Welcome Back, Farmer',
                            'शेतकरी आपले स्वागत आहे',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          lang.getText(
                            'Sign in to access crop advice, disease checks & your farm diary.',
                            'पीक सल्ला, रोग ओळख आणि शेती डायरीसाठी लॉगिन करा.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: lang.getText('Email', 'ई-मेल'),
                                hintText: lang.getText(
                                  'farmer@example.com',
                                  'example@email.com',
                                ),
                                prefixIcon: const Icon(Icons.email_outlined),
                              ),
                              validator: (value) =>
                                  AuthValidators.validateEmail(value, lang),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: passwordController,
                              obscureText: obscurePassword,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted:
                                  isLoading ? null : (_) => _login(),
                              decoration: InputDecoration(
                                labelText: lang.getText('Password', 'पासवर्ड'),
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: lang.getText(
                                    obscurePassword
                                        ? 'Show password'
                                        : 'Hide password',
                                    obscurePassword
                                        ? 'पासवर्ड पहा'
                                        : 'पासवर्ड लपवा',
                                  ),
                                  icon: Icon(
                                    obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      obscurePassword = !obscurePassword;
                                    });
                                  },
                                ),
                              ),
                              validator: (value) =>
                                  AuthValidators.validatePassword(value, lang),
                            ),
                            const SizedBox(height: 22),
                            AppPrimaryButton(
                              label: lang.getText('Login', 'लॉगिन करा'),
                              icon: Icons.login_rounded,
                              isLoading: isLoading,
                              onPressed: isLoading ? null : _login,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    children: [
                      Text(
                        lang.getText('New farmer here?', 'नवीन वापरकर्ता?'),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  RegisterScreen(languageManager: lang),
                            ),
                          );
                        },
                        child: Text(
                          lang.getText(
                            'Create New Account',
                            'नवीन खाते तयार करा',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
