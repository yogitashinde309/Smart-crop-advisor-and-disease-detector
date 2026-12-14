import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';

class LandAllocationScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final List<Map<String, dynamic>> selectedCrops;
  final double totalLand;
  final String userId;

  const LandAllocationScreen({
    super.key,
    required this.languageManager,
    required this.selectedCrops,
    required this.totalLand,
    required this.userId,
  });

  @override
  State<LandAllocationScreen> createState() => _LandAllocationScreenState();
}

class _LandAllocationScreenState extends State<LandAllocationScreen> {
  final TextEditingController firstLandController = TextEditingController();
  final TextEditingController secondLandController = TextEditingController();

  bool isSaving = false;

  String t(String english, String marathi) {
    return widget.languageManager.getText(english, marathi);
  }

  String rawCropName(Map<String, dynamic> crop) {
    return (crop['crop'] ?? crop['crop_name'] ?? crop['name'] ?? 'Crop')
        .toString();
  }

  double get _allocatedSum {
    final a = double.tryParse(firstLandController.text.trim()) ?? 0;
    final b = double.tryParse(secondLandController.text.trim()) ?? 0;
    return a + b;
  }

  @override
  void initState() {
    super.initState();
    firstLandController.addListener(_onChanged);
    secondLandController.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    firstLandController.removeListener(_onChanged);
    secondLandController.removeListener(_onChanged);
    firstLandController.dispose();
    secondLandController.dispose();
    super.dispose();
  }

