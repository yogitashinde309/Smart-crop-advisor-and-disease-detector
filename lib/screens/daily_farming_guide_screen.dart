import 'dart:async';
import 'dart:convert';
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

class DailyFarmDiaryScreen extends StatefulWidget {
  final LanguageManager? languageManager;
  final String userId;
  final http.Client? httpClient;
  final Future<XFile?> Function(ImageSource source)? onPickChatImage;

  const DailyFarmDiaryScreen({
    super.key,
    this.languageManager,
    required this.userId,
    this.httpClient,
    this.onPickChatImage,
  });

  @override
  State<DailyFarmDiaryScreen> createState() => _DailyFarmDiaryScreenState();
}

class _DailyFarmDiaryScreenState extends State<DailyFarmDiaryScreen> {
  final TextEditingController _cropController = TextEditingController();
  final TextEditingController _activityController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();

  DateTime? _plantingDate;
  XFile? _chatImage;
  Uint8List? _chatImageBytes;

  final List<Map<String, dynamic>> _diaryEntries = [];
  final List<_ChatMessage> _chatMessages = [];

  int _historyDays = 0; // 0 = All History, 30 = Last 30 Days
  bool _isLoading = false;
  bool _isSaving = false;
  bool _isSendingChat = false;
  bool _isLoadingChatHistory = false;
  bool _isClearingChatHistory = false;
  String? _historyError;
  String? _chatHistoryError;

