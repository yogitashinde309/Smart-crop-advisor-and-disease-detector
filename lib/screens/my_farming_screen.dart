import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/feature_card.dart';
import 'crop_guidance_screen.dart';
import 'daily_farming_guide_screen.dart';

class MyFarmingScreen extends StatelessWidget {
  final LanguageManager languageManager;
  final String userId;

  const MyFarmingScreen({
    super.key,
    required this.languageManager,
    required this.userId,
  });

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroHeaderCard(
            icon: Icons.grass_rounded,
            title: lang.getText('My Farm', 'माझी शेती'),
            subtitle: lang.getText(
              'Access crop-wise farming guidance and maintain your daily farm diary.',
              'निवडलेल्या पिकांसाठी मार्गदर्शन पहा आणि दररोजच्या शेतीकामाची डायरी ठेवा.',
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(
            title: lang.getText('Farm Management', 'शेत व्यवस्थापन'),
            icon: Icons.agriculture_outlined,
          ),
          const SizedBox(height: 12),
          FeatureCard(
            icon: Icons.menu_book_rounded,
            iconColor: AppColors.primaryMedium,
            iconBackground: AppColors.primaryTint,
            title: lang.getText('Crop Guidance', 'पीक मार्गदर्शन'),
            subtitle: lang.getText(
              'Select from your two saved crops and view stage-wise farming guidance.',
              'तुम्ही निवडलेल्या दोन पिकांपैकी पीक निवडून टप्प्याटप्प्याने मार्गदर्शन पहा.',
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => CropGuidanceScreen(
                    languageManager: lang,
                    userId: userId,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          FeatureCard(
            icon: Icons.edit_calendar_rounded,
            iconColor: AppColors.secondary,
            iconBackground: AppColors.secondaryTint,
            title: lang.getText('Daily Farm Diary', 'दैनंदिन शेती डायरी'),
            subtitle: lang.getText(
              'Record daily farm activities, track crop age, and open the AI chat assistant.',
              'दररोजच्या शेतीकामाची नोंद करा, पिकाचे वय पहा आणि AI चॅट सहाय्यक वापरा.',
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => DailyFarmDiaryScreen(
                    languageManager: lang,
                    userId: userId,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          InfoBanner(
            tone: BannerTone.info,
            icon: Icons.tips_and_updates_outlined,
            message: lang.getText(
              'Tip: Save your crop plan (1–3 crops) in Crop Advisor first so your selected crops appear in Crop Guidance.',
              'टीप: पीक मार्गदर्शनामध्ये तुमची निवडलेली पिके दिसण्यासाठी आधी पीक सल्लागारमधून पीक योजना सेव्ह करा.',
            ),
          ),
        ],
      ),
    );
  }
}