  Future<void> saveCropPlan() async {
    if (widget.userId.trim().isEmpty) {
      showMessage(
        t(
          'User ID is missing. Please log in again.',
          'User ID मिळाला नाही. कृपया पुन्हा लॉगिन करा.',
        ),
        isError: true,
      );
      return;
    }

    if (widget.selectedCrops.length != 2) {
      showMessage(
        t('Please select exactly two crops.', 'कृपया नेमकी दोन पिके निवडा.'),
        isError: true,
      );
      return;
    }

    final firstLand = double.tryParse(firstLandController.text.trim());
    final secondLand = double.tryParse(secondLandController.text.trim());

    if (firstLand == null ||
        secondLand == null ||
        firstLand <= 0 ||
        secondLand <= 0) {
      showMessage(
        t(
          'Enter valid land areas greater than 0 for both crops.',
          'दोन्ही पिकांसाठी 0 पेक्षा जास्त जमिनीचे योग्य क्षेत्र भरा.',
        ),
        isError: true,
      );
      return;
    }

    if (firstLand + secondLand > widget.totalLand) {
      showMessage(
        t(
          'Allocated land exceeds total available land.',
          'वाटप केलेली जमीन उपलब्ध एकूण जमिनीपेक्षा जास्त आहे.',
        ),
        isError: true,
      );
      return;
    }

    final allocations = [
      {'crop': rawCropName(widget.selectedCrops[0]), 'landArea': firstLand},
      {'crop': rawCropName(widget.selectedCrops[1]), 'landArea': secondLand},
    ];

    final plan = <String, dynamic>{
      'selectedCrops': widget.selectedCrops,
      'totalLand': widget.totalLand,
      'allocations': allocations,
    };

    setState(() => isSaving = true);

    try {
      final response = await http
          .post(
            ApiConfig.uri('/crop-plans'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'userId': widget.userId, ...plan}),
          )
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t(
                'Selected crops saved successfully!',
                'निवडलेली पिके यशस्वीपणे सेव्ह झाली!',
              ),
            ),
            backgroundColor: AppColors.success,
          ),
        );

        Navigator.pop(context, plan);
      } else {
        showMessage(
          t(
            'Save failed (${response.statusCode}). Please check your inputs.',
            'सेव्ह करता आले नाही (${response.statusCode}). कृपया माहिती तपासा.',
          ),
          isError: true,
        );
      }
    } catch (_) {
      if (!mounted) return;

      showMessage(
        t(
          'Could not connect to backend. Check URL and server.',
          'बॅकएंडशी कनेक्ट होता आले नाही. URL आणि सर्व्हर तपासा.',
        ),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => isSaving = false);
      }
    }
  }

  void showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.danger : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    if (widget.selectedCrops.length != 2) {
      return Scaffold(
        appBar: AppBar(title: Text(lang.getText('Land Allocation', 'जमीन वाटप'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: InfoBanner(
              tone: BannerTone.warning,
              message: lang.getText(
                'Exactly two crops are required.',
                'नेमकी दोन पिके आवश्यक आहेत.',
              ),
            ),
          ),
        ),
      );
    }

    final firstRaw = rawCropName(widget.selectedCrops[0]);
    final secondRaw = rawCropName(widget.selectedCrops[1]);
    final remaining = widget.totalLand - _allocatedSum;
    final overAllocated = remaining < 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Farm-Wise Crop Plan', 'पीकनिहाय जमीन वाटप')),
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
              HeroHeaderCard(
                icon: Icons.pie_chart_outline_rounded,
                title: lang.getText(
                  'Total Land: ${widget.totalLand} acre',
                  'एकूण जमीन: ${widget.totalLand} एकर',
                ),
                subtitle: overAllocated
                    ? lang.getText(
                        'Allocated land exceeds total land by ${(-remaining).toStringAsFixed(2)} acre.',
                        'वाटप केलेली जमीन ${(-remaining).toStringAsFixed(2)} एकर ने जास्त आहे.',
                      )
                    : lang.getText(
                        'Remaining unallocated: ${remaining.toStringAsFixed(2)} acre',
                        'शिल्लक जमीन: ${remaining.toStringAsFixed(2)} एकर',
                      ),
              ),
              const SizedBox(height: 16),
              _CropAllocationCard(
                index: 1,
                cropName: lang.cropName(firstRaw),
                controller: firstLandController,
                label: lang.getText('Land area (acre)', 'जमिनीचे क्षेत्र (एकर)'),
                hint: lang.getText('Enter land area', 'जमिनीचे क्षेत्र भरा'),
              ),
              const SizedBox(height: 12),
              _CropAllocationCard(
                index: 2,
                cropName: lang.cropName(secondRaw),
                controller: secondLandController,
                label: lang.getText('Land area (acre)', 'जमिनीचे क्षेत्र (एकर)'),
                hint: lang.getText('Enter land area', 'जमिनीचे क्षेत्र भरा'),
              ),
              const SizedBox(height: 14),
              InfoBanner(
                tone: overAllocated ? BannerTone.error : BannerTone.info,
                message: overAllocated
                    ? lang.getText(
                        'Total allocated area cannot exceed ${widget.totalLand} acre.',
                        'एकूण वाटप केलेले क्षेत्र ${widget.totalLand} एकरपेक्षा जास्त असू शकत नाही.',
                      )
                    : lang.getText(
                        'Use the same land unit (acre) as entered in Farm Details.',
                        'शेताच्या माहितीत भरलेलेच मोजमाप (एकर) वापरा.',
                      ),
              ),
              const SizedBox(height: 22),
              AppPrimaryButton(
                onPressed: isSaving ? null : saveCropPlan,
                isLoading: isSaving,
                icon: Icons.check_circle_outline_rounded,
                label: lang.getText(
                  'Confirm and Save',
                  'निश्चित करा आणि सेव्ह करा',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CropAllocationCard extends StatelessWidget {
  final int index;
  final String cropName;
  final TextEditingController controller;
  final String label;
  final String hint;

  const _CropAllocationCard({
    required this.index,
    required this.cropName,
    required this.controller,
    required this.label,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: AppColors.primaryTint,
                  child: Text(
                    '$index',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    cropName,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: label,
                hintText: hint,
                prefixIcon: const Icon(Icons.landscape_outlined),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
