import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/crop_card.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';

class DiseaseResultScreen extends StatelessWidget {
  final LanguageManager languageManager;
  final Map<String, dynamic> result;
  final Uint8List imageBytes;

  const DiseaseResultScreen({
    super.key,
    required this.languageManager,
    required this.result,
    required this.imageBytes,
  });

  static String? _localizedOptional(
    dynamic englishVal,
    dynamic marathiVal,
    LanguageManager lang,
  ) {
    final en = (englishVal ?? '').toString().trim();
    final mr = (marathiVal ?? '').toString().trim();
    if (en.isEmpty && mr.isEmpty) return null;
    if (lang.isMarathi) {
      return mr.isNotEmpty ? mr : en;
    }
    return en.isNotEmpty ? en : mr;
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    final String predictedClass =
        (result['predictedClass'] ?? 'Unknown').toString();

    final String predictedClassMarathi =
        (result['predictedClassMarathi'] ?? 'माहिती उपलब्ध नाही').toString();

    final String resultType =
        (result['resultType'] ?? 'unknown').toString().toLowerCase();

    final num? confidenceVal = result['confidence'] is num
        ? result['confidence'] as num
        : num.tryParse(result['confidence']?.toString() ?? '');

    final String confidenceText = confidenceVal == null
        ? lang.getText('Not available', 'उपलब्ध नाही')
        : '$confidenceVal%';

    final String guidance =
        (result['guidance'] ?? 'No guidance available.').toString();

    final String guidanceMarathi = (result['guidanceMarathi'] ??
            'मार्गदर्शन उपलब्ध नाही. कृषी तज्ज्ञांचा सल्ला घ्या.')
        .toString();

    final bool isHealthy =
        resultType == 'healthy' || predictedClass.toLowerCase() == 'healthy';

    final bool isInconclusive = resultType == 'inconclusive' ||
        resultType == 'unknown' ||
        predictedClass.toLowerCase() == 'inconclusive' ||
        predictedClass.toLowerCase() == 'unknown';

    final Color statusColor = isInconclusive
        ? AppColors.warning
        : isHealthy
            ? AppColors.success
            : AppColors.danger;

    final Color statusTint = isInconclusive
        ? AppColors.warningTint
        : isHealthy
            ? AppColors.successTint
            : AppColors.dangerTint;

    final IconData statusIcon = isInconclusive
        ? Icons.help_outline_rounded
        : isHealthy
            ? Icons.check_circle_outline_rounded
            : Icons.warning_amber_rounded;

    final String statusLabel = isInconclusive
        ? lang.getText('Needs Verification', 'तपासणी आवश्यक')
        : isHealthy
            ? lang.getText('Healthy Plant', 'निरोगी पीक')
            : lang.getText('Health Issue Detected', 'रोगाची शक्यता आढळली');

    final String? plantName = _localizedOptional(
      result['plantName'],
      result['plantNameMarathi'],
      lang,
    );
    final String? plantPart = _localizedOptional(
      result['plantPart'],
      result['plantPartMarathi'],
      lang,
    );
    final String? observedSymptoms = _localizedOptional(
      result['observedSymptoms'],
      result['observedSymptomsMarathi'],
      lang,
    );
    final String? organicSolutions = _localizedOptional(
      result['organicSolutions'],
      result['organicSolutionsMarathi'],
      lang,
    );
    final String? preventionSteps = _localizedOptional(
      result['preventionSteps'],
      result['preventionStepsMarathi'],
      lang,
    );
    final String? fertilizerGuidance = _localizedOptional(
      result['fertilizerGuidance'],
      result['fertilizerGuidanceMarathi'],
      lang,
    );
    final String? chemicalTreatment = _localizedOptional(
      result['chemicalTreatment'],
      result['chemicalTreatmentMarathi'],
      lang,
    );
    final String? dosageSafetyNote = _localizedOptional(
      result['dosageSafetyNote'],
      result['dosageSafetyNoteMarathi'],
      lang,
    );

    final double progress = confidenceVal == null
        ? 0
        : (confidenceVal.toDouble() / 100).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Disease Result', 'रोग तपासणीचा निकाल')),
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                clipBehavior: Clip.antiAlias,
                child: Container(
                  height: 230,
                  color: AppColors.surfaceMuted,
                  child: Image.memory(
                    imageBytes,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 64,
                          color: AppColors.danger,
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: statusTint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(statusIcon, size: 18, color: statusColor),
                            const SizedBox(width: 6),
                            Text(
                              statusLabel,
                              style: TextStyle(
                                color: statusColor,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        lang.getText(predictedClass, predictedClassMarathi),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            lang.getText(
                              'Prediction Confidence',
                              'अंदाजाची विश्वासपातळी',
                            ),
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Text(
                            confidenceText,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      if (confidenceVal != null) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                            backgroundColor: AppColors.surfaceMuted,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              statusColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (plantName != null ||
                  plantPart != null ||
                  observedSymptoms != null) ...[
                InfoSectionCard(
                  title: lang.getText(
                    'Identified Crop & Plant Part',
                    'ओळखलेले पीक आणि भाग',
                  ),
                  icon: Icons.eco_outlined,
                  iconColor: AppColors.primaryMedium,
                  children: [
                    if (plantName != null)
                      DetailRow(
                        label: lang.getText('Crop / Plant', 'पीक / वनस्पती'),
                        value: plantName,
                      ),
                    if (plantPart != null)
                      DetailRow(
                        label: lang.getText('Plant Part', 'तपासलेला भाग'),
                        value: plantPart,
                      ),
                    if (observedSymptoms != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        lang.getText('Visible Symptoms:', 'दिसणारी लक्षणे:'),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        observedSymptoms,
                        style: const TextStyle(
                          fontSize: 14.5,
                          color: AppColors.textPrimary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
              ],
              InfoSectionCard(
                title: lang.getText('Assessment & Guidance', 'तपासणी व मार्गदर्शन'),
                icon: Icons.medical_services_outlined,
                iconColor: statusColor,
                children: [
                  Text(
                    lang.getText(guidance, guidanceMarathi),
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textPrimary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
              if (organicSolutions != null) ...[
                const SizedBox(height: 14),
                InfoSectionCard(
                  title: lang.getText(
                    'Organic & Biological Solutions',
                    'सेंद्रिय आणि जैविक उपाय',
                  ),
                  icon: Icons.spa_outlined,
                  iconColor: AppColors.success,
                  children: [
                    Text(
                      organicSolutions,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: AppColors.textPrimary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ],
              if (preventionSteps != null) ...[
                const SizedBox(height: 14),
                InfoSectionCard(
                  title: lang.getText(
                    'Prevention & Field Care',
                    'प्रतिबंधात्मक काळजी',
                  ),
                  icon: Icons.shield_outlined,
                  iconColor: AppColors.primaryMedium,
                  children: [
                    Text(
                      preventionSteps,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: AppColors.textPrimary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ],
              if (fertilizerGuidance != null) ...[
                const SizedBox(height: 14),
                InfoSectionCard(
                  title: lang.getText(
                    'Nutrient & Fertilizer Guidance',
                    'पोषकद्रव्ये व खत मार्गदर्शन',
                  ),
                  icon: Icons.science_outlined,
                  iconColor: AppColors.secondary,
                  children: [
                    Text(
                      fertilizerGuidance,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: AppColors.textPrimary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ],
              if (chemicalTreatment != null) ...[
                const SizedBox(height: 14),
                InfoSectionCard(
                  title: lang.getText(
                    'Chemical Control Options',
                    'रासायनिक नियंत्रण पर्याय',
                  ),
                  icon: Icons.medication_outlined,
                  iconColor: AppColors.danger,
                  children: [
                    Text(
                      chemicalTreatment,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: AppColors.textPrimary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ],
              if (dosageSafetyNote != null) ...[
                const SizedBox(height: 14),
                InfoBanner(
                  tone: BannerTone.warning,
                  message: dosageSafetyNote,
                ),
              ],
              const SizedBox(height: 14),
              InfoBanner(
                tone: BannerTone.warning,
                message: lang.getText(
                  'This result is an automated assessment. If symptoms persist, consult an agricultural expert.',
                  'हा स्वयंचलित तपासणीचा निकाल आहे. लक्षणे कायम राहिल्यास कृषी तज्ज्ञांचा सल्ला घ्या.',
                ),
              ),
              const SizedBox(height: 18),
              AppPrimaryButton(
                onPressed: () => Navigator.pop(context),
                icon: Icons.arrow_back_rounded,
                label: lang.getText('Check Another Image', 'दुसरा फोटो तपासा'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
