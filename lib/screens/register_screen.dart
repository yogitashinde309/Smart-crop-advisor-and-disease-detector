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

class RegisterScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final http.Client? httpClient;

  const RegisterScreen({
    super.key,
    required this.languageManager,
    this.httpClient,
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final nameController = TextEditingController();
  final mobileController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  final _formKey = GlobalKey<FormState>();

  bool isLoading = false;
  bool obscurePassword = true;

  @override
  void dispose() {
    nameController.dispose();
    mobileController.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    final lang = widget.languageManager;
    if (isLoading || !_formKey.currentState!.validate()) return;

    setState(() => isLoading = true);

    try {
      final name = nameController.text.trim();
      final mobile = mobileController.text.trim();
      final email = AuthValidators.normalizeEmail(emailController.text);

      final response = await ApiClient.postJson(
        ApiConfig.uri('/register'),
        {
          'name': name,
          'mobile': mobile,
          'email': email,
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
        final userId = (data['userId'] ?? '').toString();
        await AppPreferences.saveSession(
          userId: userId,
          userName: name,
          userEmail: email,
        );
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              lang.getText(
                'Registration successful!',
                'नोंदणी यशस्वी झाली!',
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
              userName: name,
              userEmail: email,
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
                fallbackEn: 'Registration failed. Please try again.',
                fallbackMr: 'नोंदणी अयशस्वी झाली. कृपया पुन्हा प्रयत्न करा.',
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
              fallbackEn:
                  'Could not connect to server. Check backend and connection.',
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
        title: Text(lang.getText('Register', 'नवीन नोंदणी')),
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
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.person_add_alt_1_rounded,
                            color: AppColors.primaryMedium,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                lang.getText(
                                  'Create Farmer Account',
                                  'शेतकरी खाते तयार करा',
                                ),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                lang.getText(
                                  'Enter your details to save your farm records.',
                                  'तुमच्या शेताची माहिती सेव्ह करण्यासाठी तपशील भरा.',
                                ),
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: nameController,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText:
                                    lang.getText('Full Name', 'पूर्ण नाव'),
                                prefixIcon: const Icon(Icons.person_outline),
                              ),
                              validator: (value) =>
                                  AuthValidators.validateName(value, lang),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: mobileController,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: lang.getText(
                                  'Mobile Number',
                                  'मोबाईल नंबर',
                                ),
                                hintText: '9876543210',
                                prefixIcon: const Icon(Icons.phone_outlined),
                              ),
                              validator: (value) =>
                                  AuthValidators.validateMobile(value, lang),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: lang.getText('Email', 'ई-मेल'),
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
                              onFieldSubmitted: isLoading
                                  ? null
                                  : (_) => _createAccount(),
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
                                  AuthValidators.validatePassword(
                                    value,
                                    lang,
                                    isRegistration: true,
                                  ),
                            ),
                            const SizedBox(height: 24),
                            AppPrimaryButton(
                              label: lang.getText(
                                'Create Account',
                                'खाते तयार करा',
                              ),
                              icon: Icons.check_circle_outline,
                              isLoading: isLoading,
                              onPressed: isLoading ? null : _createAccount,
                            ),
                          ],
                        ),
                      ),
                    ),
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
