import '../language_manager.dart';

/// Shared normalization and field validation helpers for authentication forms.
class AuthValidators {
  AuthValidators._();

  static final RegExp _emailPattern = RegExp(
    r'^[\w.+-]+@([\w-]+\.)+[\w-]{2,}$',
  );
  static final RegExp _mobilePattern = RegExp(r'^[0-9]{10}$');
  static final RegExp _digitsOnlyPattern = RegExp(r'^\d+$');

  static String normalizeEmail(String raw) => raw.trim().toLowerCase();

  static String? validateName(String? value, LanguageManager lang) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return lang.getText(
        'Please enter your full name',
        'कृपया पूर्ण नाव टाका',
      );
    }
    if (trimmed.length < 3 || _digitsOnlyPattern.hasMatch(trimmed)) {
      return lang.getText(
        'Please enter a valid name (at least 3 characters)',
        'कृपया योग्य नाव टाका (किमान 3 अक्षरे)',
      );
    }
    return null;
  }

  static String? validateMobile(String? value, LanguageManager lang) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return lang.getText(
        'Please enter your mobile number',
        'कृपया मोबाईल नंबर टाका',
      );
    }
    if (!_mobilePattern.hasMatch(trimmed)) {
      return lang.getText(
        'Mobile number must be 10 digits',
        'मोबाईल नंबर 10 अंकी असावा',
      );
    }
    return null;
  }

  static String? validateEmail(String? value, LanguageManager lang) {
    final normalized = normalizeEmail(value ?? '');
    if (normalized.isEmpty) {
      return lang.getText(
        'Please enter your email',
        'कृपया ई-मेल टाका',
      );
    }
    if (!_emailPattern.hasMatch(normalized)) {
      return lang.getText(
        'Please enter a valid email address',
        'कृपया योग्य ई-मेल टाका',
      );
    }
    return null;
  }

  static String? validatePassword(
    String? value,
    LanguageManager lang, {
    bool isRegistration = false,
  }) {
    if (value == null || value.isEmpty) {
      return isRegistration
          ? lang.getText('Please enter a password', 'कृपया पासवर्ड टाका')
          : lang.getText('Please enter your password', 'कृपया पासवर्ड टाका');
    }
    if (value.trim().isEmpty) {
      return lang.getText(
        'Password cannot contain only spaces',
        'पासवर्डमध्ये फक्त रिकाम्या जागा असू शकत नाहीत',
      );
    }
    if (value.length < 6) {
      return lang.getText(
        'Password must be at least 6 characters',
        'पासवर्ड किमान 6 अक्षरांचा असावा',
      );
    }
    return null;
  }
}
