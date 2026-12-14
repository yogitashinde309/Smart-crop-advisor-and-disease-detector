import 'dart:async';

import 'package:file_picker/file_picker.dart';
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
import 'recommendation_screen.dart';

class SoilReportScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final String userId;
  final http.Client? httpClient;
  final Future<PlatformFile?> Function()? onPickFile;

  const SoilReportScreen({
    super.key,
    required this.languageManager,
    required this.userId,
    this.httpClient,
    this.onPickFile,
  });

  @override
  State<SoilReportScreen> createState() => _SoilReportScreenState();
}

class _SoilReportScreenState extends State<SoilReportScreen> {
  PlatformFile? selectedFile;

  bool isUploading = false;
  bool isSaving = false;

  Map<String, dynamic>? soilData;
  String? reportId;
  String? errorMessage;
  String? successMessage;

  final Map<String, TextEditingController> controllers = {
    'N': TextEditingController(),
    'P': TextEditingController(),
    'K': TextEditingController(),
    'pH': TextEditingController(),
  };

  String tr(String english, String marathi) {
    return widget.languageManager.getText(english, marathi);
  }

  String _labelForKey(String key, LanguageManager lang) {
    switch (key) {
      case 'N':
        return lang.getText('Nitrogen (N)', 'नत्र / नायट्रोजन (N)');
      case 'P':
        return lang.getText('Phosphorus (P)', 'स्फुरद / फॉस्फरस (P)');
      case 'K':
        return lang.getText('Potassium (K)', 'पालाश / पोटॅशियम (K)');
      case 'pH':
        return lang.getText('Soil pH', 'मातीचा सामू (pH)');
      default:
        return key;
    }
  }

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> pickSoilReport() async {
    try {
      PlatformFile? file;
      if (widget.onPickFile != null) {
        file = await widget.onPickFile!();
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg', 'pdf'],
          withData: true,
        );
        if (result == null || result.files.isEmpty) return;
        file = result.files.first;
      }

      if (file == null || !mounted) return;

      if (file.bytes == null || file.bytes!.isEmpty) {
        setState(() {
          errorMessage = tr(
            'Could not read the selected file.',
            'निवडलेली फाइल वाचता आली नाही.',
          );
        });
        return;
      }

      setState(() {
        selectedFile = file;
        soilData = null;
        reportId = null;
        errorMessage = null;
        successMessage = null;

        for (final controller in controllers.values) {
          controller.clear();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = tr(
          'File selection failed. Please try again.',
          'फाइल निवडताना त्रुटी आली. कृपया पुन्हा प्रयत्न करा.',
        );
      });
    }
  }

  Future<void> uploadSoilReport() async {
    if (isUploading) return;

    final file = selectedFile;

    if (file == null || file.bytes == null) {
      setState(() {
        errorMessage = tr(
          'Please select a soil report first.',
          'कृपया आधी मातीचा अहवाल निवडा.',
        );
      });
      return;
    }

    setState(() {
      isUploading = true;
      errorMessage = null;
      successMessage = null;
      soilData = null;
      reportId = null;
    });

    try {
      final response = await ApiClient.postMultipart(
        ApiConfig.uri('/upload-soil-report'),
        fields: {'userId': widget.userId.trim()},
        files: [
          http.MultipartFile.fromBytes(
            'file',
            file.bytes!,
            filename: file.name.trim().isNotEmpty ? file.name.trim() : 'soil_report.jpg',
          ),
        ],
        timeout: const Duration(seconds: 180),
        client: widget.httpClient,
      );

      if (!mounted) return;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        setState(() {
          errorMessage = ApiClient.extractErrorMessage(
            response,
            widget.languageManager,
            fallbackEn: 'Upload failed (HTTP ${response.statusCode}).',
            fallbackMr: 'अपलोड अयशस्वी झाले (HTTP ${response.statusCode}).',
          );
        });
        return;
      }

      final decoded = ApiClient.tryDecodeJsonMap(response.body);
      if (decoded == null) {
        setState(() {
          errorMessage = tr(
            'The server returned an invalid response. Please check the backend logs.',
            'सर्व्हरकडून चुकीचा प्रतिसाद मिळाला. कृपया बॅकएंड तपासा.',
          );
        });
        return;
      }

      if (decoded['success'] != true) {
        setState(() {
          errorMessage = ApiClient.extractErrorMessage(
            response,
            widget.languageManager,
            fallbackEn: 'Soil report analysis failed. Please try again.',
            fallbackMr: 'मातीच्या अहवालाचे विश्लेषण अयशस्वी झाले. कृपया पुन्हा प्रयत्न करा.',
          );
        });
        return;
      }

      final result = decoded['soilData'];

      if (result is! Map) {
        setState(() {
          errorMessage = tr(
            'Soil values were not returned by the server.',
            'सर्व्हरकडून मातीची मूल्ये मिळाली नाहीत.',
          );
        });
        return;
      }

      final parsedSoilData = Map<String, dynamic>.from(result);

      setState(() {
        soilData = parsedSoilData;
        reportId = decoded['reportId']?.toString();

        for (final key in controllers.keys) {
          final value = soilData![key];
          controllers[key]!.text = value == null ? '' : value.toString();
        }

        successMessage = tr(
          'Analysis completed. Check and correct the values below.',
          'विश्लेषण पूर्ण झाले. खालील मूल्ये तपासून योग्य करा.',
        );
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        errorMessage = tr(
          'Upload timed out. The server may be waking up or OCR took too long. Please try again.',
          'अपलोडची वेळ संपली. सर्व्हर सुरू होत असावा किंवा OCR प्रक्रियेला जास्त वेळ लागला. कृपया पुन्हा प्रयत्न करा.',
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = ApiClient.formatException(e, widget.languageManager);
      });
    } finally {
      if (mounted) {
        setState(() => isUploading = false);
      }
    }
  }

