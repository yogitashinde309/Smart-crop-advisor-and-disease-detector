import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_crop_advisor/config/api_config.dart';
import 'package:smart_crop_advisor/language_manager.dart';
import 'package:smart_crop_advisor/main.dart';
import 'package:smart_crop_advisor/screens/crop_guidance_screen.dart';
import 'package:smart_crop_advisor/screens/daily_farming_guide_screen.dart';
import 'package:smart_crop_advisor/screens/disease_detection_screen.dart';
import 'package:smart_crop_advisor/screens/disease_result_screen.dart';
import 'package:smart_crop_advisor/screens/home_screen.dart';
import 'package:smart_crop_advisor/screens/land_allocation_screen.dart';
import 'package:smart_crop_advisor/screens/login_screen.dart';
import 'package:smart_crop_advisor/screens/recommendation_screen.dart';
import 'package:smart_crop_advisor/screens/register_screen.dart';
import 'package:smart_crop_advisor/screens/select_crops_screen.dart';
import 'package:smart_crop_advisor/screens/soil_report_screen.dart';
import 'package:smart_crop_advisor/screens/splash_screen.dart';
import 'package:smart_crop_advisor/services/api_client.dart';
import 'package:smart_crop_advisor/services/app_preferences.dart';
import 'package:smart_crop_advisor/services/auth_validators.dart';
import 'package:smart_crop_advisor/theme/app_theme.dart';
import 'package:smart_crop_advisor/widgets/app_button.dart';

