import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';
import 'farm_details_screen.dart';

class CropAdvisorScreen extends StatelessWidget {
  final LanguageManager languageManager;
  final String userId;
  final bool showAppBar;

  const CropAdvisorScreen({
    super.key,
    required this.languageManager,
    required this.userId,
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    final steps = [
      (
        '1',
        Icons.landscape_outlined,
        lang.getText('Farm Details', 'शेताची माहिती'),
        lang.getText(
          'Enter district, taluka, land area, water & budget.',
          'जिल्हा, तालुका, जमीन क्षेत्र, पाणी आणि बजेट भरा.',
        ),
      ),
      (
        '2',
        Icons.science_outlined,
        lang.getText('Soil Test Report', 'मातीचा अहवाल'),
        lang.getText(
          'Upload report for OCR extraction and verify N, P, K, pH.',
          'माती अहवाल अपलोड करा आणि N, P, K, pH मूल्ये तपासा.',
        ),
      ),
      (
        '3',
        Icons.cloud_outlined,
        lang.getText('Live Weather & Model Analysis', 'हवामान आणि मॉडेल विश्लेषण'),
        lang.getText(
          'Combines live weather with soil nutrients automatically.',
          'सध्याचे हवामान आणि मातीतील अन्नद्रव्यांचे एकत्रित विश्लेषण.',
        ),
      ),
      (
        '4',
        Icons.eco_outlined,
        lang.getText('Top 3 Crops & Land Plan', 'टॉप 3 पिके आणि जमीन वाटप'),
        lang.getText(
          'Compare top crops, see reasons, and select 1 to 3 crops.',
          'शिफारस केलेली पिके तपासा आणि त्यातील १ ते ३ पिके निवडा.',
        ),
      ),
    ];

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroHeaderCard(
            icon: Icons.agriculture_rounded,
            title: lang.getText(
              'Smart Crop Recommendation',
              'स्मार्ट पीक शिफारस',
            ),
            subtitle: lang.getText(
              'Analyzes your farm, soil report, and live weather to suggest the most suitable crops.',
              'तुमचे शेत, मातीचा अहवाल आणि सध्याचे हवामान तपासून योग्य पिकांची शिफारस मिळवा.',
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(
            title: lang.getText('How It Works', 'प्रक्रिया कशी चालते'),
            icon: Icons.route_rounded,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  for (var i = 0; i < steps.length; i++) ...[
                    _StepTile(
                      number: steps[i].$1,
                      icon: steps[i].$2,
                      title: steps[i].$3,
                      description: steps[i].$4,
                    ),
                    if (i < steps.length - 1) const Divider(height: 22),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          AppPrimaryButton(
            label: lang.getText('Start Crop Analysis', 'पीक विश्लेषण सुरू करा'),
            icon: Icons.arrow_forward_rounded,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => FarmDetailsScreen(
                    languageManager: lang,
                    userId: userId,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    if (!showAppBar) return content;

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Crop Advisor', 'पीक सल्लागार')),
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
      body: SafeArea(child: content),
    );
  }
}

class _StepTile extends StatelessWidget {
  final String number;
  final IconData icon;
  final String title;
  final String description;

  const _StepTile({
    required this.number,
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.primaryTint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            number,
            style: const TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 17, color: AppColors.primaryMedium),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
