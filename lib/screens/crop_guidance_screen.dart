import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/crop_card.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';

class CropGuidanceScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final String userId;
  final http.Client? httpClient;

  const CropGuidanceScreen({
    super.key,
    required this.languageManager,
    required this.userId,
    this.httpClient,
  });

  @override
  State<CropGuidanceScreen> createState() => _CropGuidanceScreenState();
}

class _CropGuidanceScreenState extends State<CropGuidanceScreen> {
  bool isLoading = true;
  String? errorMessage;
  Map<String, dynamic>? plan;
  int selectedCropIndex = 0;

  String t(String english, String marathi) =>
      widget.languageManager.getText(english, marathi);

  @override
  void initState() {
    super.initState();
    fetchCropPlan();
  }

  Future<void> fetchCropPlan() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final client = widget.httpClient ?? http.Client();
      final ownsClient = widget.httpClient == null;
      late final http.Response response;
      try {
        response = await client
            .get(ApiConfig.uri('/crop-plans/${widget.userId}'))
            .timeout(const Duration(seconds: 20));
      } finally {
        if (ownsClient) {
          client.close();
        }
      }

      final decoded = jsonDecode(response.body);

      if (response.statusCode == 200 && decoded['success'] == true) {
        if (!mounted) return;

        setState(() {
          plan = decoded['plan'] as Map<String, dynamic>?;
          selectedCropIndex = 0;
          isLoading = false;
        });
      } else {
        throw Exception('Server returned ${response.statusCode}');
      }
    } catch (_) {
      if (!mounted) return;

      setState(() {
        errorMessage = t(
          'Could not load your crop plan. Check your connection.',
          'तुमची पीक योजना लोड झाली नाही. इंटरनेट आणि सर्व्हर तपासा.',
        );
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Crop Guidance', 'पीक मार्गदर्शन')),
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
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primaryMedium),
              )
            : errorMessage != null
                ? _messageView(errorMessage!, lang, isError: true)
                : plan == null
                    ? _messageView(
                        lang.getText(
                          'No saved crop plan found. Select 1 to 3 crops in Crop Advisor first.',
                          'पीक योजना सेव्ह केलेली नाही. आधी पीक सल्लागारमध्ये १ ते ३ पिके निवडा.',
                        ),
                        lang,
                      )
                    : _buildPlan(lang),
      ),
    );
  }

  Widget _messageView(
    String message,
    LanguageManager lang, {
    bool isError = false,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isError ? Icons.cloud_off_rounded : Icons.eco_outlined,
                  size: 48,
                  color: isError ? AppColors.danger : AppColors.primaryMedium,
                ),
                const SizedBox(height: 14),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                AppPrimaryButton(
                  onPressed: fetchCropPlan,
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

  Widget _buildPlan(LanguageManager lang) {
    final rawAllocations = (plan?['allocations'] as List<dynamic>?) ?? [];
    final allocations = rawAllocations.whereType<Map<String, dynamic>>().toList();

    final int activeIndex =
        allocations.isEmpty ? 0 : selectedCropIndex.clamp(0, allocations.length - 1);

    final activeAllocation =
        allocations.isEmpty ? null : allocations[activeIndex];
    final activeRawCrop = activeAllocation?['crop']?.toString() ?? 'Crop';
    final activeArea = activeAllocation?['landArea']?.toString() ?? '—';

    return RefreshIndicator(
      onRefresh: fetchCropPlan,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          HeroHeaderCard(
            icon: Icons.landscape_rounded,
            title: lang.getText(
              'Total Farm Land: ${plan?['totalLand'] ?? '—'} acre',
              'एकूण शेत जमीन: ${plan?['totalLand'] ?? '—'} एकर',
            ),
            subtitle: lang.getText(
              'Select one of your planned crops below to inspect crop-wise guidance.',
              'खालील निवडलेल्या पिकांपैकी एक पीक निवडून त्याचे सविस्तर मार्गदर्शन पहा.',
            ),
          ),
          const SizedBox(height: 18),
          SectionHeader(
            title: lang.getText('Your Selected Crops', 'तुम्ही निवडलेली पिके'),
            icon: Icons.checklist_rounded,
          ),
          const SizedBox(height: 10),
          if (allocations.isEmpty)
            InfoBanner(
              tone: BannerTone.warning,
              message: lang.getText(
                'No crop details found.',
                'पिकांची माहिती उपलब्ध नाही.',
              ),
            )
          else ...[
            Row(
              children: [
                for (var i = 0; i < allocations.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: _CropSelectorCard(
                      cropName: lang.cropName(
                        allocations[i]['crop']?.toString() ?? 'Crop',
                      ),
                      areaText: lang.getText(
                        '${allocations[i]['landArea'] ?? '—'} acre',
                        '${allocations[i]['landArea'] ?? '—'} एकर',
                      ),
                      selected: i == activeIndex,
                      onTap: () => setState(() => selectedCropIndex = i),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            _buildCropGuidanceDetails(activeRawCrop, activeArea, lang),
          ],
          const SizedBox(height: 12),
          AppOutlinedButton(
            onPressed: fetchCropPlan,
            icon: Icons.refresh_rounded,
            label: lang.getText('Refresh Crop Plan', 'पीक योजना पुन्हा लोड करा'),
          ),
        ],
      ),
    );
  }

  Widget _buildCropGuidanceDetails(
    String rawCrop,
    String area,
    LanguageManager lang,
  ) {
    final localizedCrop = lang.cropName(rawCrop);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoSectionCard(
          title: lang.getText(
            '$localizedCrop — Care Guide ($area acre)',
            '$localizedCrop — पीक काळजी ($area एकर)',
          ),
          icon: Icons.menu_book_rounded,
          children: [
            _guidanceItem(
              Icons.water_drop_outlined,
              lang.getText('Water Management', 'पाणी व्यवस्थापन'),
              lang.getText(
                'Check soil moisture regularly. Irrigate according to $localizedCrop growth stage, soil type, and weather. Avoid waterlogging.',
                'जमिनीतील ओलावा नियमित तपासा. $localizedCrop पिकाची अवस्था, माती आणि हवामानानुसार पाणी द्या. शेतात पाणी साचू देऊ नका.',
              ),
            ),
            _guidanceItem(
              Icons.science_outlined,
              lang.getText('Fertilizer Management', 'खत व्यवस्थापन'),
              lang.getText(
                'Follow your verified soil report and recommended dose for $localizedCrop. Avoid excessive chemical fertilizers.',
                'माती परीक्षण अहवाल आणि $localizedCrop साठी शिफारस केलेल्या प्रमाणानुसार खत वापरा. गरजेपेक्षा जास्त खत देऊ नका.',
              ),
            ),
            _guidanceItem(
              Icons.cleaning_services_outlined,
              lang.getText('Weed Control', 'तण नियंत्रण'),
              lang.getText(
                'Inspect the field regularly and remove weeds early before they compete for nutrients and sunlight.',
                'शेताची नियमित पाहणी करा आणि पिकाशी स्पर्धा करण्यापूर्वी सुरुवातीलाच तण काढा.',
              ),
            ),
            _guidanceItem(
              Icons.bug_report_outlined,
              lang.getText('Pest & Disease Monitoring', 'कीड व रोग निरीक्षण'),
              lang.getText(
                'Check leaves and stems weekly. If symptoms appear, use Disease Detection before choosing a treatment.',
                'पाने आणि खोड आठवड्यातून एकदा तपासा. लक्षणे दिसल्यास उपचार करण्यापूर्वी रोग ओळख विभागाचा वापर करा.',
              ),
            ),
            _guidanceItem(
              Icons.agriculture_outlined,
              lang.getText('Harvesting', 'काढणी'),
              lang.getText(
                'Harvest when $localizedCrop reaches recommended maturity and store produce in dry, clean conditions.',
                '$localizedCrop पीक योग्य परिपक्वतेला आल्यावर काढणी करा आणि स्वच्छ व कोरड्या जागी साठवणूक करा.',
              ),
              isLast: true,
            ),
          ],
        ),
        InfoSectionCard(
          title: lang.getText('Crop Growth Stages', 'पिकाच्या वाढीचे टप्पे'),
          icon: Icons.timeline_rounded,
          iconColor: AppColors.secondary,
          children: [
            Text(
              lang.getText(
                'Stage-wise checklist for $localizedCrop. Exact timing depends on variety and local weather.',
                '$localizedCrop साठी टप्प्यानुसार मार्गदर्शक. अचूक कालावधी वाण आणि स्थानिक हवामानावर अवलंबून असतो.',
              ),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            _growthStage(
              '1',
              lang.getText('Land Preparation', 'जमीन तयार करणे'),
              lang.getText(
                'Prepare tilth, arrange proper drainage, and incorporate organic compost.',
                'जमीन भुसभुशीत करा, पाण्याचा निचरा व्यवस्थित ठेवा आणि सेंद्रिय खत मिसळा.',
              ),
            ),
            _growthStage(
              '2',
              lang.getText('Sowing / Planting', 'पेरणी / लागवड'),
              lang.getText(
                'Use certified seeds and follow recommended spacing and sowing depth.',
                'प्रमाणित बियाणे वापरा आणि शिफारस केलेले अंतर व पेरणीची खोली पाळा.',
              ),
            ),
            _growthStage(
              '3',
              lang.getText('Early Growth', 'सुरुवातीची वाढ'),
              lang.getText(
                'Monitor germination, root establishment, soil moisture, and early weeds.',
                'उगवण क्षमता, मुळांची वाढ, ओलावा आणि सुरुवातीचे तण तपासा.',
              ),
            ),
            _growthStage(
              '4',
              lang.getText('Vegetative Growth', 'शाकीय वाढ'),
              lang.getText(
                'Monitor canopy growth, nutrient balance, weeds, and early pest signs.',
                'पिकाची वाढ, अन्नद्रव्ये, तण आणि किडीची लक्षणे नियमित तपासा.',
              ),
            ),
            _growthStage(
              '5',
              lang.getText('Flowering / Fruiting', 'फुलोरा / फळधारणा'),
              lang.getText(
                'Maintain steady moisture and closely monitor flowers/pods for pests or disease.',
                'फुलोरा आणि फळधारणेच्या काळात ओलावा टिकवा आणि कीड-रोगांची तपासणी करा.',
              ),
            ),
            _growthStage(
              '6',
              lang.getText('Maturity and Harvest', 'परिपक्वता आणि काढणी'),
              lang.getText(
                'Check crop maturity indicators and harvest at the recommended stage.',
                'पिकाची परिपक्वता तपासा आणि योग्य टप्प्यावर काढणी करा.',
              ),
              isLast: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _guidanceItem(
    IconData icon,
    String title,
    String details, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: AppColors.primaryTint,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: AppColors.primaryMedium),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  details,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _growthStage(
    String number,
    String title,
    String details, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: AppColors.secondaryTint,
            child: Text(
              number,
              style: const TextStyle(
                color: AppColors.secondary,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  details,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CropSelectorCard extends StatelessWidget {
  final String cropName;
  final String areaText;
  final bool selected;
  final VoidCallback onTap;

  const _CropSelectorCard({
    required this.cropName,
    required this.areaText,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: selected ? AppColors.primaryTint : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(
          color: selected ? AppColors.primaryMedium : AppColors.border,
          width: selected ? 1.8 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    selected ? Icons.check_circle_rounded : Icons.eco_outlined,
                    size: 18,
                    color: selected
                        ? AppColors.primaryMedium
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      areaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                cropName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.primary : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