  LanguageManager get _lang =>
      widget.languageManager ?? LanguageScope.of(context);

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadChatHistory();
  }

  @override
  void didUpdateWidget(covariant DailyFarmDiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      setState(() {
        _diaryEntries.clear();
        _chatMessages.clear();
        _chatImage = null;
        _chatImageBytes = null;
        _historyError = null;
        _chatHistoryError = null;
      });
      _loadHistory();
      _loadChatHistory();
    }
  }

  int get _cropAge {
    if (_plantingDate == null) return 0;

    final today = DateTime.now();
    final plantingDay = DateTime(
      _plantingDate!.year,
      _plantingDate!.month,
      _plantingDate!.day,
    );
    final currentDay = DateTime(today.year, today.month, today.day);
    return currentDay.difference(plantingDay).inDays;
  }

  String _getGrowthStage(int days, LanguageManager lang) {
    if (days < 0) {
      return lang.getText(
        'Invalid planting date. Please check the date.',
        'चुकीची लागवड तारीख. कृपया तारीख तपासा.',
      );
    } else if (days <= 15) {
      return lang.getText('Early growth stage', 'सुरुवातीची वाढ अवस्था');
    } else if (days <= 35) {
      return lang.getText('Vegetative growth stage', 'शाकीय वाढ अवस्था');
    } else if (days <= 60) {
      return lang.getText(
        'Flowering / development stage',
        'फुलोरा / विकास अवस्था',
      );
    } else {
      return lang.getText('Later growth stage', 'पुढील वाढ अवस्था');
    }
  }

  String _getGuidance(
    String crop,
    String activity,
    int age,
    LanguageManager lang,
  ) {
    final text = activity.toLowerCase().trim();
    final cropName = lang.cropName(crop.trim());
    final String stage = _getGrowthStage(age, lang);

    if (age < 0) {
      return lang.getText(
        'The planting date is in the future. Please select a valid past or current date.',
        'लागवडीची तारीख भविष्यातील आहे. कृपया योग्य तारीख निवडा.',
      );
    }

    if (text.contains('लागवड') ||
        text.contains('पेरणी') ||
        text.contains('planting') ||
        text.contains('sowing') ||
        text.contains('transplant')) {
      return lang.getText(
        'Planting/sowing recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Maintain proper spacing, keep adequate soil moisture, and check seedling growth regularly.',
        '$cropName ची लागवड/पेरणी नोंदवली आहे.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: योग्य अंतर ठेवा, मातीमध्ये पुरेसा ओलावा राखा आणि रोपांची वाढ नियमित तपासा.',
      );
    }

    if (text.contains('पाणी') ||
        text.contains('water') ||
        text.contains('irrigation')) {
      return lang.getText(
        'Irrigation recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Check soil moisture before watering. Adjust irrigation based on weather and soil type, and avoid waterlogging.',
        '$cropName साठी पाणी देण्याची नोंद झाली.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: मातीतील ओलावा तपासा. पिकाची अवस्था, हवामान आणि जमिनीच्या प्रकारानुसार पाणी द्या. जास्त पाणी साचू देऊ नका.',
      );
    }

    if (text.contains('खत') ||
        text.contains('fertilizer') ||
        text.contains('manure')) {
      return lang.getText(
        'Fertilizer application recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Use your soil test report and crop growth stage to apply recommended fertilizer doses without over-fertilizing.',
        '$cropName साठी खत दिल्याची नोंद झाली.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: माती परीक्षण आणि पिकाच्या अवस्थेनुसार खत वापरा. शिफारस केलेल्या प्रमाणापेक्षा जास्त खत देऊ नका.',
      );
    }

    if (text.contains('फवारणी') ||
        text.contains('spray') ||
        text.contains('pesticide')) {
      return lang.getText(
        'Spraying recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Identify the pest or disease before spraying. Follow product label instructions and wear protective gear.',
        '$cropName साठी फवारणीची नोंद झाली.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: फवारणीपूर्वी समस्या ओळखा. पिकासाठी नोंदणीकृत उत्पादन आणि लेबलवरील सूचना पाळा. सुरक्षा साधने वापरा.',
      );
    }

    if (text.contains('कीड') ||
        text.contains('रोग') ||
        text.contains('pest') ||
        text.contains('disease') ||
        text.contains('leaf')) {
      return lang.getText(
        'Pest/disease inspection recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Inspect both sides of leaves and stems. If symptoms appear, capture a photo and use Disease Detection.',
        '$cropName मध्ये कीड/रोग तपासणीची नोंद झाली.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: पानांच्या दोन्ही बाजू, खोड आणि पिकाची वाढ तपासा. लक्षणे दिसल्यास फोटो घेऊन रोग ओळख वापरा.',
      );
    }

    if (text.contains('तण') ||
        text.contains('weed') ||
        text.contains('खुरपणी')) {
      return lang.getText(
        'Weed control recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Remove weeds carefully without disturbing crop roots and monitor field edges regularly.',
        '$cropName साठी तण नियंत्रणाची नोंद झाली.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: पिकाच्या मुळांना इजा न करता तण काढा आणि तणांची वाढ नियमित तपासा.',
      );
    }

    if (text.contains('काढणी') || text.contains('harvest')) {
      return lang.getText(
        'Harvesting recorded for $cropName.\n\n'
            'Crop age: $age days.\n'
            'Growth stage: $stage.\n\n'
            'Guidance: Check crop maturity signs and local agricultural guidance before harvesting and storing.',
        '$cropName साठी काढणीची नोंद झाली.\n\n'
            'पिकाचे वय: $age दिवस.\n'
            'वाढीची अवस्था: $stage.\n\n'
            'मार्गदर्शन: पीक काढणीसाठी तयार आहे का हे परिपक्वतेची लक्षणे आणि स्थानिक कृषी शिफारशींनुसार तपासा.',
      );
    }

    return lang.getText(
      'Activity recorded for $cropName.\n\n'
          'Crop age: $age days.\n'
          'Growth stage: $stage.\n\n'
          'Guidance: Check crop growth, soil moisture, and leaf condition regularly. Describe the specific task for tailored guidance.',
      '$cropName साठी काम नोंदवले आहे.\n\n'
          'पिकाचे वय: $age दिवस.\n'
          'वाढीची अवस्था: $stage.\n\n'
          'मार्गदर्शन: पिकाची वाढ, मातीतील ओलावा आणि पानांची स्थिती तपासा. काम अधिक स्पष्टपणे लिहिल्यास योग्य मार्गदर्शन देता येईल.',
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.danger : null,
      ),
    );
  }

  Future<void> _loadHistory() async {
    final lang = widget.languageManager;
    if (widget.userId.trim().isEmpty) {
      setState(() {
        _historyError = lang?.getText(
              'User ID is missing. Please log in again.',
              'User ID मिळाला नाही. कृपया पुन्हा लॉगिन करा.',
            ) ??
            'User ID is missing. Please log in again.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _historyError = null;
    });

    try {
      final uri = ApiConfig.uri(
        '/farm-diary/${widget.userId}',
        {'days': '$_historyDays'},
      );

      final response = await http.get(uri).timeout(const Duration(seconds: 20));

      if (response.statusCode == 200) {
        final dynamic data = jsonDecode(response.body);

        if (data is Map && data['success'] == true) {
          final dynamic result = data['history'];
          final List<dynamic> history = result is List ? result : <dynamic>[];

          final entries = history.whereType<Map>().map<Map<String, dynamic>>((
            item,
          ) {
            final createdAt = (item['createdAt'] ?? '').toString();

            return {
              'date': createdAt.contains('T')
                  ? createdAt.split('T')[0]
                  : createdAt,
              'crop': (item['cropName'] ?? '').toString(),
              'activity': (item['activity'] ?? '').toString(),
              'ageDays': item['ageDays'] ?? 0,
              'stage': (item['growthStage'] ?? '').toString(),
              'guidance': (item['guidance'] ?? '').toString(),
            };
          }).toList();

          if (!mounted) return;

          setState(() {
            _diaryEntries
              ..clear()
              ..addAll(entries);
          });
        } else {
          if (!mounted) return;
          setState(() {
            _historyError = _lang.getText(
              'Could not load farm history.',
              'शेतीच्या नोंदी लोड करता आल्या नाहीत.',
            );
          });
        }
      } else {
        if (!mounted) return;
        setState(() {
          _historyError = _lang.getText(
            'History load failed (${response.statusCode}).',
            'नोंदी लोड करताना त्रुटी आली (${response.statusCode}).',
          );
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _historyError = _lang.getText(
          'Could not connect to server. Check your backend and URL.',
          'सर्व्हरशी कनेक्ट होता आले नाही. बॅकएंड आणि URL तपासा.',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _selectPlantingDate() async {
    final lang = _lang;
    final now = DateTime.now();

    final selected = await showDatePicker(
      context: context,
      initialDate: _plantingDate ?? now,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: lang.getText('Select planting date', 'लागवड तारीख निवडा'),
    );

    if (selected != null && mounted) {
      setState(() {
        _plantingDate = selected;
      });
    }
  }

  Future<void> _saveActivity() async {
    final lang = _lang;
    final crop = _cropController.text.trim();
    final activity = _activityController.text.trim();

    if (crop.isEmpty || activity.isEmpty || _plantingDate == null) {
      _showMessage(
        lang.getText(
          'Please enter crop name, planting date, and activity.',
          'कृपया पिकाचे नाव, लागवड तारीख आणि काम भरा.',
        ),
        isError: true,
      );
      return;
    }

    if (_plantingDate!.isAfter(DateTime.now())) {
      _showMessage(
        lang.getText(
          'Planting date cannot be in the future.',
          'लागवड तारीख भविष्यातील असू शकत नाही.',
        ),
        isError: true,
      );
      return;
    }

    if (widget.userId.trim().isEmpty) {
      _showMessage(
        lang.getText(
          'User ID is missing. Please log in again.',
          'User ID मिळाला नाही. कृपया पुन्हा लॉगिन करा.',
        ),
        isError: true,
      );
      return;
    }

    final age = _cropAge;
    final stage = _getGrowthStage(age, lang);
    final guidance = _getGuidance(crop, activity, age, lang);

    final date = _plantingDate!;
    final plantingDateString = '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';

    setState(() => _isSaving = true);

    try {
      final response = await http
          .post(
            ApiConfig.uri('/farm-diary'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'userId': widget.userId,
              'cropName': crop,
              'plantingDate': plantingDateString,
              'activity': activity,
              'ageDays': age,
              'growthStage': stage,
              'guidance': guidance,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final dynamic data = jsonDecode(response.body);

        if (data is Map && data['success'] == true) {
          if (!mounted) return;

          _cropController.clear();
          _activityController.clear();

          setState(() {
            _plantingDate = null;
          });

          await _loadHistory();

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  lang.getText(
                    'Activity saved successfully!',
                    'नोंद यशस्वीपणे सेव्ह झाली!',
                  ),
                ),
                backgroundColor: AppColors.success,
              ),
            );
          }
        } else {
          final message = data is Map
              ? (data['message'] ??
                      lang.getText(
                        'Could not save activity.',
                        'नोंद सेव्ह करता आली नाही.',
                      ))
                  .toString()
              : lang.getText(
                  'Could not save activity.',
                  'नोंद सेव्ह करता आली नाही.',
                );

          _showMessage(message, isError: true);
        }
      } else {
        _showMessage(
          lang.getText(
            'Save failed (${response.statusCode}). Check backend response.',
            'सेव्ह अयशस्वी (${response.statusCode}). सर्व्हर प्रतिसाद तपासा.',
          ),
          isError: true,
        );
      }
    } catch (_) {
      _showMessage(
        lang.getText(
          'Could not connect to server. Check your backend and URL.',
          'सर्व्हरशी कनेक्ट होता आले नाही. बॅकएंड आणि URL तपासा.',
        ),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _pickChatImage(ImageSource source) async {
    final lang = _lang;
    try {
      final XFile? picked = widget.onPickChatImage != null
          ? await widget.onPickChatImage!(source)
          : await _imagePicker.pickImage(
              source: source,
              imageQuality: 85,
              maxWidth: 1600,
            );

      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      setState(() {
        _chatImage = picked;
        _chatImageBytes = bytes;
      });
    } catch (_) {
      if (!mounted) return;
      _showMessage(
        lang.getText(
          'Could not select plant photo. Please try again.',
          'रोपाचा फोटो निवडता आला नाही. कृपया पुन्हा प्रयत्न करा.',
        ),
        isError: true,
      );
    }
  }

  void _showChatImagePickerSheet(LanguageManager lang) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  lang.getText('Attach Plant Photo', 'रोपाचा फोटो जोडा'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.primaryTint,
                    child: Icon(
                      Icons.photo_library_outlined,
                      color: AppColors.primaryMedium,
                    ),
                  ),
                  title: Text(
                    lang.getText('Choose from Gallery', 'गॅलरीमधून निवडा'),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _pickChatImage(ImageSource.gallery);
                  },
                ),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.secondaryTint,
                    child: Icon(
                      Icons.camera_alt_outlined,
                      color: AppColors.secondary,
                    ),
                  ),
                  title: Text(
                    lang.getText('Take a Photo', 'कॅमेऱ्याने फोटो काढा'),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _pickChatImage(ImageSource.camera);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _scrollChatToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollController.hasClients) {
        _chatScrollController.animateTo(
          _chatScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _loadChatHistory() async {
    final cleanUserId = widget.userId.trim();
    if (cleanUserId.isEmpty) return;

    if (mounted) {
      setState(() {
        _isLoadingChatHistory = true;
        _chatHistoryError = null;
      });
    }

    try {
      final response = await ApiClient.get(
        ApiConfig.uri(
          '/farm-diary/chat/history/${Uri.encodeComponent(cleanUserId)}',
        ),
        headers: {'X-User-Id': cleanUserId},
        timeout: const Duration(seconds: 15),
        maxRetries: 1,
        client: widget.httpClient,
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        final decoded = ApiClient.tryDecodeJsonMap(response.body);
        if (decoded != null &&
            decoded['success'] == true &&
            decoded['messages'] is List) {
          final loaded = <_ChatMessage>[];
          for (final item in decoded['messages'] as List) {
            if (item is! Map) continue;
            final role = (item['role'] ?? '').toString().trim().toLowerCase();
            final msgText = (item['message'] ?? '').toString().trim();
            if (msgText.isEmpty) continue;
            loaded.add(
              _ChatMessage(
                text: msgText,
                isUser: role == 'user',
              ),
            );
          }

          if (widget.userId.trim() == cleanUserId && _chatMessages.isEmpty) {
            setState(() {
              _chatMessages
                ..clear()
                ..addAll(loaded);
              _chatHistoryError = null;
            });
            if (loaded.isNotEmpty) {
              _scrollChatToBottom();
            }
          }
        }
      } else if (response.statusCode >= 500) {
        final lang = _lang;
        setState(() {
          _chatHistoryError = ApiClient.extractErrorMessage(
            response,
            lang,
            fallbackEn: 'Could not load previous chat history.',
            fallbackMr: 'मागील चॅट इतिहास लोड करता आला नाही.',
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      final lang = _lang;
      setState(() {
        _chatHistoryError = ApiClient.formatException(
          e,
          lang,
          fallbackEn: 'Could not load previous chat history.',
          fallbackMr: 'मागील चॅट इतिहास लोड करता आला नाही.',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingChatHistory = false);
      }
    }
  }

  Future<void> _confirmClearChatHistory(LanguageManager lang) async {
    if (_isClearingChatHistory || _isSendingChat) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            lang.getText('Clear Chat History?', 'चॅट इतिहास साफ करायचा का?'),
          ),
          content: Text(
            lang.getText(
              'This will permanently delete all your saved AI assistant messages. Your Farm Records and Crop Plans will remain safe.',
              'तुमचे जतन केलेले सर्व AI सहाय्यक संदेश कायमचे हटवले जातील. तुमच्या शेती नोंदी आणि पीक नियोजन सुरक्षित राहील.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(lang.getText('Cancel', 'रद्द करा')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger,
              ),
              child: Text(lang.getText('Clear', 'साफ करा')),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await _clearChatHistory();
    }
  }

  Future<void> _clearChatHistory() async {
    final lang = _lang;
    final cleanUserId = widget.userId.trim();
    if (cleanUserId.isEmpty) return;

    setState(() => _isClearingChatHistory = true);

    try {
      final response = await ApiClient.delete(
        ApiConfig.uri(
          '/farm-diary/chat/history/${Uri.encodeComponent(cleanUserId)}',
        ),
        headers: {'X-User-Id': cleanUserId},
        timeout: const Duration(seconds: 20),
        client: widget.httpClient,
      );

      if (!mounted) return;

      if (response.statusCode >= 200 && response.statusCode < 300) {
        setState(() {
          _chatMessages.clear();
          _chatHistoryError = null;
        });
        _showMessage(
          lang.getText(
            'Chat history cleared.',
            'चॅट इतिहास साफ केला.',
          ),
        );
      } else {
        _showMessage(
          ApiClient.extractErrorMessage(
            response,
            lang,
            fallbackEn: 'Could not clear chat history.',
            fallbackMr: 'चॅट इतिहास साफ करता आला नाही.',
          ),
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showMessage(
        ApiClient.formatException(
          e,
          lang,
          fallbackEn: 'Could not clear chat history.',
          fallbackMr: 'चॅट इतिहास साफ करता आला नाही.',
        ),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isClearingChatHistory = false);
      }
    }
  }

  Future<void> _sendChatMessage() async {
    if (_isSendingChat) return;

    final lang = _lang;
    final text = _chatController.text.trim();
    final XFile? imageFile = _chatImage;
    final Uint8List? imageBytes = _chatImageBytes;
    final cleanUserId = widget.userId.trim();

    if (text.isEmpty && imageBytes == null) return;

    if (cleanUserId.isEmpty) {
      _showMessage(
        lang.getText(
          'User ID is missing. Please log in again.',
          'User ID मिळाला नाही. कृपया पुन्हा लॉगिन करा.',
        ),
        isError: true,
      );
      return;
    }

    final recentHistory = _chatMessages
        .where((m) => !m.isError && m.text.trim().isNotEmpty)
        .toList();
    final boundedHistory = recentHistory.length > 6
        ? recentHistory.sublist(recentHistory.length - 6)
        : recentHistory;
    final historyPayload = boundedHistory
        .map(
          (m) => <String, String>{
            'role': m.isUser ? 'user' : 'assistant',
            'text': m.text.trim(),
          },
        )
        .toList();
    final requestId =
        '${DateTime.now().microsecondsSinceEpoch}-${_chatMessages.length}';

    final displayQuestion = text.isNotEmpty
        ? text
        : lang.getText(
            'Please inspect this plant photo and advise.',
            'कृपया या रोपाचा फोटो तपासून सल्ला द्या.',
          );

    setState(() {
      _chatMessages.add(
        _ChatMessage(
          text: displayQuestion,
          isUser: true,
          imageBytes: imageBytes,
        ),
      );
      _chatController.clear();
      _chatImage = null;
      _chatImageBytes = null;
      _isSendingChat = true;
    });
    _scrollChatToBottom();

    try {
      final files = <http.MultipartFile>[];
      if (imageBytes != null) {
        files.add(
          http.MultipartFile.fromBytes(
            'image',
            imageBytes,
            filename: (imageFile != null && imageFile.name.trim().isNotEmpty)
                ? imageFile.name.trim()
                : 'plant.jpg',
          ),
        );
      }

      final response = await ApiClient.postMultipart(
        ApiConfig.uri('/farm-diary/chat'),
        fields: {
          'userId': cleanUserId,
          'message': text,
          'language': lang.isMarathi ? 'mr' : 'en',
          'history': jsonEncode(historyPayload),
          'requestId': requestId,
        },
        headers: {'X-User-Id': cleanUserId},
        files: files,
        timeout: const Duration(seconds: 60),
        client: widget.httpClient,
      );

      if (!mounted) return;

      final decoded = ApiClient.tryDecodeJsonMap(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded != null &&
          decoded['success'] == true &&
          (decoded['reply'] ?? '').toString().trim().isNotEmpty) {
        setState(() {
          _chatMessages.add(
            _ChatMessage(
              text: decoded['reply'].toString().trim(),
              isUser: false,
            ),
          );
        });
      } else {
        final errorMessage = ApiClient.extractErrorMessage(
          response,
          lang,
          fallbackEn:
              'Could not get AI response (${response.statusCode}). Please try again.',
          fallbackMr:
              'AI कडून उत्तर मिळाले नाही (${response.statusCode}). कृपया पुन्हा प्रयत्न करा.',
        );
        setState(() {
          _chatMessages.add(
            _ChatMessage(
              text: errorMessage,
              isUser: false,
              isError: true,
            ),
          );
        });
      }
    } on TimeoutException catch (e) {
      if (!mounted) return;
      setState(() {
        _chatMessages.add(
          _ChatMessage(
            text: ApiClient.formatException(e, lang),
            isUser: false,
            isError: true,
          ),
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _chatMessages.add(
          _ChatMessage(
            text: ApiClient.formatException(
              e,
              lang,
              fallbackEn:
                  'Unable to reach the AI assistant. Check your backend server and connection.',
              fallbackMr:
                  'AI सहाय्यकाशी संपर्क होऊ शकला नाही. कृपया बॅकएंड सर्व्हर आणि कनेक्शन तपासा.',
            ),
            isUser: false,
            isError: true,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isSendingChat = false);
        _scrollChatToBottom();
      }
    }
  }

  @override
  void dispose() {
    _cropController.dispose();
    _activityController.dispose();
    _chatController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = _lang;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(lang.getText('Daily Farm Diary', 'दैनंदिन शेती डायरी')),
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
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            tabs: [
              Tab(
                icon: const Icon(Icons.edit_note_rounded, size: 20),
                text: lang.getText('Farm Records', 'शेती नोंदी'),
              ),
              Tab(
                icon: const Icon(Icons.smart_toy_outlined, size: 20),
                text: lang.getText('AI Assistant', 'AI सहाय्यक'),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              _buildDiaryTab(lang),
              _buildChatbotTab(lang),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiaryTab(LanguageManager lang) {
    return RefreshIndicator(
      onRefresh: _loadHistory,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InfoBanner(
            tone: BannerTone.info,
            icon: Icons.event_note_outlined,
            message: lang.getText(
              'Record your daily farm activities and get stage-based guidance for your crop.',
              'दररोजच्या शेतीकामाची नोंद करा आणि पिकाच्या वयानुसार मार्गदर्शन मिळवा.',
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(
                    title: lang.getText('New Diary Entry', 'नवीन नोंद'),
                    icon: Icons.add_circle_outline_rounded,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _cropController,
                    decoration: InputDecoration(
                      labelText: lang.getText('Crop Name', 'पिकाचे नाव'),
                      hintText: lang.getText(
                        'Example: Tomato, Soybean',
                        'उदा. टोमॅटो, सोयाबीन',
                      ),
                      prefixIcon: const Icon(Icons.grass_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: _selectPlantingDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.calendar_month_outlined,
                            color: AppColors.primaryMedium,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lang.getText(
                                    'Planting Date',
                                    'लागवड / पेरणी तारीख',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _plantingDate == null
                                      ? lang.getText(
                                          'Tap to select planting date',
                                          'तारीख निवडण्यासाठी टॅप करा',
                                        )
                                      : '${_plantingDate!.day}/${_plantingDate!.month}/${_plantingDate!.year} • ${lang.getText('Crop Age: $_cropAge days', 'पिकाचे वय: $_cropAge दिवस')}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _activityController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: lang.getText('Today’s Activity', 'आजचे काम'),
                      hintText: lang.getText(
                        'Watering, fertilizer, spraying, weeding, pest inspection...',
                        'पाणी देणे, खत देणे, फवारणी, तण काढणे, कीड तपासणी...',
                      ),
                      prefixIcon: const Icon(Icons.edit_note_rounded),
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppPrimaryButton(
                    onPressed: _isSaving ? null : _saveActivity,
                    isLoading: _isSaving,
                    icon: Icons.lightbulb_outline_rounded,
                    label: _isSaving
                        ? lang.getText('Saving...', 'सेव्ह होत आहे...')
                        : lang.getText(
                            'Save & Get Guidance',
                            'सेव्ह करा आणि मार्गदर्शन मिळवा',
                          ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          SectionHeader(
            title: lang.getText('Daily Records', 'दैनंदिन नोंदी'),
            icon: Icons.history_rounded,
            trailing: IconButton(
              tooltip: lang.getText('Refresh History', 'नोंदी पुन्हा लोड करा'),
              onPressed: _isLoading ? null : _loadHistory,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: Center(
                    child: Text(lang.getText('All History', 'सर्व नोंदी')),
                  ),
                  selected: _historyDays == 0,
                  selectedColor: AppColors.primaryTint,
                  onSelected: (selected) {
                    if (selected && !_isLoading) {
                      setState(() => _historyDays = 0);
                      _loadHistory();
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: Center(
                    child: Text(
                      lang.getText('Last 30 Days', 'मागील 30 दिवस'),
                    ),
                  ),
                  selected: _historyDays == 30,
                  selectedColor: AppColors.primaryTint,
                  onSelected: (selected) {
                    if (selected && !_isLoading) {
                      setState(() => _historyDays = 30);
                      _loadHistory();
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_historyError != null) ...[
            InfoBanner(tone: BannerTone.error, message: _historyError!),
            const SizedBox(height: 12),
          ],
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primaryMedium),
              ),
            )
          else if (_diaryEntries.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const Icon(
                      Icons.note_alt_outlined,
                      size: 42,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      lang.getText(
                        'No activities recorded yet.',
                        'अद्याप कोणतीही नोंद केलेली नाही.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            )
          else
            ..._diaryEntries.map((entry) => _buildDiaryCard(entry, lang)),
        ],
      ),
    );
  }

  Widget _buildDiaryCard(Map<String, dynamic> entry, LanguageManager lang) {
    final cropRaw = (entry['crop'] ?? '').toString();
    final ageDays = entry['ageDays'] ?? 0;
    final rawStage = (entry['stage'] ?? '').toString();
    final localizedStage = lang.growthStage(rawStage);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    lang.cropName(cropRaw),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    lang.getText('$ageDays days', '$ageDays दिवस'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${lang.getText('Date', 'तारीख')}: ${entry['date']}',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${lang.getText('Activity', 'काम')}: ${entry['activity']}',
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${lang.getText('Stage', 'अवस्था')}: $localizedStage',
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textSecondary,
              ),
            ),
            const Divider(height: 20),
            Text(
              lang.getText('Farming Guidance', 'शेती मार्गदर्शन'),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              (entry['guidance'] ?? '').toString(),
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatbotTab(LanguageManager lang) {
    final quickPrompts = [
      lang.getText(
        'How much water does my crop need today?',
        'आज माझ्या पिकाला किती पाणी द्यावे?',
      ),
      lang.getText(
        'Which fertilizer is best at this growth stage?',
        'या वाढीच्या टप्प्यात कोणते खत योग्य राहील?',
      ),
      lang.getText(
        'How do I prevent early leaf spots?',
        'पानांवरील डाग रोखण्यासाठी काय उपाय करावेत?',
      ),
    ];

    return Column(
      children: [
        if (_chatMessages.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.history_rounded,
                  size: 16,
                  color: AppColors.primaryMedium,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    lang.getText('Saved Chat History', 'जतन केलेला चॅट इतिहास'),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: (_isClearingChatHistory || _isSendingChat)
                      ? null
                      : () => _confirmClearChatHistory(lang),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: _isClearingChatHistory
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(
                    lang.getText('Clear Chat', 'चॅट साफ करा'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        if (_chatHistoryError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: InfoBanner(
              tone: BannerTone.warning,
              message: _chatHistoryError!,
            ),
          ),
        Expanded(
          child: _isLoadingChatHistory && _chatMessages.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(
                        color: AppColors.primaryMedium,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        lang.getText(
                          'Loading chat history...',
                          'चॅट इतिहास लोड होत आहे...',
                        ),
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              : _chatMessages.isEmpty
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InfoBanner(
                        tone: BannerTone.info,
                        icon: Icons.auto_awesome_outlined,
                        message: lang.getText(
                          'Powered by Gemini AI. Ask farming questions or attach a plant photo in English or Marathi.',
                          'Gemini AI द्वारे समर्थित. English किंवा मराठीत शेतीचे प्रश्न विचारा किंवा रोपाचा फोटो जोडा.',
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: const BoxDecoration(
                            color: AppColors.primaryTint,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.smart_toy_outlined,
                            size: 46,
                            color: AppColors.primaryMedium,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        lang.getText(
                          'Farm Diary AI Assistant',
                          'शेती डायरी AI सहाय्यक',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        lang.getText(
                          'Ask about irrigation, fertilizer schedule, weather care, or upload a plant photo with your question.',
                          'सिंचन, खत वेळापत्रक, हवामान काळजीबद्दल विचारा किंवा तुमच्या प्रश्नासोबत रोपाचा फोटो अपलोड करा.',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        lang.getText('Suggested Questions', 'नमुना प्रश्न'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final prompt in quickPrompts) ...[
                        OutlinedButton.icon(
                          onPressed: () {
                            _chatController.text = prompt;
                          },
                          icon: const Icon(Icons.chat_bubble_outline, size: 17),
                          label: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              prompt,
                              textAlign: TextAlign.left,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _chatScrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: _chatMessages.length + (_isSendingChat ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_isSendingChat && index == _chatMessages.length) {
                      return _buildTypingBubble(lang);
                    }
                    final msg = _chatMessages[index];
                    return _buildChatBubble(context, msg, lang);
                  },
                ),
        ),
        if (_chatImageBytes != null)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: const BoxDecoration(
              color: AppColors.primaryTint,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    _chatImageBytes!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lang.getText(
                          'Plant photo attached',
                          'रोपाचा फोटो जोडला आहे',
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: AppColors.primary,
                        ),
                      ),
                      if (_chatImage != null)
                        Text(
                          _chatImage!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: lang.getText('Remove photo', 'फोटो काढा'),
                  onPressed: _isSendingChat
                      ? null
                      : () => setState(() {
                            _chatImage = null;
                            _chatImageBytes = null;
                          }),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 10, 10, 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: lang.getText(
                  'Attach plant photo',
                  'रोपाचा फोटो जोडा',
                ),
                onPressed: _isSendingChat
                    ? null
                    : () => _showChatImagePickerSheet(lang),
                icon: const Icon(
                  Icons.add_a_photo_outlined,
                  color: AppColors.primaryMedium,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _chatController,
                  enabled: !_isSendingChat,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendChatMessage(),
                  decoration: InputDecoration(
                    hintText: lang.getText(
                      'Ask a question or attach photo...',
                      'प्रश्न विचारा किंवा फोटो जोडा...',
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.background,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: lang.getText('Send', 'पाठवा'),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primaryMedium,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: _isSendingChat ? null : _sendChatMessage,
                icon: _isSendingChat
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildChatBubble(
    BuildContext context,
    _ChatMessage msg,
    LanguageManager lang,
  ) {
    final bgColor = msg.isUser
        ? AppColors.primaryMedium
        : msg.isError
            ? AppColors.dangerTint
            : AppColors.surface;
    final borderColor =
        msg.isError ? AppColors.danger.withValues(alpha: 0.4) : AppColors.border;

    return Align(
      alignment: msg.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.80,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(msg.isUser ? 16 : 4),
            bottomRight: Radius.circular(msg.isUser ? 4 : 16),
          ),
          border: msg.isUser ? null : Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!msg.isUser) ...[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    msg.isError
                        ? Icons.error_outline_rounded
                        : Icons.auto_awesome_rounded,
                    size: 15,
                    color:
                        msg.isError ? AppColors.danger : AppColors.primaryMedium,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    msg.isError
                        ? lang.getText('Assistant Error', 'सहाय्यक त्रुटी')
                        : lang.getText('Gemini AI Assistant', 'Gemini AI सहाय्यक'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color:
                          msg.isError ? AppColors.danger : AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
            ],
            if (msg.imageBytes != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  msg.imageBytes!,
                  width: 210,
                  height: 150,
                  fit: BoxFit.cover,
                ),
              ),
              if (msg.text.isNotEmpty) const SizedBox(height: 8),
            ],
            if (msg.text.isNotEmpty)
              SelectableText(
                msg.text,
                style: TextStyle(
                  color: msg.isUser
                      ? Colors.white
                      : msg.isError
                          ? AppColors.danger
                          : AppColors.textPrimary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypingBubble(LanguageManager lang) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(16),
          ),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primaryMedium,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              lang.getText(
                'Gemini AI is thinking...',
                'Gemini AI विचार करत आहे...',
              ),
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatMessage {
  final String text;
  final bool isUser;
  final Uint8List? imageBytes;
  final bool isError;

  const _ChatMessage({
    required this.text,
    required this.isUser,
    this.imageBytes,
    this.isError = false,
  });
}
