import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../language_manager.dart';

/// Shared HTTP client with safe retries for idempotent GET requests and
/// consistent bilingual error extraction across status codes.
class ApiClient {
  ApiClient._();

  static const Set<int> _transientStatusCodes = {502, 503, 504};

  /// Sends an idempotent GET request with limited retries on transient network
  /// errors, timeouts, or 502/503/504 responses.
  static Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 20),
    int maxRetries = 2,
    Duration initialBackoff = const Duration(milliseconds: 350),
    http.Client? client,
  }) async {
    final activeClient = client ?? http.Client();
    final ownsClient = client == null;

    try {
      for (var attempt = 0; attempt <= maxRetries; attempt++) {
        try {
          final response = await activeClient
              .get(uri, headers: headers)
              .timeout(timeout);

          if (_transientStatusCodes.contains(response.statusCode) &&
              attempt < maxRetries) {
            await Future<void>.delayed(initialBackoff * (attempt + 1));
            continue;
          }
          return response;
        } on TimeoutException {
          if (attempt >= maxRetries) rethrow;
        } on SocketException {
          if (attempt >= maxRetries) rethrow;
        } on http.ClientException {
          if (attempt >= maxRetries) rethrow;
        }

        await Future<void>.delayed(initialBackoff * (attempt + 1));
      }
      throw StateError('Unreachable retry state');
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
  }

  /// Sends a state-changing JSON POST request once without automatic retries.
  static Future<http.Response> postJson(
    Uri uri,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 20),
    http.Client? client,
  }) async {
    final activeClient = client ?? http.Client();
    final ownsClient = client == null;

    try {
      final mergedHeaders = <String, String>{
        'Content-Type': 'application/json',
        ...?headers,
      };
      return await activeClient
          .post(uri, headers: mergedHeaders, body: jsonEncode(body))
          .timeout(timeout);
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
  }

  /// Sends a state-changing multipart POST request once without automatic retries.
  static Future<http.Response> postMultipart(
    Uri uri, {
    required List<http.MultipartFile> files,
    Map<String, String>? fields,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 120),
    http.Client? client,
  }) async {
    final activeClient = client ?? http.Client();
    final ownsClient = client == null;

    try {
      final request = http.MultipartRequest('POST', uri);
      if (headers != null) {
        request.headers.addAll(headers);
      }
      if (fields != null) {
        request.fields.addAll(fields);
      }
      request.files.addAll(files);

      final streamedResponse = await activeClient.send(request).timeout(timeout);
      return await http.Response.fromStream(streamedResponse).timeout(timeout);
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
  }

  /// Sends a DELETE request once without automatic retries.
  static Future<http.Response> delete(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 20),
    http.Client? client,
  }) async {
    final activeClient = client ?? http.Client();
    final ownsClient = client == null;

    try {
      return await activeClient.delete(uri, headers: headers).timeout(timeout);
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
  }

  static Map<String, dynamic>? tryDecodeJsonMap(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static String? extractBackendDetail(String body) {
    final map = tryDecodeJsonMap(body);
    if (map == null) return null;

    final rawDetail = map['detail'] ?? map['message'] ?? map['error'];
    if (rawDetail == null) return null;

    if (rawDetail is List && rawDetail.isNotEmpty) {
      final parts = rawDetail
          .map((item) {
            if (item is Map && item['msg'] != null) {
              return item['msg'].toString().trim();
            }
            return item.toString().trim();
          })
          .where((s) => s.isNotEmpty)
          .toList();
      if (parts.isNotEmpty) return parts.join('; ');
    }

    final text = rawDetail.toString().trim();
    return text.isEmpty ? null : text;
  }

  static String extractErrorMessage(
    http.Response response,
    LanguageManager lang, {
    String? fallbackEn,
    String? fallbackMr,
  }) {
    final detail = extractBackendDetail(response.body);
    final localizedKnown = _localizeKnownBackendMessage(detail, lang);
    if (localizedKnown != null) return localizedKnown;

    switch (response.statusCode) {
      case 400:
        return detail ??
            lang.getText(
              'Invalid request. Please check your entered details.',
              'चुकीची विनंती. कृपया भरलेली माहिती तपासा.',
            );
      case 401:
        return detail ??
            lang.getText(
              'Invalid email or password.',
              'ई-मेल किंवा पासवर्ड चुकीचा आहे.',
            );
      case 404:
        return detail ??
            lang.getText(
              'Requested account or record was not found.',
              'मागवलेले खाते किंवा माहिती सापडली नाही.',
            );
      case 409:
        return detail ??
            lang.getText(
              'This email is already registered. Please log in instead.',
              'हा ई-मेल आधीच नोंदवलेला आहे. कृपया लॉगिन करा.',
            );
      case 422:
        return detail ??
            lang.getText(
              'Please check the entered values and try again.',
              'कृपया भरलेली मूल्ये तपासा आणि पुन्हा प्रयत्न करा.',
            );
      case 500:
        return detail ??
            lang.getText(
              'Internal server error. Please try again later.',
              'सर्व्हरमध्ये तांत्रिक त्रुटी आली आहे. कृपया थोड्या वेळाने पुन्हा प्रयत्न करा.',
            );
      case 502:
        return detail ??
            lang.getText(
              'External service unavailable. Please try again.',
              'बाह्य सेवा सध्या उपलब्ध नाही. कृपया पुन्हा प्रयत्न करा.',
            );
      case 503:
        return detail ??
            lang.getText(
              'Service temporarily unavailable. Please try again shortly.',
              'सेवा तात्पुरती उपलब्ध नाही. कृपया थोड्या वेळाने पुन्हा प्रयत्न करा.',
            );
      case 504:
        return detail ??
            lang.getText(
              'Server timed out. Please try again.',
              'सर्व्हरचा प्रतिसाद मिळण्यास उशीर झाला. कृपया पुन्हा प्रयत्न करा.',
            );
      default:
        return detail ??
            lang.getText(
              fallbackEn ?? 'Request failed (HTTP ${response.statusCode}).',
              fallbackMr ?? 'विनंती अयशस्वी झाली (HTTP ${response.statusCode}).',
            );
    }
  }

  static String? _localizeKnownBackendMessage(
    String? detail,
    LanguageManager lang,
  ) {
    if (detail == null || !lang.isMarathi) return detail;

    final lower = detail.toLowerCase();
    if (lower.contains('email already registered')) {
      return 'हा ई-मेल आधीच नोंदवलेला आहे. कृपया लॉगिन करा.';
    }
    if (lower.contains('invalid email or password')) {
      return 'ई-मेल किंवा पासवर्ड चुकीचा आहे.';
    }
    if (lower.contains('all fields are required')) {
      return 'कृपया सर्व आवश्यक माहिती भरा.';
    }
    if (lower.contains('email and password are required')) {
      return 'ई-मेल आणि पासवर्ड आवश्यक आहेत.';
    }
    if (lower.contains('valid email address')) {
      return 'कृपया योग्य ई-मेल टाका.';
    }
    if (lower.contains('name must be at least 3')) {
      return 'पूर्ण नाव किमान 3 अक्षरांचे असावे.';
    }
    if (lower.contains('mobile number must be 10 digits')) {
      return 'मोबाईल नंबर 10 अंकी असावा.';
    }
    if (lower.contains('password must be at least 6')) {
      return 'पासवर्ड किमान 6 अक्षरांचा असावा.';
    }
    if (lower.contains('database error') || lower.contains('database connection')) {
      return 'डेटाबेसशी संपर्क साधताना त्रुटी आली. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('farmer account not found')) {
      return 'शेतकरी खाते सापडले नाही. कृपया पुन्हा लॉगिन करा.';
    }
    if (lower.contains('plant disease api key is not configured')) {
      return 'पीक रोग तपासणी API की सर्व्हरवर सेट केलेली नाही.';
    }
    if (lower.contains('upload a jpg, jpeg or png')) {
      return 'कृपया JPG, JPEG किंवा PNG स्वरूपातील पिकाचा फोटो अपलोड करा.';
    }
    if (lower.contains('uploaded image is empty')) {
      return 'अपलोड केलेला फोटो रिकामा आहे. कृपया दुसरा फोटो निवडा.';
    }
    if (lower.contains('invalid image format')) {
      return 'चुकीचा फोटो प्रकार. कृपया JPG किंवा PNG फोटो अपलोड करा.';
    }
    if (lower.contains('could not read the image')) {
      return 'फोटो वाचता आला नाही. कृपया स्पष्ट पिकाचा फोटो अपलोड करा.';
    }
    if (lower.contains('could not connect to the plant health service')) {
      return 'पीक आरोग्य सेवेशी संपर्क साधता आला नाही. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('api usage and credits') ||
        lower.contains('plant health service returned an error')) {
      return 'पीक आरोग्य सेवेत त्रुटी आली आहे. कृपया API वापर आणि क्रेडिट तपासा.';
    }
    if (lower.contains('unexpected error occurred during disease detection')) {
      return 'रोग तपासणीदरम्यान अनपेक्षित त्रुटी आली. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('please provide a question or a plant image')) {
      return 'कृपया प्रश्न लिहा किंवा रोपाचा फोटो जोडा.';
    }
    if (lower.contains('plant image must be smaller than 10 mb')) {
      return 'रोपाचा फोटो 10 MB पेक्षा लहान असावा.';
    }
    if (lower.contains('could not read the uploaded plant image')) {
      return 'अपलोड केलेला रोपाचा फोटो वाचता आला नाही.';
    }
    if (lower.contains('upload a jpg, jpeg, png or webp') ||
        lower.contains('use jpg, png, or webp')) {
      return 'चुकीचा फोटो प्रकार. कृपया JPG, PNG किंवा WEBP फोटो अपलोड करा.';
    }
    if (lower.contains('uploaded plant image is empty')) {
      return 'अपलोड केलेला फोटो रिकामा आहे. कृपया पुन्हा निवडा.';
    }
    if (lower.contains('gemini ai service is not configured')) {
      return 'AI सहाय्यक सेवा सर्व्हरवर सेट केलेली नाही.';
    }
    if (lower.contains('ai assistant is temporarily unavailable')) {
      return 'AI सहाय्यक तात्पुरता उपलब्ध नाही. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('ai assistant returned an empty response')) {
      return 'AI सहाय्यकाकडून प्रतिसाद मिळाला नाही. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('could not load chat history')) {
      return 'मागील चॅट इतिहास लोड करता आला नाही.';
    }
    if (lower.contains('could not clear chat history')) {
      return 'चॅट इतिहास साफ करता आला नाही.';
    }
    if (lower.contains('not authorized to access another user')) {
      return 'दुसऱ्या वापरकर्त्याची चॅट माहिती पाहण्याची परवानगी नाही.';
    }
    if (lower.contains('upload a png, jpg, jpeg or pdf soil report')) {
      return 'कृपया PNG, JPG, JPEG किंवा PDF मातीचा अहवाल अपलोड करा.';
    }
    if (lower.contains('the selected file is empty')) {
      return 'निवडलेली फाइल रिकामी आहे. कृपया पुन्हा निवडा.';
    }
    if (lower.contains('pdf contains no pages')) {
      return 'निवडलेल्या PDF मध्ये कोणतेही पान नाही.';
    }
    if (lower.contains('not a readable image or pdf')) {
      return 'निवडलेली फाइल वाचता येत नाही. कृपया स्पष्ट फोटो किंवा PDF निवडा.';
    }
    if (lower.contains('tesseract ocr was not found')) {
      return 'सर्व्हरवर OCR सेवा उपलब्ध नाही (Tesseract सापडले नाही).';
    }
    if (lower.contains('could not analyze this report')) {
      return 'मातीच्या अहवालाचे विश्लेषण करता आले नाही. कृपया अधिक स्पष्ट फोटो अपलोड करा.';
    }
    if (lower.contains('database error while saving the soil report')) {
      return 'मातीचा अहवाल डेटाबेसमध्ये सेव्ह करताना त्रुटी आली. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('error processing soil report')) {
      return 'मातीच्या अहवालावर प्रक्रिया करताना सर्व्हर त्रुटी आली.';
    }
    if (lower.contains('soil report not found')) {
      return 'मातीचा अहवाल सापडला नाही. कृपया पुन्हा अपलोड करा.';
    }
    if (lower.contains('invalid soil report id')) {
      return 'अहवालाचा ID चुकीचा आहे. कृपया अहवाल पुन्हा अपलोड करा.';
    }
    if (lower.contains('farm details not found')) {
      return 'शेताची माहिती आढळली नाही. कृपया आधी शेताची माहिती जतन करा.';
    }
    if (lower.contains('soil report not found')) {
      return 'माती परीक्षण अहवाल आढळला नाही. कृपया आधी मातीचा अहवाल अपलोड करा.';
    }
    if (lower.contains('verify and save soil values before recommendation')) {
      return 'शिफारसीपूर्वी कृपया मातीच्या मूल्यांची तपासणी करून ती जतन करा.';
    }
    if (lower.contains('missing required soil values')) {
      return 'आवश्यक माती मूल्ये उपलब्ध नाहीत. कृपया मातीच्या अहवालातील मूल्ये तपासा.';
    }
    if (lower.contains('invalid soil values')) {
      return 'मातीची मूल्ये अवैध आहेत. कृपया तपासून पुन्हा जतन करा.';
    }
    if (lower.contains('farm location is missing')) {
      return 'शेताचे ठिकाण उपलब्ध नाही. कृपया शेताची माहिती अद्ययावत करा.';
    }
    if (lower.contains('taluka and district are required')) {
      return 'तालुका आणि जिल्हा आवश्यक आहे.';
    }
    if (lower.contains('timed out while connecting to open-meteo')) {
      return 'हवामान सेवेशी (Open-Meteo) कनेक्ट होताना वेळ संपला. कृपया इंटरनेट तपासून पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('temporarily busy (rate limited)')) {
      return 'हवामान सेवा सध्या व्यस्त आहे. कृपया थोड्या वेळाने पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('could not resolve open-meteo')) {
      return 'हवामान सर्व्हरशी संपर्क होऊ शकला नाही. कृपया इंटरनेट तपासून पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('unable to connect to open-meteo')) {
      return 'हवामान सेवेशी कनेक्ट होता आले नाही. कृपया इंटरनेट तपासून पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('returned an invalid response')) {
      return 'हवामान सेवेकडून अवैध प्रतिसाद मिळाला. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('could not find this location')) {
      return 'हे ठिकाण सापडले नाही. कृपया निवडलेला तालुका आणि जिल्हा तपासा.';
    }
    if (lower.contains('incomplete weather data') ||
        lower.contains('weather data is incomplete') ||
        lower.contains('received invalid humidity') ||
        lower.contains('received invalid rainfall')) {
      return 'हवामान माहिती अपूर्ण किंवा चुकीची मिळाली. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('could not save recommendation history')) {
      return 'पीक शिफारस इतिहास जतन करता आला नाही. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('soil or weather data contains invalid values')) {
      return 'माती किंवा हवामान डेटामध्ये अवैध मूल्ये आहेत.';
    }
    if (lower.contains('could not generate crop recommendations')) {
      return 'पीक शिफारस तयार करता आली नाही. कृपया पुन्हा प्रयत्न करा.';
    }
    if (lower.contains('select 1 to 3 crops with matching land allocations') ||
        lower.contains('exactly two crops and two allocations are required')) {
      return 'कृपया १ ते ३ पिके आणि प्रत्येकासाठी योग्य जमिनीचे क्षेत्र निवडा.';
    }
    if (lower.contains('allocated land exceeds total land')) {
      return 'वाटप केलेली जमीन उपलब्ध एकूण जमिनीपेक्षा जास्त आहे.';
    }
    if (lower.contains('invalid land allocation values')) {
      return 'जमीन वाटपाची मूल्ये अवैध आहेत. कृपया तपासा.';
    }
    if (lower.contains('could not save crop plan')) {
      return 'पीक योजना जतन करता आली नाही. कृपया पुन्हा प्रयत्न करा.';
    }
    return detail;
  }

  static String formatException(
    Object error,
    LanguageManager lang, {
    String? fallbackEn,
    String? fallbackMr,
  }) {
    if (error is TimeoutException) {
      return lang.getText(
        'Request timed out. Please check your connection and try again.',
        'विनंतीची वेळ संपली. कृपया इंटरनेट कनेक्शन तपासून पुन्हा प्रयत्न करा.',
      );
    }
    if (error is SocketException || error is http.ClientException) {
      return lang.getText(
        fallbackEn ?? 'Network connection error. Please check your internet and backend server.',
        fallbackMr ?? 'नेटवर्क कनेक्शन त्रुटी. कृपया इंटरनेट आणि बॅकएंड सर्व्हर तपासा.',
      );
    }
    return lang.getText(
      fallbackEn ?? 'Server connection failed. Please check the backend.',
      fallbackMr ?? 'सर्व्हरशी कनेक्ट होता आले नाही. कृपया बॅकएंड तपासा.',
    );
  }
}