void main() {
  testWidgets('Smart Crop Advisor app starts', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SmartCropAdvisorApp());
    await tester.pump();

    expect(find.byType(SmartCropAdvisorApp), findsOneWidget);
    expect(find.text('Smart Crop Advisor'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Language switching persists from Login to Register', (
    WidgetTester tester,
  ) async {
    final lang = LanguageManager();
    addTearDown(lang.dispose);

    await tester.pumpWidget(
      LanguageScope(
        languageManager: lang,
        child: AnimatedBuilder(
          animation: lang,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.lightTheme,
            home: LoginScreen(languageManager: lang),
          ),
        ),
      ),
    );

    expect(find.text('Welcome Back, Farmer'), findsOneWidget);

    await tester.tap(find.text('मराठी'));
    await tester.pumpAndSettle();

    expect(find.text('शेतकरी आपले स्वागत आहे'), findsOneWidget);

    await tester.ensureVisible(find.text('नवीन खाते तयार करा'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('नवीन खाते तयार करा'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.text('नवीन नोंदणी'), findsOneWidget);
    expect(find.text('खाते तयार करा'), findsOneWidget);
  });

  testWidgets(
    'HomeScreen has single AppBar, language toggle, and My Farm submodules',
    (WidgetTester tester) async {
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: AnimatedBuilder(
            animation: lang,
            builder: (context, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: HomeScreen(
                languageManager: lang,
                userId: 'test-user-1',
                userName: 'Ramesh',
                userEmail: 'ramesh@example.com',
              ),
            ),
          ),
        ),
      );

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Welcome, Ramesh'), findsOneWidget);

      await tester.tap(find.text('मराठी'));
      await tester.pumpAndSettle();
      expect(find.text('स्वागत आहे, Ramesh'), findsOneWidget);

      await tester.tap(find.text('पीक सल्ला'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);

      await tester.tap(find.text('रोग ओळख'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);

      await tester.tap(find.text('माझी शेती').last);
      await tester.pumpAndSettle();
      expect(find.text('पीक मार्गदर्शन'), findsOneWidget);
      expect(find.text('दैनंदिन शेती डायरी'), findsOneWidget);
    },
  );

  testWidgets(
    'DailyFarmDiaryScreen shows Gemini AI Assistant tab with photo attachment and language switch',
    (WidgetTester tester) async {
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: AnimatedBuilder(
            animation: lang,
            builder: (context, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: DailyFarmDiaryScreen(
                languageManager: lang,
                userId: 'test-user-1',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Farm Records'), findsOneWidget);
      expect(find.text('AI Assistant'), findsOneWidget);

      await tester.tap(find.text('AI Assistant'));
      await tester.pumpAndSettle();

      expect(find.text('Farm Diary AI Assistant'), findsOneWidget);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsOneWidget);

      // Open photo attachment sheet and verify Gallery & Camera options.
      await tester.tap(find.byIcon(Icons.add_a_photo_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Attach Plant Photo'), findsOneWidget);
      expect(find.text('Choose from Gallery'), findsOneWidget);
      expect(find.text('Take a Photo'), findsOneWidget);

      // Switch to Marathi and verify sheet + chat UI localize.
      Navigator.of(tester.element(find.text('Attach Plant Photo'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('मराठी'));
      await tester.pumpAndSettle();
      expect(find.text('शेती डायरी AI सहाय्यक'), findsOneWidget);

      // Sending a message in test environment (HTTP blocked) surfaces an error bubble, never dummy AI text.
      await tester.enterText(
        find.byType(TextField).last,
        'टोमॅटोला किती पाणी द्यावे?',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('टोमॅटोला किती पाणी द्यावे?'), findsOneWidget);
      expect(find.text('सहाय्यक त्रुटी'), findsOneWidget);
    },
  );

  test(
    'AppPreferences persists language and session without storing passwords',
    () async {
      SharedPreferences.setMockInitialValues({});

      await AppPreferences.saveIsMarathi(true);
      await AppPreferences.saveSession(
        userId: 'farmer-42',
        userName: 'Anil Shinde',
        userEmail: 'anil@example.com',
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().any((k) => k.contains('password')), isFalse);
      expect(await AppPreferences.loadIsMarathi(), isTrue);

      final session = await AppPreferences.loadSession();
      expect(session, isNotNull);
      expect(session!.userId, 'farmer-42');
      expect(session.userName, 'Anil Shinde');
      expect(session.userEmail, 'anil@example.com');

      await AppPreferences.clearSession();
      expect(await AppPreferences.loadSession(), isNull);
      expect(await AppPreferences.loadIsMarathi(), isTrue);
    },
  );

  testWidgets(
    'Saved session and Marathi language restore directly to HomeScreen and logout preserves language',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        AppPreferences.keyIsMarathi: true,
        AppPreferences.keyUserId: 'farmer-99',
        AppPreferences.keyUserName: 'Meena',
        AppPreferences.keyUserEmail: 'meena@example.com',
      });

      await tester.pumpWidget(const SmartCropAdvisorApp());
      await tester.pump();
      expect(find.text('स्मार्ट क्रॉप ॲडव्हायझर'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('स्वागत आहे, Meena'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.logout_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('लॉगआउट').last);
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('शेतकरी आपले स्वागत आहे'), findsOneWidget);
      expect(await AppPreferences.loadSession(), isNull);
      expect(await AppPreferences.loadIsMarathi(), isTrue);
    },
  );

  test(
    'ApiConfig defaults to localhost and resolves custom LAN URLs cleanly',
    () {
      expect(ApiConfig.baseUrl, 'http://127.0.0.1:8002');
      expect(
        ApiConfig.uri('/login').toString(),
        'http://127.0.0.1:8002/login',
      );
      expect(
        ApiConfig.resolveBaseUrl('http://192.168.1.45:8002/'),
        'http://192.168.1.45:8002',
      );
      expect(
        ApiConfig.resolveBaseUrl('   '),
        'http://127.0.0.1:8002',
      );
    },
  );

  testWidgets(
    'DiseaseResultScreen displays plant, part, and treatment details in English and Marathi',
    (WidgetTester tester) async {
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      final result = <String, dynamic>{
        'success': true,
        'predictedClass': 'Downy mildew',
        'predictedClassMarathi': 'डाउनी मिल्ड्यू',
        'resultType': 'disease',
        'confidence': 86.5,
        'plantName': 'Grape',
        'plantNameMarathi': 'द्राक्ष',
        'plantPart': 'Fruit',
        'plantPartMarathi': 'फळ',
        'observedSymptoms': 'Grayish mold on berries.',
        'observedSymptomsMarathi': 'मण्यांवर करडी बुरशी.',
        'organicSolutions': 'Remove infected berries.',
        'organicSolutionsMarathi': 'सडलेले मणी काढून टाका.',
        'dosageSafetyNote': 'Consult local KVK for exact dosage.',
        'dosageSafetyNoteMarathi': 'योग्य प्रमाणासाठी कृषी तज्ज्ञांचा सल्ला घ्या.',
        'guidance': 'Fungal infection on grape bunch.',
        'guidanceMarathi': 'द्राक्षाच्या घडावर बुरशीजन्य रोग आढळला.',
      };

      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: AnimatedBuilder(
            animation: lang,
            builder: (context, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: DiseaseResultScreen(
                languageManager: lang,
                result: result,
                imageBytes: Uint8List(0),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Grape'), findsOneWidget);
      expect(find.text('Fruit'), findsOneWidget);
      expect(find.text('Downy mildew'), findsOneWidget);
      expect(find.text('Organic & Biological Solutions'), findsOneWidget);

      await tester.tap(find.text('मराठी'));
      await tester.pumpAndSettle();

      expect(find.text('द्राक्ष'), findsOneWidget);
      expect(find.text('फळ'), findsOneWidget);
      expect(find.text('डाउनी मिल्ड्यू'), findsOneWidget);
      expect(find.text('सेंद्रिय आणि जैविक उपाय'), findsOneWidget);
    },
  );

  test(
    'ApiClient retries safe GET on transient 502/503/504 and never retries POST',
    () async {
      var getAttempts = 0;
      final retryGetClient = MockClient((request) async {
        getAttempts++;
        if (getAttempts < 3) {
          return http.Response('{"detail":"Temporary outage"}', 503);
        }
        return http.Response('{"success":true}', 200);
      });

      final getRes = await ApiClient.get(
        ApiConfig.uri('/health'),
        maxRetries: 2,
        initialBackoff: Duration.zero,
        client: retryGetClient,
      );
      expect(getAttempts, 3);
      expect(getRes.statusCode, 200);

      // Non-transient status codes like 404/401/409 must not retry on GET
      var clientErrAttempts = 0;
      final noRetryClient = MockClient((request) async {
        clientErrAttempts++;
        return http.Response('{"detail":"Farmer account not found"}', 404);
      });
      final errRes = await ApiClient.get(
        ApiConfig.uri('/crop-plans/123'),
        maxRetries: 2,
        initialBackoff: Duration.zero,
        client: noRetryClient,
      );
      expect(clientErrAttempts, 1);
      expect(errRes.statusCode, 404);

      // POST must never retry even on 503
      var postAttempts = 0;
      final postClient = MockClient((request) async {
        postAttempts++;
        return http.Response('{"detail":"Service unavailable"}', 503);
      });
      final postRes = await ApiClient.postJson(
        ApiConfig.uri('/register'),
        {'email': 'a@b.com'},
        client: postClient,
      );
      expect(postAttempts, 1);
      expect(postRes.statusCode, 503);
    },
  );

  test(
    'ApiClient extracts backend error details across HTTP status codes in EN and MR',
    () {
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      expect(
        ApiClient.extractErrorMessage(
          http.Response('{"detail":"Email already registered"}', 409),
          lang,
        ),
        'Email already registered',
      );
      expect(
        ApiClient.extractErrorMessage(
          http.Response('{"detail":"Invalid email or password"}', 401),
          lang,
        ),
        'Invalid email or password',
      );
      expect(
        ApiClient.extractErrorMessage(
          http.Response('{"detail":[{"msg":"field required"}]}', 422),
          lang,
        ),
        'field required',
      );
      expect(
        ApiClient.extractErrorMessage(
          http.Response('not-json', 502),
          lang,
        ),
        'External service unavailable. Please try again.',
      );

      lang.setMarathi(true);
      expect(
        ApiClient.extractErrorMessage(
          http.Response('{"detail":"Email already registered"}', 409),
          lang,
        ),
        'हा ई-मेल आधीच नोंदवलेला आहे. कृपया लॉगिन करा.',
      );
      expect(
        ApiClient.extractErrorMessage(
          http.Response('', 500),
          lang,
        ),
        'सर्व्हरमध्ये तांत्रिक त्रुटी आली आहे. कृपया थोड्या वेळाने पुन्हा प्रयत्न करा.',
      );
      expect(
        ApiClient.extractErrorMessage(
          http.Response('', 400),
          lang,
        ),
        'चुकीची विनंती. कृपया भरलेली माहिती तपासा.',
      );
    },
  );

  test('AuthValidators normalizes emails and validates all auth fields', () {
    final lang = LanguageManager();
    addTearDown(lang.dispose);

    expect(
      AuthValidators.normalizeEmail('  Farmer.One@Example.COM '),
      'farmer.one@example.com',
    );
    expect(AuthValidators.validateName('1234', lang), isNotNull);
    expect(AuthValidators.validateName('Ramesh', lang), isNull);
    expect(AuthValidators.validateMobile('98765', lang), isNotNull);
    expect(AuthValidators.validateMobile('9876543210', lang), isNull);
    expect(AuthValidators.validateEmail('bad-email', lang), isNotNull);
    expect(AuthValidators.validateEmail('a@b.com', lang), isNull);
    expect(AuthValidators.validatePassword('      ', lang), isNotNull);
    expect(AuthValidators.validatePassword('secret1', lang), isNull);
  });

  testWidgets(
    'LoginScreen normalizes email, blocks double submit while loading, and shows 401 error',
    (WidgetTester tester) async {
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      var loginCalls = 0;
      String? sentEmail;
      final completer = Completer<http.Response>();

      final mockClient = MockClient((request) async {
        loginCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentEmail = body['email']?.toString();
        return completer.future;
      });

      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: LoginScreen(languageManager: lang, httpClient: mockClient),
          ),
        ),
      );

      await tester.enterText(
        find.byType(TextFormField).at(0),
        '  Farmer@Example.COM  ',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'wrongpass');

      await tester.tap(find.byType(AppPrimaryButton));
      await tester.pump();
      // Second tap while request is in progress must be ignored
      await tester.tap(find.byType(AppPrimaryButton));
      await tester.pump();

      expect(loginCalls, 1);
      expect(sentEmail, 'farmer@example.com');

      completer.complete(
        http.Response('{"detail":"Invalid email or password"}', 401),
      );
      await tester.pumpAndSettle();

      expect(find.text('Invalid email or password'), findsOneWidget);
    },
  );

  testWidgets(
    'RegisterScreen normalizes email and shows localized 409 duplicate email error',
    (WidgetTester tester) async {
      final lang = LanguageManager()..isMarathi = true;
      addTearDown(lang.dispose);

      String? sentEmail;
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentEmail = body['email']?.toString();
        return http.Response('{"detail":"Email already registered"}', 409);
      });

      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: RegisterScreen(languageManager: lang, httpClient: mockClient),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField).at(0), 'Ramesh Patil');
      await tester.enterText(find.byType(TextFormField).at(1), '9876543210');
      await tester.enterText(
        find.byType(TextFormField).at(2),
        '  Ramesh@Example.COM ',
      );
      await tester.enterText(find.byType(TextFormField).at(3), 'password123');

      await tester.ensureVisible(find.byType(AppPrimaryButton));
      await tester.tap(find.byType(AppPrimaryButton));
      await tester.pumpAndSettle();

      expect(sentEmail, 'ramesh@example.com');
      expect(
        find.text('हा ई-मेल आधीच नोंदवलेला आहे. कृपया लॉगिन करा.'),
        findsOneWidget,
      );
    },
  );

  for (final statusCode in [401, 404]) {
    testWidgets(
      'SplashScreen clears invalid $statusCode session and redirects to LoginScreen while preserving Marathi',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({
          AppPreferences.keyIsMarathi: true,
          AppPreferences.keyUserId: 'stale-user-id',
          AppPreferences.keyUserName: 'Old Farmer',
          AppPreferences.keyUserEmail: 'old@example.com',
        });

        final lang = LanguageManager();
        addTearDown(lang.dispose);

        final mockClient = MockClient((request) async {
          return http.Response('{"detail":"Invalid or missing"}', statusCode);
        });

        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: AnimatedBuilder(
              animation: lang,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                home: SplashScreen(
                  languageManager: lang,
                  httpClient: mockClient,
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.text('शेतकरी आपले स्वागत आहे'), findsOneWidget);
        expect(await AppPreferences.loadSession(), isNull);
        expect(await AppPreferences.loadIsMarathi(), isTrue);
      },
    );
  }

  for (final shouldThrow in [false, true]) {
    final label = shouldThrow ? 'network timeout' : 'HTTP 503';
    testWidgets(
      'SplashScreen preserves saved session on $label without logging out',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({
          AppPreferences.keyIsMarathi: true,
          AppPreferences.keyUserId: 'valid-user-1',
          AppPreferences.keyUserName: 'Asha',
          AppPreferences.keyUserEmail: 'asha@example.com',
        });

        final lang = LanguageManager();
        addTearDown(lang.dispose);

        final mockClient = MockClient((request) async {
          if (shouldThrow) {
            throw TimeoutException('Network unreachable');
          }
          return http.Response('{"detail":"Database unavailable"}', 503);
        });

        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: AnimatedBuilder(
              animation: lang,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                home: SplashScreen(
                  languageManager: lang,
                  httpClient: mockClient,
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.text('स्वागत आहे, Asha'), findsOneWidget);
        final saved = await AppPreferences.loadSession();
        expect(saved, isNotNull);
        expect(saved!.userId, 'valid-user-1');
        expect(await AppPreferences.loadIsMarathi(), isTrue);
      },
    );
  }

  final samplePngBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGNU6lZiYGBgYgADAAneANOjadKoAAAAAElFTkSuQmCC',
    );

    Future<void> pumpAndTriggerDiseaseDetect(
      WidgetTester tester,
      LanguageManager lang,
      http.Client client, {
      String filename = 'leaf.png',
    }) async {
      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: AnimatedBuilder(
            animation: lang,
            builder: (context, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: DiseaseDetectionScreen(
                languageManager: lang,
                httpClient: client,
                onPickImage: (_) async => XFile.fromData(
                  samplePngBytes,
                  name: filename,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text(lang.getText('Gallery', 'गॅलरी')));
      await tester.pumpAndSettle();

      final detectBtn = find.widgetWithText(
        AppPrimaryButton,
        lang.getText('Detect Disease', 'रोग तपासा'),
      );
      await tester.ensureVisible(detectBtn);
      await tester.tap(detectBtn);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'DiseaseDetectionScreen shows backend detail for HTTP 400, 502, and 503',
      (WidgetTester tester) async {
        final lang = LanguageManager();
        addTearDown(lang.dispose);

        // HTTP 400 invalid format
        final client400 = MockClient((request) async {
          expect(request.url.path, '/detect-disease');
          return http.Response(
            '{"detail":"Invalid image format."}',
            400,
          );
        });
        await pumpAndTriggerDiseaseDetect(
          tester,
          lang,
          client400,
          filename: 'bad.webp',
        );
        expect(find.text('Invalid image format.'), findsOneWidget);

        // HTTP 502 API credit error
        lang.setMarathi(false);
        final client502 = MockClient((request) async {
          return http.Response(
            '{"detail":"Plant health service returned an error. Check API usage and credits."}',
            502,
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpAndTriggerDiseaseDetect(tester, lang, client502);
        expect(
          find.text(
            'Plant health service returned an error. Check API usage and credits.',
          ),
          findsOneWidget,
        );

        // HTTP 503 API key error in Marathi mode
        lang.setMarathi(true);
        final client503 = MockClient((request) async {
          return http.Response(
            '{"detail":"Plant disease API key is not configured."}',
            503,
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpAndTriggerDiseaseDetect(tester, lang, client503);
        expect(
          find.text('पीक रोग तपासणी API की सर्व्हरवर सेट केलेली नाही.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'DiseaseDetectionScreen handles timeout and network failure clearly',
      (WidgetTester tester) async {
        final lang = LanguageManager();
        addTearDown(lang.dispose);

        final timeoutClient = MockClient((request) async {
          throw TimeoutException('Timed out');
        });
        await pumpAndTriggerDiseaseDetect(tester, lang, timeoutClient);
        expect(
          find.text(
            'Request timed out. Please check your connection and try again.',
          ),
          findsOneWidget,
        );

        final networkClient = MockClient((request) async {
          throw const SocketException('Connection refused');
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpAndTriggerDiseaseDetect(tester, lang, networkClient);
        expect(
          find.text(
            'Unable to detect disease. Check your internet connection and backend server.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'DailyFarmDiaryScreen loads permanent chat history, sends follow-up history, and clears chat with confirmation',
      (WidgetTester tester) async {
        final lang = LanguageManager();
        addTearDown(lang.dispose);

        final capturedPosts = <String>[];
        var deleteCalled = false;

        final mockClient = MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/farm-diary/chat/history/farmer-1') {
            expect(request.headers['X-User-Id'], 'farmer-1');
            return http.Response(
              jsonEncode({
                'success': true,
                'userId': 'farmer-1',
                'count': 2,
                'messages': [
                  {
                    'id': 'm1',
                    'userId': 'farmer-1',
                    'role': 'user',
                    'message': 'Previous tomato question',
                    'timestamp': '2026-12-06T10:00:00Z',
                  },
                  {
                    'id': 'm2',
                    'userId': 'farmer-1',
                    'role': 'assistant',
                    'message': 'Check soil drainage first.',
                    'timestamp': '2026-12-06T10:00:01Z',
                  },
                ],
              }),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path == '/farm-diary/chat') {
            expect(request.headers['X-User-Id'], 'farmer-1');
            capturedPosts.add(request.body);
            return http.Response(
              jsonEncode({
                'success': true,
                'reply': 'Apply mulch and avoid overwatering.',
                'language': 'en',
                'mode': 'personalized',
              }),
              200,
            );
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/farm-diary/chat/history/farmer-1') {
            expect(request.headers['X-User-Id'], 'farmer-1');
            deleteCalled = true;
            return http.Response(
              jsonEncode({'success': true, 'deletedCount': 4}),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/farm-diary/chat/history/farmer-2') {
            return http.Response(
              jsonEncode({
                'success': true,
                'userId': 'farmer-2',
                'count': 1,
                'messages': [
                  {
                    'id': 'u2-m1',
                    'userId': 'farmer-2',
                    'role': 'user',
                    'message': 'Cotton crop question from farmer 2',
                    'timestamp': '2026-12-06T11:00:00Z',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{"detail":"Not mocked"}', 404);
        });

        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: AnimatedBuilder(
              animation: lang,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                home: DailyFarmDiaryScreen(
                  languageManager: lang,
                  userId: 'farmer-1',
                  httpClient: mockClient,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('AI Assistant'));
        await tester.pumpAndSettle();

        // Loaded chronological history is visible immediately
        expect(find.text('Previous tomato question'), findsOneWidget);
        expect(find.text('Check soil drainage first.'), findsOneWidget);

        // Send a follow-up question and verify prior history + reply
        await tester.enterText(
          find.byType(TextField).last,
          'Any other organic step?',
        );
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Any other organic step?'), findsOneWidget);
        expect(find.text('Apply mulch and avoid overwatering.'), findsOneWidget);
        expect(capturedPosts.length, 1);
        expect(capturedPosts.first, contains('Previous tomato question'));
        expect(capturedPosts.first, contains('Check soil drainage first.'));
        expect(capturedPosts.first, contains('requestId'));

        // Tap Clear Chat -> Cancel first keeps messages intact
        await tester.tap(find.text('Clear Chat'));
        await tester.pumpAndSettle();
        expect(find.text('Clear Chat History?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(deleteCalled, isFalse);
        expect(find.text('Previous tomato question'), findsOneWidget);

        // Confirm Clear Chat -> deletes only farmer-1 history
        await tester.tap(find.text('Clear Chat'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(deleteCalled, isTrue);
        expect(find.text('Previous tomato question'), findsNothing);
        expect(find.text('Farm Diary AI Assistant'), findsOneWidget);

        // Switching userId loads separate history for farmer-2
        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: AnimatedBuilder(
              animation: lang,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                home: DailyFarmDiaryScreen(
                  languageManager: lang,
                  userId: 'farmer-2',
                  httpClient: mockClient,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cotton crop question from farmer 2'), findsOneWidget);
        expect(find.text('Previous tomato question'), findsNothing);
      },
    );

    testWidgets(
      'DailyFarmDiaryScreen shows localized Marathi API error for oversized chat image',
      (WidgetTester tester) async {
        final lang = LanguageManager();
        lang.setMarathi(true);
        addTearDown(lang.dispose);

        final mockClient = MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(
              '{"success":true,"messages":[]}',
              200,
            );
          }
          return http.Response(
            '{"detail":"Plant image must be smaller than 10 MB."}',
            400,
          );
        });

        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: AnimatedBuilder(
              animation: lang,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.lightTheme,
                home: DailyFarmDiaryScreen(
                  languageManager: lang,
                  userId: 'farmer-1',
                  httpClient: mockClient,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('AI सहाय्यक'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, 'फोटो तपासा');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        expect(
          find.text('रोपाचा फोटो 10 MB पेक्षा लहान असावा.'),
          findsOneWidget,
        );
      },
    );

    Future<void> pumpAndTriggerSoilUpload(
      WidgetTester tester,
      LanguageManager lang,
      http.Client client,
    ) async {
      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: AnimatedBuilder(
            animation: lang,
            builder: (context, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: SoilReportScreen(
                languageManager: lang,
                userId: 'farmer-soil-1',
                httpClient: client,
                onPickFile: () async => PlatformFile(
                  name: 'soil_report.png',
                  size: samplePngBytes.length,
                  bytes: samplePngBytes,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(
        find.text(lang.getText('Select Report', 'अहवाल निवडा')),
      );
      await tester.pumpAndSettle();

      final analyzeBtn = find.widgetWithText(
        AppPrimaryButton,
        lang.getText('Upload and Analyze', 'अपलोड करून विश्लेषण करा'),
      );
      await tester.ensureVisible(analyzeBtn);
      await tester.tap(analyzeBtn);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'SoilReportScreen parses N/P/K/pH on 200 OK and shows EN/MR timeout, network, and backend errors',
      (WidgetTester tester) async {
        final lang = LanguageManager();
        addTearDown(lang.dispose);

        // 1. Success response populates N, P, K, pH controllers cleanly
        late String capturedPath;
        late String capturedBody;
        final okClient = MockClient((request) async {
          capturedPath = request.url.path;
          capturedBody = utf8.decode(request.bodyBytes, allowMalformed: true);
          return http.Response(
            jsonEncode({
              'success': true,
              'reportId': 'rep-123',
              'userId': 'farmer-soil-1',
              'soilData': {
                'N': 32,
                'P': 18,
                'K': 210,
                'pH': 6.8,
              },
            }),
            200,
          );
        });
        await pumpAndTriggerSoilUpload(tester, lang, okClient);
        expect(capturedPath, '/upload-soil-report');
        expect(capturedBody, contains('farmer-soil-1'));
        expect(capturedBody, contains('soil_report.png'));
        expect(
          find.text('Analysis completed. Check and correct the values below.'),
          findsOneWidget,
        );
        expect(find.text('32'), findsOneWidget);
        expect(find.text('18'), findsOneWidget);
        expect(find.text('210'), findsOneWidget);
        expect(find.text('6.8'), findsOneWidget);

        // 2. TimeoutException shows localized Marathi timeout guidance
        lang.setMarathi(true);
        final timeoutClient = MockClient((request) async {
          throw TimeoutException('Timed out');
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpAndTriggerSoilUpload(tester, lang, timeoutClient);
        expect(
          find.textContaining('अपलोडची वेळ संपली'),
          findsOneWidget,
        );

        // 3. SocketException shows localized Marathi network failure message
        final netClient = MockClient((request) async {
          throw const SocketException('No internet');
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpAndTriggerSoilUpload(tester, lang, netClient);
        expect(
          find.text(
            'नेटवर्क कनेक्शन त्रुटी. कृपया इंटरनेट आणि बॅकएंड सर्व्हर तपासा.',
          ),
          findsOneWidget,
        );

        // 4. Backend 422 / 503 error detail localized cleanly
        final serverErrClient = MockClient((request) async {
          return http.Response(
            '{"detail":"Could not analyze this report. Try a clearer image."}',
            422,
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpAndTriggerSoilUpload(tester, lang, serverErrClient);
        expect(
          find.text(
            'मातीच्या अहवालाचे विश्लेषण करता आले नाही. कृपया अधिक स्पष्ट फोटो अपलोड करा.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'RecommendationScreen renders recommendations and localizes timeout, network, and backend errors',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        final lang = LanguageManager();
        String? capturedUserId;

        Map<String, dynamic> successPayload() => {
          'success': true,
          'modelUsed': 'without_N',
          'farmDetails': {
            'location': 'Chalisgaon, Jalgaon',
            'previousCrop': 'Cotton',
            'landArea': 2.5,
            'waterAvailability': 'Medium',
            'budget': 50000,
            'farmingSeason': 'Kharif',
          },
          'soilReport': {'N': null, 'P': 50, 'K': 120, 'pH': 6.8},
          'weather': {
            'temperature': 26.5,
            'humidity': 54,
            'rainfall': 0.0,
            'description': 'Clear sky',
          },
          'recommendations': [
            {'crop': 'Chickpea', 'confidence': 88.5},
          ],
        };

        // 1. Timeout in English, then retry succeeds on "Try Again"
        int callCount = 0;
        final timeoutThenSuccessClient = MockClient((request) async {
          callCount++;
          capturedUserId =
              (jsonDecode(request.body) as Map<String, dynamic>)['userId']
                  as String?;
          if (callCount == 1) {
            throw TimeoutException('Future not completed');
          }
          return http.Response(jsonEncode(successPayload()), 200);
        });

        Future<void> pumpRecommendation(
          WidgetTester tester,
          http.Client client,
        ) async {
          await tester.pumpWidget(
            LanguageScope(
              languageManager: lang,
              child: MaterialApp(
                home: RecommendationScreen(
                  languageManager: lang,
                  userId: ' farmer_123 ',
                  httpClient: client,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await pumpRecommendation(tester, timeoutThenSuccessClient);

        expect(capturedUserId, 'farmer_123');
        expect(
          find.textContaining('Recommendation request timed out.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
        expect(find.text('Chickpea'), findsOneWidget);

        // 2. Timeout in Marathi
        lang.setMarathi(true);
        final timeoutMrClient = MockClient((request) async {
          throw TimeoutException('Future not completed');
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpRecommendation(tester, timeoutMrClient);
        expect(
          find.textContaining('पीक शिफारशीची वेळ संपली.'),
          findsOneWidget,
        );

        // 3. SocketException in Marathi
        final socketErrClient = MockClient((request) async {
          throw const SocketException('No route to host');
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpRecommendation(tester, socketErrClient);
        expect(
          find.text(
            'पीक शिफारसीसाठी सर्व्हरशी संपर्क होऊ शकला नाही. कृपया पुन्हा प्रयत्न करा.',
          ),
          findsOneWidget,
        );

        // 4. Backend 503 Weather rate-limit localized in Marathi
        final rateLimitClient = MockClient((request) async {
          return http.Response(
            '{"detail":"Weather service is temporarily busy (rate limited). Please try again shortly."}',
            503,
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpRecommendation(tester, rateLimitClient);
        expect(
          find.text(
            'हवामान सेवा सध्या व्यस्त आहे. कृपया थोड्या वेळाने पुन्हा प्रयत्न करा.',
          ),
          findsOneWidget,
        );

        // 5. Backend 422 unverified soil error localized in Marathi
        final unverifiedSoilClient = MockClient((request) async {
          return http.Response(
            '{"detail":"Please verify and save soil values before recommendation."}',
            422,
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpRecommendation(tester, unverifiedSoilClient);
        expect(
          find.text(
            'शिफारसीपूर्वी कृपया मातीच्या मूल्यांची तपासणी करून ती जतन करा.',
          ),
          findsOneWidget,
        );
      },
    );

  testWidgets(
    'RegisterScreen shows success message, navigates to LoginScreen, and does not auto-login',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'success': true, 'userId': 'new-farmer-1'}),
          200,
        );
      });

      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: AnimatedBuilder(
            animation: lang,
            builder: (context, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              home: RegisterScreen(
                languageManager: lang,
                httpClient: mockClient,
              ),
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField).at(0), 'Suresh Shinde');
      await tester.enterText(find.byType(TextFormField).at(1), '9876543210');
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'suresh@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(3), 'password123');

      await tester.ensureVisible(find.byType(AppPrimaryButton));
      await tester.tap(find.byType(AppPrimaryButton));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(
        find.text('Registration successful! Please log in to continue.'),
        findsOneWidget,
      );
      expect(await AppPreferences.loadSession(), isNull);
    },
  );

  testWidgets(
    'SelectCropsScreen allows 1 to 3 crops and validates minimum 1 crop selection',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      final top3 = <Map<String, dynamic>>[
        {'crop': 'rice', 'probability': 85},
        {'crop': 'wheat', 'probability': 78},
        {'crop': 'cotton', 'probability': 64},
      ];

      List<Map<String, dynamic>>? poppedResult;

      Future<void> pumpHostAndOpenSelect(WidgetTester tester) async {
        poppedResult = null;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () async {
                        poppedResult =
                            await Navigator.push<List<Map<String, dynamic>>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SelectCropsScreen(
                              languageManager: lang,
                              recommendations: top3,
                            ),
                          ),
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await pumpHostAndOpenSelect(tester);

      // 0 selected -> shows validation message when tapping Continue
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(
        find.text('Please select at least 1 crop to continue.'),
        findsOneWidget,
      );
      expect(find.byType(SelectCropsScreen), findsOneWidget);

      // Select 1 crop -> returns only that 1 crop
      await tester.tap(find.text('Rice'));
      await tester.pump();
      expect(find.text('Selected: 1/3'), findsOneWidget);
      await tester.tap(find.text('Continue with 1 crop'));
      await tester.pumpAndSettle();
      expect(poppedResult?.length, 1);
      expect(poppedResult?.first['crop'], 'rice');

      // Select all 3 crops -> returns all 3 crops
      await pumpHostAndOpenSelect(tester);
      await tester.tap(find.text('Rice'));
      await tester.tap(find.text('Wheat'));
      await tester.tap(find.text('Cotton'));
      await tester.pump();
      expect(find.text('Selected: 3/3'), findsOneWidget);
      await tester.tap(find.text('Continue with 3 crops'));
      await tester.pumpAndSettle();
      expect(poppedResult?.length, 3);
    },
  );

  testWidgets(
    'LandAllocationScreen and CropGuidanceScreen support 1, 2, and 3 crops dynamically without unselected crops',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final lang = LanguageManager();
      addTearDown(lang.dispose);

      final allCrops = <Map<String, dynamic>>[
        {'crop': 'rice', 'probability': 85},
        {'crop': 'wheat', 'probability': 78},
        {'crop': 'cotton', 'probability': 64},
      ];
      final displayNames = ['Rice', 'Wheat', 'Cotton'];

      for (final count in [1, 2, 3]) {
        Map<String, dynamic>? savedBody;
        Map<String, dynamic>? poppedPlan;
        final selected = allCrops.take(count).toList();
        final mockClient = MockClient((request) async {
          savedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'success': true}), 200);
        });

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          LanguageScope(
            languageManager: lang,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () async {
                        poppedPlan =
                            await Navigator.push<Map<String, dynamic>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LandAllocationScreen(
                              languageManager: lang,
                              selectedCrops: selected,
                              totalLand: 6.0,
                              userId: 'farmer_1',
                              httpClient: mockClient,
                            ),
                          ),
                        );
                      },
                      child: const Text('OpenAllocation'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OpenAllocation'));
        await tester.pumpAndSettle();

        for (var i = 0; i < 3; i++) {
          expect(
            find.text(displayNames[i]),
            i < count ? findsOneWidget : findsNothing,
          );
          if (i < count) {
            await tester.enterText(find.byType(TextField).at(i), '1.5');
          }
        }
        await tester.pump();
        final expectedRemaining = (6.0 - 1.5 * count).toStringAsFixed(2);
        expect(
          find.text('Remaining unallocated: $expectedRemaining acre'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.byType(AppPrimaryButton));
        await tester.tap(find.byType(AppPrimaryButton));
        await tester.pumpAndSettle();

        final sentAllocations = savedBody?['allocations'] as List<dynamic>?;
        expect(sentAllocations?.length, count);
        expect((poppedPlan?['allocations'] as List<dynamic>?)?.length, count);
      }

      // Verify CropGuidanceScreen for 1 selected crop does not render unselected crops
      final guidanceClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'plan': {
              'totalLand': 4.0,
              'allocations': [
                {'crop': 'rice', 'landArea': 2.5},
              ],
            },
          }),
          200,
        );
      });

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        LanguageScope(
          languageManager: lang,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: CropGuidanceScreen(
              languageManager: lang,
              userId: 'farmer_1',
              httpClient: guidanceClient,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rice'), findsOneWidget);
      expect(find.text('Wheat'), findsNothing);
      expect(find.text('Cotton'), findsNothing);
    },
  );
}
