import 'package:shared_preferences/shared_preferences.dart';

/// Persisted farmer session metadata (never stores passwords).
class UserSession {
  final String userId;
  final String userName;
  final String userEmail;

  const UserSession({
    required this.userId,
    required this.userName,
    required this.userEmail,
  });
}

/// Manages local persistence for app language and logged-in farmer session.
class AppPreferences {
  AppPreferences._();

  static const String keyIsMarathi = 'is_marathi';
  static const String keyUserId = 'session_user_id';
  static const String keyUserName = 'session_user_name';
  static const String keyUserEmail = 'session_user_email';

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> loadIsMarathi() async {
    final prefs = await _prefs();
    return prefs?.getBool(keyIsMarathi) ?? false;
  }

  static Future<void> saveIsMarathi(bool isMarathi) async {
    final prefs = await _prefs();
    if (prefs == null) return;
    await prefs.setBool(keyIsMarathi, isMarathi);
  }

  static Future<UserSession?> loadSession() async {
    final prefs = await _prefs();
    if (prefs == null) return null;

    final userId = (prefs.getString(keyUserId) ?? '').trim();
    if (userId.isEmpty) return null;

    return UserSession(
      userId: userId,
      userName: prefs.getString(keyUserName) ?? '',
      userEmail: prefs.getString(keyUserEmail) ?? '',
    );
  }

  static Future<void> saveSession({
    required String userId,
    required String userName,
    required String userEmail,
  }) async {
    final cleanId = userId.trim();
    if (cleanId.isEmpty) return;

    final prefs = await _prefs();
    if (prefs == null) return;

    await prefs.setString(keyUserId, cleanId);
    await prefs.setString(keyUserName, userName.trim());
    await prefs.setString(keyUserEmail, userEmail.trim());
  }

  /// Clears only login session keys while keeping the selected app language.
  static Future<void> clearSession() async {
    final prefs = await _prefs();
    if (prefs == null) return;

    await prefs.remove(keyUserId);
    await prefs.remove(keyUserName);
    await prefs.remove(keyUserEmail);
  }
}
