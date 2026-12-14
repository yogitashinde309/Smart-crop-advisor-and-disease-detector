import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../services/app_preferences.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/crop_card.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';
import 'crop_advisor_screen.dart';
import 'disease_detection_screen.dart';
import 'login_screen.dart';
import 'my_farming_screen.dart';

class HomeScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final String userId;
  final String? userName;
  final String? userEmail;

  const HomeScreen({
    super.key,
    required this.languageManager,
    required this.userId,
    this.userName,
    this.userEmail,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int selectedIndex = 0;

  void onTabTapped(int index) {
    setState(() {
      selectedIndex = index;
    });
  }

  Future<void> logout() async {
    final lang = widget.languageManager;

    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(lang.getText('Logout', 'लॉगआउट')),
          content: Text(
            lang.getText(
              'Are you sure you want to logout?',
              'तुम्हाला खात्री आहे की लॉगआउट करायचे आहे?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(lang.getText('Cancel', 'रद्द करा')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                minimumSize: const Size(96, 42),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(lang.getText('Logout', 'लॉगआउट')),
            ),
          ],
        );
      },
    );

    if (shouldLogout == true) {
      await AppPreferences.clearSession();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => LoginScreen(languageManager: lang),
        ),
        (route) => false,
      );
    }
  }

  Widget _buildHomeContent(LanguageManager lang) {
    final name = widget.userName?.trim() ?? '';
    final greetingTitle = name.isNotEmpty
        ? lang.getText('Welcome, $name', 'स्वागत आहे, $name')
        : lang.getText('Welcome, Farmer', 'शेतकरी आपले स्वागत आहे');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroHeaderCard(
            icon: Icons.agriculture_rounded,
            title: greetingTitle,
            subtitle: lang.getText(
              'Plan the right crop, check leaf health, and manage your daily farm work.',
              'योग्य पिकाची निवड करा, पानांचे आरोग्य तपासा आणि दररोजच्या शेतीची नोंद ठेवा.',
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(
            title: lang.getText('Farming Services', 'शेती सेवा'),
            icon: Icons.grid_view_rounded,
          ),
          const SizedBox(height: 12),
          FeatureCard(
            icon: Icons.psychology_alt_rounded,
            iconColor: AppColors.primaryMedium,
            iconBackground: AppColors.primaryTint,
            title: lang.getText('Crop Advisor', 'पीक सल्लागार'),
            subtitle: lang.getText(
              'Soil report OCR, live weather & AI top-3 crop recommendations.',
              'मातीचा अहवाल, हवामान आणि AI आधारित टॉप 3 पिकांची शिफारस मिळवा.',
            ),
            onTap: () => onTabTapped(1),
          ),
          const SizedBox(height: 12),
          FeatureCard(
            icon: Icons.local_florist_rounded,
            iconColor: AppColors.secondary,
            iconBackground: AppColors.secondaryTint,
            title: lang.getText('Disease Detection', 'रोग ओळख'),
            subtitle: lang.getText(
              'Upload or capture a leaf photo to inspect plant health and guidance.',
              'पानाचा फोटो अपलोड करून पिकाचा रोग आणि उपाय तपासा.',
            ),
            onTap: () => onTabTapped(2),
          ),
          const SizedBox(height: 12),
          FeatureCard(
            icon: Icons.grass_rounded,
            iconColor: AppColors.skyBlue,
            iconBackground: AppColors.skyTint,
            title: lang.getText('My Farming', 'माझी शेती'),
            subtitle: lang.getText(
              'Crop guidance for your selected crops and Daily Farm Diary.',
              'निवडलेल्या पिकांसाठी मार्गदर्शन आणि दैनंदिन शेती डायरी.',
            ),
            onTap: () => onTabTapped(3),
          ),
          const SizedBox(height: 18),
          InfoBanner(
            tone: BannerTone.info,
            icon: Icons.auto_awesome_outlined,
            message: lang.getText(
              'Smart farming with AI technology — switch anytime between English and Marathi from the top bar.',
              'AI तंत्रज्ञानासह स्मार्ट शेती — वरच्या बटणावरून कधीही English किंवा मराठी भाषा निवडा.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileContent(LanguageManager lang) {
    final name = widget.userName?.trim() ?? '';
    final email = widget.userEmail?.trim() ?? '';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  const CircleAvatar(
                    radius: 40,
                    backgroundColor: AppColors.primaryTint,
                    child: Icon(
                      Icons.person_rounded,
                      size: 44,
                      color: AppColors.primaryMedium,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    name.isNotEmpty
                        ? name
                        : lang.getText('Farmer Profile', 'शेतकरी प्रोफाइल'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      email,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          InfoSectionCard(
            title: lang.getText('Account Details', 'खात्याची माहिती'),
            icon: Icons.badge_outlined,
            children: [
              if (name.isNotEmpty)
                DetailRow(
                  label: lang.getText('Name', 'नाव'),
                  value: name,
                ),
              if (email.isNotEmpty)
                DetailRow(
                  label: lang.getText('Email', 'ई-मेल'),
                  value: email,
                ),
              DetailRow(
                label: lang.getText('User ID', 'वापरकर्ता ID'),
                value: widget.userId,
              ),
            ],
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const Icon(
                    Icons.translate_rounded,
                    color: AppColors.primaryMedium,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      lang.getText('App Language', 'ॲपची भाषा'),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  LanguageSwitchButton(languageManager: lang),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          AppPrimaryButton(
            label: lang.getText('Logout', 'लॉगआउट करा'),
            icon: Icons.logout_rounded,
            backgroundColor: AppColors.danger,
            onPressed: logout,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    final titles = [
      lang.getText('Smart Crop Advisor', 'स्मार्ट क्रॉप ॲडव्हायझर'),
      lang.getText('Crop Advisor', 'पीक सल्लागार'),
      lang.getText('Disease Detection', 'रोग ओळख'),
      lang.getText('My Farming', 'माझी शेती'),
      lang.getText('Profile', 'प्रोफाइल'),
    ];

    final pages = [
      _buildHomeContent(lang),
      CropAdvisorScreen(
        languageManager: lang,
        userId: widget.userId,
        showAppBar: false,
      ),
      DiseaseDetectionScreen(
        languageManager: lang,
        showAppBar: false,
      ),
      MyFarmingScreen(languageManager: lang, userId: widget.userId),
      _buildProfileContent(lang),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[selectedIndex]),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: LanguageSwitchButton(
                languageManager: lang,
                onDarkBackground: true,
              ),
            ),
          ),
          IconButton(
            tooltip: lang.getText('Logout', 'लॉगआउट'),
            icon: const Icon(Icons.logout_rounded),
            onPressed: logout,
          ),
        ],
      ),
      body: SafeArea(
        child: IndexedStack(index: selectedIndex, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onTabTapped,
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primaryTint,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home, color: AppColors.primary),
            label: lang.getText('Home', 'होम'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.agriculture_outlined),
            selectedIcon: const Icon(
              Icons.agriculture,
              color: AppColors.primary,
            ),
            label: lang.getText('Advisor', 'पीक सल्ला'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.eco_outlined),
            selectedIcon: const Icon(Icons.eco, color: AppColors.primary),
            label: lang.getText('Disease', 'रोग ओळख'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.grass_outlined),
            selectedIcon: const Icon(Icons.grass, color: AppColors.primary),
            label: lang.getText('My Farm', 'माझी शेती'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person, color: AppColors.primary),
            label: lang.getText('Profile', 'प्रोफाइल'),
          ),
        ],
      ),
    );
  }
}
