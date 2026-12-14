import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/crop_card.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';

class WhyThisCropScreen extends StatelessWidget {
  final LanguageManager languageManager;
  final String cropName;
  final dynamic probability;
  final Map<String, dynamic> farm;
  final Map<String, dynamic> soil;
  final Map<String, dynamic> weather;

  const WhyThisCropScreen({
    super.key,
    required this.languageManager,
    required this.cropName,
    required this.probability,
    required this.farm,
    required this.soil,
    required this.weather,
  });

  String _val(dynamic value, LanguageManager lang) {
    if (value == null || value.toString().trim().isEmpty) {
      return lang.getText('Not available', 'उपलब्ध नाही');
    }
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);
    final localizedCrop = lang.cropName(cropName);
    final scoreText = probability == null
        ? lang.getText('Not available', 'उपलब्ध नाही')
        : '$probability%';

    final rawDesc = weather['description']?.toString() ?? '';
    final rawLocation = farm['location']?.toString() ?? '';
    final rawPrevCrop = farm['previousCrop']?.toString() ?? '';
    final rawSeason = farm['farmingSeason']?.toString() ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Why This Crop?', 'हे पीक का?')),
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
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            HeroHeaderCard(
              icon: Icons.eco_rounded,
              title: localizedCrop,
              subtitle: lang.getText(
                'Model prediction score: $scoreText',
                'मॉडेलचा अंदाज स्कोअर: $scoreText',
              ),
            ),
            const SizedBox(height: 16),
            InfoSectionCard(
              title: lang.getText('1. Soil Suitability', '१. मातीची उपयुक्तता'),
              icon: Icons.grass_outlined,
              iconColor: AppColors.earthBrown,
              children: [
                DetailRow(
                  label: lang.getText('Nitrogen (N)', 'नत्र / नायट्रोजन (N)'),
                  value: _val(soil['N'], lang),
                ),
                DetailRow(
                  label: lang.getText('Phosphorus (P)', 'स्फुरद / फॉस्फरस (P)'),
                  value: _val(soil['P'], lang),
                ),
                DetailRow(
                  label: lang.getText('Potassium (K)', 'पालाश / पोटॅशियम (K)'),
                  value: _val(soil['K'], lang),
                ),
                DetailRow(
                  label: lang.getText('Soil pH', 'मातीचा सामू (pH)'),
                  value: _val(soil['pH'], lang),
                ),
                const SizedBox(height: 10),
                Text(
                  lang.getText(
                    'These soil values are used as inputs for crop recommendation. Crop-specific suitability requires verified crop requirements.',
                    'मातीतील ही मूल्ये पीक शिफारसीसाठी वापरली जातात. विशिष्ट पिकाची उपयुक्तता ठरवण्यासाठी त्या पिकाच्या गरजांची पडताळणी आवश्यक आहे.',
                  ),
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            InfoSectionCard(
              title: lang.getText(
                '2. Weather Suitability',
                '२. हवामानाची उपयुक्तता',
              ),
              icon: Icons.cloud_outlined,
              iconColor: AppColors.skyBlue,
              children: [
                DetailRow(
                  label: lang.getText('Temperature (°C)', 'तापमान (°C)'),
                  value: _val(weather['temperature'], lang),
                ),
                DetailRow(
                  label: lang.getText('Humidity (%)', 'आर्द्रता (%)'),
                  value: _val(weather['humidity'], lang),
                ),
                DetailRow(
                  label: lang.getText(
                    'Rainfall (mm, last hour)',
                    'पाऊस (मिमी, मागील तास)',
                  ),
                  value: _val(weather['rainfall'], lang),
                ),
                DetailRow(
                  label: lang.getText('Conditions', 'हवामानाची स्थिती'),
                  value: rawDesc.isEmpty
                      ? _val(null, lang)
                      : lang.weatherDescription(rawDesc),
                ),
                const SizedBox(height: 10),
                Text(
                  lang.getText(
                    'Weather information helps evaluate growing conditions. Long-term suitability may also depend on seasonal rainfall and local climate.',
                    'हवामानाची माहिती पिकासाठी परिस्थिती समजण्यास मदत करते. दीर्घकालीन उपयुक्ततेसाठी हंगामी पाऊस आणि स्थानिक हवामानाचाही विचार आवश्यक असतो.',
                  ),
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            InfoSectionCard(
              title: lang.getText(
                '3. Why the AI Recommended This Crop',
                '३. AI ने या पिकाची शिफारस का केली?',
              ),
              icon: Icons.psychology_outlined,
              iconColor: AppColors.primaryMedium,
              children: [
                Text(
                  lang.getText(
                    'The Random Forest model evaluates your soil nutrients and live weather features together. This crop appeared in the top predictions with the score shown above.',
                    'मॉडेल तुमची मातीतील पोषक मूल्ये आणि सध्याचे हवामान एकत्रितपणे तपासते. वरील अंदाज स्कोअरसह हे पीक सर्वोत्तम शिफारसींमध्ये आले आहे.',
                  ),
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                DetailRow(
                  label: lang.getText('Location', 'शेताचे ठिकाण'),
                  value: rawLocation.isEmpty
                      ? _val(null, lang)
                      : lang.location(rawLocation),
                ),
                DetailRow(
                  label: lang.getText('Previous Crop', 'मागील पीक'),
                  value: rawPrevCrop.isEmpty
                      ? _val(null, lang)
                      : lang.cropName(rawPrevCrop),
                ),
                DetailRow(
                  label: lang.getText('Season', 'हंगाम'),
                  value: rawSeason.isEmpty
                      ? _val(null, lang)
                      : lang.season(rawSeason),
                ),
              ],
            ),
            InfoBanner(
              tone: BannerTone.warning,
              message: lang.getText(
                'Note: These details explain the available inputs and model result. They do not guarantee crop yield or profit.',
                'टीप: ही माहिती उपलब्ध इनपुट आणि मॉडेलचा निकाल समजावते. ती उत्पादन किंवा नफ्याची हमी देत नाही.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
