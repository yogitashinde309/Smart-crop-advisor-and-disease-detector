import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../config/api_config.dart';
import '../language_manager.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/feature_card.dart';
import '../widgets/language_switch.dart';
import 'disease_result_screen.dart';

class DiseaseDetectionScreen extends StatefulWidget {
  final LanguageManager languageManager;
  final bool showAppBar;
  final http.Client? httpClient;
  final Future<XFile?> Function(ImageSource source)? onPickImage;

  const DiseaseDetectionScreen({
    super.key,
    required this.languageManager,
    this.showAppBar = true,
    this.httpClient,
    this.onPickImage,
  });

  @override
  State<DiseaseDetectionScreen> createState() => _DiseaseDetectionScreenState();
}

class _DiseaseDetectionScreenState extends State<DiseaseDetectionScreen> {
  final ImagePicker _picker = ImagePicker();

  XFile? _image;
  Uint8List? _imageBytes;
  bool _loading = false;

  Future<void> _pickImage(ImageSource source) async {
    final lang = widget.languageManager;
    try {
      final XFile? picked = widget.onPickImage != null
          ? await widget.onPickImage!(source)
          : await _picker.pickImage(
              source: source,
              imageQuality: 90,
            );

      if (picked == null) return;

      final Uint8List bytes = await picked.readAsBytes();

      if (!mounted) return;

      setState(() {
        _image = picked;
        _imageBytes = bytes;
      });
    } catch (_) {
      if (!mounted) return;

      _showMessage(
        lang.getText(
          'Could not select image. Please try again.',
          'फोटो निवडता आला नाही. कृपया पुन्हा प्रयत्न करा.',
        ),
        isError: true,
      );
    }
  }

  Future<void> _analyzeLeaf() async {
    final lang = widget.languageManager;
    if (_image == null || _imageBytes == null) {
      _showMessage(
        lang.getText(
          'Please select a plant image first.',
          'कृपया प्रथम पिकाचा फोटो निवडा.',
        ),
        isError: true,
      );
      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      final fileName = _image!.name.trim().isNotEmpty
          ? _image!.name.trim()
          : 'plant_image.jpg';
      final response = await ApiClient.postMultipart(
        ApiConfig.uri('/detect-disease'),
        files: [
          http.MultipartFile.fromBytes(
            'file',
            _imageBytes!,
            filename: fileName,
          ),
        ],
        timeout: const Duration(seconds: 120),
        client: widget.httpClient,
      );

      if (!mounted) return;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = ApiClient.extractErrorMessage(
          response,
          lang,
          fallbackEn:
              'Unable to detect disease (HTTP ${response.statusCode}). Please try again.',
          fallbackMr:
              'रोग तपासता आला नाही (HTTP ${response.statusCode}). कृपया पुन्हा प्रयत्न करा.',
        );
        _showMessage(message, isError: true);
        return;
      }

      final decoded = ApiClient.tryDecodeJsonMap(response.body);
      if (decoded == null) {
        _showMessage(
          lang.getText(
            'Server returned an unexpected response. Please try again.',
            'सर्व्हरकडून अनपेक्षित प्रतिसाद मिळाला. कृपया पुन्हा प्रयत्न करा.',
          ),
          isError: true,
        );
        return;
      }

      if (decoded['success'] == false) {
        final rawDetail =
            (decoded['message'] ?? decoded['detail'] ?? '').toString().trim();
        _showMessage(
          rawDetail.isNotEmpty
              ? rawDetail
              : lang.getText(
                  'Disease detection failed. Please try another clear plant photo.',
                  'रोग तपासणी अयशस्वी झाली. कृपया पिकाचा स्पष्ट फोटो पुन्हा अपलोड करा.',
                ),
          isError: true,
        );
        return;
      }

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => DiseaseResultScreen(
            languageManager: lang,
            result: decoded,
            imageBytes: _imageBytes!,
          ),
        ),
      );
    } on TimeoutException catch (e) {
      if (!mounted) return;
      _showMessage(ApiClient.formatException(e, lang), isError: true);
      debugPrint('Disease detection timeout: $e');
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        ApiClient.formatException(
          e,
          lang,
          fallbackEn:
              'Unable to detect disease. Check your internet connection and backend server.',
          fallbackMr:
              'रोग तपासता आला नाही. इंटरनेट कनेक्शन आणि बॅकएंड सर्व्हर तपासा.',
        ),
        isError: true,
      );

      debugPrint('Disease detection error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _showMessage(String message, {bool isError = false}) {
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

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroHeaderCard(
            icon: Icons.local_florist_rounded,
            title: lang.getText(
              'Plant Health & Disease Detector',
              'पीक आरोग्य व रोग तपासणी',
            ),
            subtitle: lang.getText(
              'Upload or capture a clear photo of any crop leaf, fruit, flower, stem, root, or plant.',
              'पिकाचे पान, फळ, फूल, खोड, मूळ किंवा संपूर्ण रोपाचा स्पष्ट फोटो अपलोड करा किंवा काढा.',
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 250,
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: _imageBytes != null
                            ? AppColors.primaryMedium
                            : AppColors.border,
                        width: 1.5,
                      ),
                    ),
                    child: _imageBytes == null
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: const BoxDecoration(
                                  color: AppColors.surface,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.add_a_photo_outlined,
                                  size: 46,
                                  color: AppColors.primaryMedium,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                lang.getText(
                                  'No plant image selected',
                                  'पिकाचा फोटो निवडलेला नाही',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                lang.getText(
                                  'Use good daylight for best results',
                                  'चांगल्या परिणामासाठी पुरेशा प्रकाशात फोटो घ्या',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(
                                  _imageBytes!,
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) {
                                    return const Center(
                                      child: Icon(
                                        Icons.broken_image_outlined,
                                        size: 56,
                                        color: AppColors.danger,
                                      ),
                                    );
                                  },
                                ),
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: IconButton.filledTonal(
                                    tooltip: lang.getText(
                                      'Clear image',
                                      'फोटो काढा',
                                    ),
                                    onPressed: _loading
                                        ? null
                                        : () => setState(() {
                                              _image = null;
                                              _imageBytes = null;
                                            }),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  if (_image != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.image_outlined,
                            size: 18,
                            color: AppColors.primaryMedium,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _image!.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _loading
                              ? null
                              : () => _pickImage(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(
                            lang.getText('Gallery', 'गॅलरी'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _loading
                              ? null
                              : () => _pickImage(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: Text(
                            lang.getText('Camera', 'कॅमेरा'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppPrimaryButton(
                    onPressed: _loading ? null : _analyzeLeaf,
                    isLoading: _loading,
                    icon: Icons.search_rounded,
                    label: _loading
                        ? lang.getText('Analyzing...', 'तपासणी सुरू आहे...')
                        : lang.getText('Detect Disease', 'रोग तपासा'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          InfoBanner(
            tone: BannerTone.warning,
            message: lang.getText(
              'AI predictions may not always be accurate. Consult an agricultural expert before treatment.',
              'AI चा अंदाज नेहमी अचूक असेलच असे नाही. उपचार करण्यापूर्वी कृषी तज्ज्ञांचा सल्ला घ्या.',
            ),
          ),
        ],
      ),
    );

    if (!widget.showAppBar) return content;

    return Scaffold(
      appBar: AppBar(
        title: Text(lang.getText('Disease Detection', 'रोग तपासणी')),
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
