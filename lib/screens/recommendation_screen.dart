import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/crop_card.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';
import 'land_allocation_screen.dart';
import 'select_crops_screen.dart';
import 'why_this_crop_screen.dart';

class RecommendationScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final String userId;
  final http.Client? httpClient;

  const RecommendationScreen({
    super.key,
    required this.languageManager,
    required this.userId,
    this.httpClient,
  });

  @override
  State<RecommendationScreen> createState() => _RecommendationScreenState();
}

class _RecommendationScreenState extends State<RecommendationScreen> {
  bool isLoading = true;
  String? errorMessage;
  Map<String, dynamic>? result;

  @override
  void initState() {
    super.initState();
    fetchRecommendations();
  }

  Future<void> fetchRecommendations() async {
    if (!mounted) return;
    final lang = widget.languageManager;

    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final response = await ApiClient.postJson(
        ApiConfig.uri('/recommend-for-farmer'),
        {'userId': widget.userId.trim()},
        timeout: const Duration(seconds: 75),
        client: widget.httpClient,
      );

      final decoded = ApiClient.tryDecodeJsonMap(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded != null &&
          decoded['success'] == true) {
        if (!mounted) return;

        setState(() {
          result = decoded;
          isLoading = false;
        });
      } else {
        if (!mounted) return;

        final message = (response.statusCode >= 200 &&
                response.statusCode < 300 &&
                decoded == null)
            ? lang.getText(
                'Unexpected server response.',
                'सर्व्हरकडून अनपेक्षित प्रतिसाद मिळाला.',
              )
            : ApiClient.extractErrorMessage(
                response,
                lang,
                fallbackEn: 'Could not generate recommendations.',
                fallbackMr: 'पीक शिफारस तयार करता आली नाही.',
              );

        setState(() {
          errorMessage = message;
          isLoading = false;
        });
      }
    } on TimeoutException {
      if (!mounted) return;

      setState(() {
        errorMessage = lang.getText(
          'Recommendation request timed out. Please check your internet connection and try again.',
          'पीक शिफारशीची वेळ संपली. कृपया इंटरनेट कनेक्शन तपासून पुन्हा प्रयत्न करा.',
        );
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = ApiClient.formatException(
          e,
          lang,
          fallbackEn:
              'Could not connect to server for recommendations. Please try again.',
          fallbackMr:
              'पीक शिफारसीसाठी सर्व्हरशी संपर्क होऊ शकला नाही. कृपया पुन्हा प्रयत्न करा.',
        );
        isLoading = false;
      });
    }
  }

  String _displayValue(dynamic value, LanguageManager lang) {
    if (value == null || value.toString().trim().isEmpty) {
      return lang.getText('Not available', 'उपलब्ध नाही');
    }
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Crop Recommendation', 'पीक शिफारस')),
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
        child: isLoading
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(
                        color: AppColors.primaryMedium,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        lang.getText(
                          'Analyzing soil report and live weather...',
                          'मातीचा अहवाल आणि सध्याच्या हवामानाचे विश्लेषण सुरू आहे...',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : errorMessage != null
                ? _buildError(lang)
                : _buildResults(lang),
      ),
    );
  }

  Widget _buildError(LanguageManager lang) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.danger,
                  size: 52,
                ),
                const SizedBox(height: 14),
                Text(
                  lang.getText(
                    'Recommendation could not be generated',
                    'पीक शिफारस तयार करता आली नाही',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                SelectableText(
                  errorMessage ?? '',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 20),
                AppPrimaryButton(
                  onPressed: fetchRecommendations,
                  icon: Icons.refresh_rounded,
                  label: lang.getText('Try Again', 'पुन्हा प्रयत्न करा'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResults(LanguageManager lang) {
    final farm = result?['farmDetails'] as Map<String, dynamic>? ?? {};
    final soil = result?['soilReport'] as Map<String, dynamic>? ?? {};
    final weather = result?['weather'] as Map<String, dynamic>? ?? {};
    final crops = result?['recommendations'] as List<dynamic>? ?? [];

    final rawLocation = farm['location']?.toString() ?? '';
    final rawSeason = farm['farmingSeason']?.toString() ?? '';
    final rawPrevCrop = farm['previousCrop']?.toString() ?? '';
    final rawDesc = weather['description']?.toString() ?? '';

    return RefreshIndicator(
      onRefresh: fetchRecommendations,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeader(
            title: lang.getText(
              'Top 3 Recommended Crops',
              'शिफारस केलेली टॉप 3 पिके',
            ),
            icon: Icons.workspace_premium_outlined,
          ),
          const SizedBox(height: 12),
          if (crops.isEmpty)
            InfoBanner(
              tone: BannerTone.warning,
              message: lang.getText(
                'No crop recommendations were returned.',
                'पिकांची शिफारस उपलब्ध नाही.',
              ),
            )
          else
            ...crops.asMap().entries.map((entry) {
              final index = entry.key;
              final crop = entry.value;

              if (crop is! Map<String, dynamic>) {
                return const SizedBox.shrink();
              }

              final name = crop['crop']?.toString() ?? 'Unknown';
              final score = crop['probability'] as num?;

              return RecommendedCropCard(
                rank: index + 1,
                cropName: lang.cropName(name),
                probability: score,
                subtitle: lang.getText(
                  'Tap to see why this crop was recommended',
                  'या पिकाची शिफारस का केली ते पाहण्यासाठी टॅप करा',
                ),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => WhyThisCropScreen(
                        languageManager: lang,
                        cropName: name,
                        probability: score,
                        farm: farm,
                        soil: soil,
                        weather: weather,
                      ),
                    ),
                  );
                },
              );
            }),
          InfoBanner(
            tone: BannerTone.warning,
            message: lang.getText(
              'The percentage is the model prediction score, not a guarantee of crop yield or profit.',
              'टक्केवारी हा मॉडेलचा अंदाज स्कोअर आहे; तो उत्पादन किंवा नफ्याची हमी नाही.',
            ),
          ),
          const SizedBox(height: 16),
          AppPrimaryButton(
            icon: Icons.checklist_rounded,
            label: lang.getText(
              'Select Crops (1–3)',
              'पिके निवडा (१–३)',
            ),
            onPressed: crops.isEmpty
                ? null
                : () async {
                    final selectedCrops =
                        await Navigator.push<List<Map<String, dynamic>>>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SelectCropsScreen(
                          languageManager: lang,
                          recommendations:
                              crops.whereType<Map<String, dynamic>>().toList(),
                        ),
                      ),
                    );

                    if (!mounted || selectedCrops == null) return;

                    final totalLand = double.tryParse(
                      farm['landArea']?.toString() ?? '',
                    );

                    if (totalLand == null || totalLand <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            lang.getText(
                              'Valid farm land area is not available. Please check Farm Details.',
                              'शेताचे योग्य क्षेत्र उपलब्ध नाही. कृपया शेताची माहिती तपासा.',
                            ),
                          ),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                      return;
                    }

                    final plan = await Navigator.push<Map<String, dynamic>>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LandAllocationScreen(
                          languageManager: lang,
                          selectedCrops: selectedCrops,
                          totalLand: totalLand,
                          userId: widget.userId,
                        ),
                      ),
                    );

                    if (!mounted || plan == null) return;

                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          lang.getText(
                            'Your ${selectedCrops.length}-crop farm plan is saved under My Farm → Crop Guidance.',
                            'तुमची ${selectedCrops.length} पिकांची योजना माझी शेती → पीक मार्गदर्शन मध्ये सेव्ह झाली आहे.',
                          ),
                        ),
                        backgroundColor: AppColors.success,
                      ),
                    );
                  },
          ),
          const SizedBox(height: 10),
          AppOutlinedButton(
            onPressed: fetchRecommendations,
            icon: Icons.refresh_rounded,
            label: lang.getText(
              'Refresh Recommendations',
              'शिफारस पुन्हा मिळवा',
            ),
          ),
          const SizedBox(height: 20),
          InfoSectionCard(
            title: lang.getText('Farm Details', 'शेताची माहिती'),
            icon: Icons.agriculture_outlined,
            children: [
              DetailRow(
                label: lang.getText('Location', 'ठिकाण'),
                value: rawLocation.isEmpty
                    ? _displayValue(null, lang)
                    : lang.location(rawLocation),
              ),
              DetailRow(
                label: lang.getText('Previous Crop', 'मागील पीक'),
                value: rawPrevCrop.isEmpty
                    ? _displayValue(null, lang)
                    : lang.cropName(rawPrevCrop),
              ),
              DetailRow(
                label: lang.getText('Land Area (acre)', 'जमीन (एकर)'),
                value: _displayValue(farm['landArea'], lang),
              ),
              DetailRow(
                label: lang.getText('Season', 'हंगाम'),
                value: rawSeason.isEmpty
                    ? _displayValue(null, lang)
                    : lang.season(rawSeason),
              ),
            ],
          ),
          InfoSectionCard(
            title: lang.getText(
              'Uploaded Soil Report',
              'अपलोड केलेला माती अहवाल',
            ),
            icon: Icons.science_outlined,
            iconColor: AppColors.earthBrown,
            children: [
              DetailRow(
                label: lang.getText('Nitrogen (N)', 'नत्र (N)'),
                value: _displayValue(soil['N'], lang),
              ),
              DetailRow(
                label: lang.getText('Phosphorus (P)', 'स्फुरद (P)'),
                value: _displayValue(soil['P'], lang),
              ),
              DetailRow(
                label: lang.getText('Potassium (K)', 'पालाश (K)'),
                value: _displayValue(soil['K'], lang),
              ),
              DetailRow(
                label: lang.getText('Soil pH', 'मातीचा सामू (pH)'),
                value: _displayValue(soil['pH'], lang),
              ),
            ],
          ),
          InfoSectionCard(
            title: lang.getText('Live Weather', 'सध्याचे हवामान'),
            icon: Icons.wb_sunny_outlined,
            iconColor: AppColors.skyBlue,
            children: [
              DetailRow(
                label: lang.getText('Temperature (°C)', 'तापमान (°C)'),
                value: _displayValue(weather['temperature'], lang),
              ),
              DetailRow(
                label: lang.getText('Humidity (%)', 'आर्द्रता (%)'),
                value: _displayValue(weather['humidity'], lang),
              ),
              DetailRow(
                label: lang.getText(
                  'Rainfall (mm, last hour)',
                  'पाऊस (मिमी, मागील तासात)',
                ),
                value: _displayValue(weather['rainfall'], lang),
              ),
              DetailRow(
                label: lang.getText('Conditions', 'हवामानाची स्थिती'),
                value: rawDesc.isEmpty
                    ? _displayValue(null, lang)
                    : lang.weatherDescription(rawDesc),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