  double? parseValue(String key) {
    final text = controllers[key]!.text.trim();

    if (text.isEmpty) return null;

    final value = double.tryParse(text);
    if (value == null || !value.isFinite) return null;

    if (key == 'pH' && (value < 0 || value > 14)) {
      return null;
    }

    if (key != 'pH' && value < 0) {
      return null;
    }

    return value;
  }

  bool get hasValidValues {
    if (soilData == null) return false;

    return parseValue('P') != null &&
        parseValue('K') != null &&
        parseValue('pH') != null &&
        (controllers['N']!.text.trim().isEmpty || parseValue('N') != null);
  }

  Future<bool> saveCorrectedValues() async {
    if (!hasValidValues) {
      setState(() {
        errorMessage = tr(
          'Enter valid P, K and pH values. N can be left blank if unavailable.',
          'P, K आणि pH ची योग्य मूल्ये भरा. अहवालात N नसल्यास रिकामे ठेवा.',
        );
      });
      return false;
    }

    if (reportId == null || reportId!.isEmpty) {
      setState(() {
        errorMessage = tr(
          'Report ID is missing. Upload the report again.',
          'Report ID मिळाला नाही. अहवाल पुन्हा अपलोड करा.',
        );
      });
      return false;
    }

    setState(() {
      isSaving = true;
      errorMessage = null;
      successMessage = null;
    });

    try {
      final response = await ApiClient.postJson(
        ApiConfig.uri('/correct-soil-values'),
        {
          'userId': widget.userId.trim(),
          'reportId': reportId,
          'nitrogen': parseValue('N'),
          'phosphorus': parseValue('P'),
          'potassium': parseValue('K'),
          'soilPH': parseValue('pH'),
        },
        timeout: const Duration(seconds: 30),
        client: widget.httpClient,
      );

      if (!mounted) return false;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        setState(() {
          errorMessage = ApiClient.extractErrorMessage(
            response,
            widget.languageManager,
            fallbackEn: 'Could not save corrected values.',
            fallbackMr: 'दुरुस्त केलेली मूल्ये सेव्ह करता आली नाहीत.',
          );
        });
        return false;
      }

      final decoded = ApiClient.tryDecodeJsonMap(response.body);
      if (decoded == null || decoded['success'] != true) {
        setState(() {
          errorMessage = decoded == null
              ? tr(
                  'Invalid server response.',
                  'सर्व्हरचा प्रतिसाद चुकीचा आहे.',
                )
              : ApiClient.extractErrorMessage(
                  response,
                  widget.languageManager,
                  fallbackEn: 'Could not save corrected values.',
                  fallbackMr: 'दुरुस्त केलेली मूल्ये सेव्ह करता आली नाहीत.',
                );
        });
        return false;
      }

      setState(() {
        soilData!['N'] = parseValue('N');
        soilData!['P'] = parseValue('P');
        soilData!['K'] = parseValue('K');
        soilData!['pH'] = parseValue('pH');

        successMessage = tr(
          'Corrected soil values saved successfully.',
          'दुरुस्त केलेली मातीची मूल्ये सेव्ह झाली.',
        );
      });

      return true;
    } on TimeoutException catch (e) {
      if (mounted) {
        setState(() {
          errorMessage = ApiClient.formatException(e, widget.languageManager);
        });
      }
      return false;
    } catch (e) {
      if (mounted) {
        setState(() {
          errorMessage = ApiClient.formatException(
            e,
            widget.languageManager,
            fallbackEn: 'Could not save corrected values.',
            fallbackMr: 'दुरुस्त केलेली मूल्ये सेव्ह करता आली नाहीत.',
          );
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  Future<void> goToRecommendation() async {
    if (!hasValidValues) {
      setState(() {
        errorMessage = tr(
          'Enter valid P, K and pH values. N can be left blank if unavailable.',
          'P, K आणि pH ची योग्य मूल्ये भरा. अहवालात N नसल्यास रिकामे ठेवा.',
        );
      });
      return;
    }

    final saved = await saveCorrectedValues();

    if (!mounted || !saved) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecommendationScreen(
          languageManager: widget.languageManager,
          userId: widget.userId,
        ),
      ),
    );
  }

  Widget _buildValueField(String key, LanguageManager lang) {
    final unit = key == 'pH' ? '' : 'ppm';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controllers[key],
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
          signed: false,
        ),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.science_outlined),
          labelText: _labelForKey(key, lang),
          suffixText: unit.isEmpty ? null : unit,
          helperText: lang.getText(
            'Check against the original report',
            'मूळ अहवालाशी तपासा',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = LanguageScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Soil Report', 'मातीचा अहवाल')),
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
                icon: Icons.document_scanner_outlined,
                title: lang.getText(
                  'Upload Soil Test Report',
                  'मातीचा अहवाल अपलोड करा',
                ),
                subtitle: lang.getText(
                  'Step 2 of 4: Select a PNG, JPG or PDF soil report. Verify extracted values before crop recommendation.',
                  'टप्पा २ / ४: PNG, JPG किंवा PDF अहवाल निवडा आणि शिफारसीपूर्वी मूल्ये तपासा.',
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 22,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryTint.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(
                            color: selectedFile != null
                                ? AppColors.primaryMedium
                                : AppColors.border,
                            width: 1.4,
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              selectedFile != null
                                  ? Icons.task_outlined
                                  : Icons.upload_file_rounded,
                              size: 46,
                              color: AppColors.primaryMedium,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              selectedFile?.name ??
                                  lang.getText(
                                    'No file selected yet',
                                    'अद्याप फाइल निवडलेली नाही',
                                  ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: selectedFile != null
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              lang.getText(
                                'Supported formats: PNG, JPG, JPEG, PDF',
                                'स्वीकारलेले प्रकार: PNG, JPG, JPEG, PDF',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      AppOutlinedButton(
                        onPressed: isUploading ? null : pickSoilReport,
                        icon: Icons.folder_open_rounded,
                        label: lang.getText('Select Report', 'अहवाल निवडा'),
                      ),
                      const SizedBox(height: 10),
                      AppPrimaryButton(
                        onPressed: isUploading ? null : uploadSoilReport,
                        isLoading: isUploading,
                        icon: Icons.analytics_outlined,
                        label: isUploading
                            ? lang.getText('Analyzing...', 'विश्लेषण सुरू...')
                            : lang.getText(
                                'Upload and Analyze',
                                'अपलोड करून विश्लेषण करा',
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              if (errorMessage != null) ...[
                const SizedBox(height: 14),
                InfoBanner(tone: BannerTone.error, message: errorMessage!),
              ],
              if (successMessage != null) ...[
                const SizedBox(height: 14),
                InfoBanner(tone: BannerTone.success, message: successMessage!),
              ],
              if (soilData != null) ...[
                const SizedBox(height: 18),
                InfoSectionCard(
                  title: lang.getText(
                    'Verify Soil Values',
                    'मातीची मूल्ये तपासा',
                  ),
                  icon: Icons.fact_check_outlined,
                  children: [
                    Text(
                      lang.getText(
                        'Edit any value that does not match your soil report.',
                        'अहवालातील मूल्याशी जुळत नसलेले मूल्य दुरुस्त करा.',
                      ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final key in controllers.keys)
                      _buildValueField(key, lang),
                    const SizedBox(height: 6),
                    AppOutlinedButton(
                      onPressed: isSaving ? null : saveCorrectedValues,
                      icon: Icons.save_outlined,
                      label: isSaving
                          ? lang.getText('Saving...', 'सेव्ह होत आहे...')
                          : lang.getText(
                              'Save Corrected Values',
                              'दुरुस्त मूल्ये सेव्ह करा',
                            ),
                    ),
                    const SizedBox(height: 10),
                    AppPrimaryButton(
                      onPressed:
                          isSaving || isUploading ? null : goToRecommendation,
                      isLoading: isSaving,
                      icon: Icons.agriculture_rounded,
                      label: lang.getText('Recommend Crop', 'पीक सुचवा'),
                    ),
                  ],
                ),
                InfoBanner(
                  tone: BannerTone.warning,
                  message: lang.getText(
                    'Use only values verified from your original soil report.',
                    'मूळ अहवालाशी पडताळलेल्या मूल्यांचाच वापर करा.',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
