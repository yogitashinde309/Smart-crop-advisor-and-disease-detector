import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../language_manager.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';

class LandAllocationScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final List<Map<String, dynamic>> selectedCrops;
  final double totalLand;
  final String userId;
  final http.Client? httpClient;

  const LandAllocationScreen({
    super.key,
    required this.languageManager,
    required this.selectedCrops,
    required this.totalLand,
    required this.userId,
    this.httpClient,
  });

  @override
  State<LandAllocationScreen> createState() => _LandAllocationScreenState();
}

class _LandAllocationScreenState extends State<LandAllocationScreen> {
  late List<TextEditingController> _landControllers;

  bool isSaving = false;

  String t(String english, String marathi) {
    return widget.languageManager.getText(english, marathi);
  }

  String rawCropName(Map<String, dynamic> crop) {
    return (crop['crop'] ?? crop['crop_name'] ?? crop['name'] ?? 'Crop')
        .toString();
  }

  double get _allocatedSum {
    return _landControllers.fold<double>(
      0,
      (sum, controller) => sum + (double.tryParse(controller.text.trim()) ?? 0),
    );
  }

  void _initControllers() {
    _landControllers = List<TextEditingController>.generate(
      widget.selectedCrops.length,
      (_) {
        final controller = TextEditingController();
        controller.addListener(_onChanged);
        return controller;
      },
    );
  }

  void _disposeControllers() {
    for (final controller in _landControllers) {
      controller.removeListener(_onChanged);
      controller.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _initControllers();
  }

  @override
  void didUpdateWidget(covariant LandAllocationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedCrops.length != widget.selectedCrops.length) {
      _disposeControllers();
      _initControllers();
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  Future<void> saveCropPlan() async {
    final lang = widget.languageManager;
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

    if (widget.selectedCrops.isEmpty || widget.selectedCrops.length > 3) {
      showMessage(
        t('Please select 1 to 3 crops.', 'कृपया १ ते ३ पिके निवडा.'),
        isError: true,
      );
      return;
    }

    final areas = <double>[];
    for (final controller in _landControllers) {
      final parsed = double.tryParse(controller.text.trim());
      if (parsed == null || parsed <= 0) {
        showMessage(
          t(
            'Enter valid land areas greater than 0 for all selected crops.',
            'निवडलेल्या सर्व पिकांसाठी 0 पेक्षा जास्त जमिनीचे योग्य क्षेत्र भरा.',
          ),
          isError: true,
        );
        return;
      }
      areas.add(parsed);
    }

    final totalAllocated = areas.fold<double>(0, (sum, area) => sum + area);
    if (totalAllocated > widget.totalLand) {
      showMessage(
        t(
          'Allocated land exceeds total available land.',
          'वाटप केलेली जमीन उपलब्ध एकूण जमिनीपेक्षा जास्त आहे.',
        ),
        isError: true,
      );
      return;
    }

    final allocations = <Map<String, dynamic>>[
      for (var i = 0; i < widget.selectedCrops.length; i++)
        {'crop': rawCropName(widget.selectedCrops[i]), 'landArea': areas[i]},
    ];

    final plan = <String, dynamic>{
      'selectedCrops': widget.selectedCrops,
      'totalLand': widget.totalLand,
      'allocations': allocations,
    };

    setState(() => isSaving = true);

    try {
      final response = await ApiClient.postJson(
        ApiConfig.uri('/crop-plans'),
        {'userId': widget.userId, ...plan},
        timeout: const Duration(seconds: 20),
        client: widget.httpClient,
      );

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
          ApiClient.extractErrorMessage(
            response,
            lang,
            fallbackEn:
                'Save failed (${response.statusCode}). Please check your inputs.',
            fallbackMr:
                'सेव्ह करता आले नाही (${response.statusCode}). कृपया माहिती तपासा.',
          ),
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;

      showMessage(
        ApiClient.formatException(
          e,
          lang,
          fallbackEn: 'Could not connect to backend. Check URL and server.',
          fallbackMr: 'बॅकएंडशी कनेक्ट होता आले नाही. URL आणि सर्व्हर तपासा.',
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

    if (widget.selectedCrops.isEmpty || widget.selectedCrops.length > 3) {
      return Scaffold(
        appBar: AppBar(title: Text(lang.getText('Land Allocation', 'जमीन वाटप'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: InfoBanner(
              tone: BannerTone.warning,
              message: lang.getText(
                'Select 1 to 3 crops to allocate land.',
                'जमीन वाटपासाठी १ ते ३ पिके निवडा.',
              ),
            ),
          ),
        ),
      );
    }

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
              for (var i = 0; i < widget.selectedCrops.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _CropAllocationCard(
                  index: i + 1,
                  cropName: lang.cropName(rawCropName(widget.selectedCrops[i])),
                  controller: _landControllers[i],
                  label: lang.getText('Land area (acre)', 'जमिनीचे क्षेत्र (एकर)'),
                  hint: lang.getText('Enter land area', 'जमिनीचे क्षेत्र भरा'),
                ),
              ],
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
