import 'dart:async';

import 'package:flutter/material.dart';
import 'l10n/app_translations.dart';
import 'services/app_preferences.dart';

class LanguageManager extends ChangeNotifier {
  bool isMarathi = false;

  Future<void> loadSavedLanguage() async {
    final saved = await AppPreferences.loadIsMarathi();
    if (isMarathi == saved) return;
    isMarathi = saved;
    notifyListeners();
  }

  void toggleLanguage() {
    isMarathi = !isMarathi;
    notifyListeners();
    unawaited(AppPreferences.saveIsMarathi(isMarathi));
  }

  void setMarathi(bool value) {
    if (isMarathi == value) return;
    isMarathi = value;
    notifyListeners();
    unawaited(AppPreferences.saveIsMarathi(isMarathi));
  }

  String getText(String english, String marathi) {
    return isMarathi ? marathi : english;
  }

  String cropName(String raw) => AppTranslations.cropName(raw, isMarathi);

  String season(String raw) => AppTranslations.season(raw, isMarathi);

  String waterLevel(String raw) => AppTranslations.waterLevel(raw, isMarathi);

  String weatherDescription(String raw) =>
      AppTranslations.weatherDescription(raw, isMarathi);

  String growthStage(String raw) => AppTranslations.growthStage(raw, isMarathi);

  String district(String raw) => AppTranslations.district(raw, isMarathi);

  String taluka(String raw) => AppTranslations.taluka(raw, isMarathi);

  String location(String raw) => AppTranslations.location(raw, isMarathi);
}

/// Provides reactive access to [LanguageManager] across all routes and nested tabs.
class LanguageScope extends InheritedNotifier<LanguageManager> {
  const LanguageScope({
    super.key,
    required LanguageManager languageManager,
    required super.child,
  }) : super(notifier: languageManager);

  static LanguageManager of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<LanguageScope>();
    assert(scope != null, 'LanguageScope not found in widget tree.');
    return scope!.notifier!;
  }
}
