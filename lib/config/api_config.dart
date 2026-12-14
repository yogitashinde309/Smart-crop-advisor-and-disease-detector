/// Centralized backend API configuration.
///
/// Defaults to `http://127.0.0.1:8002` for Chrome/laptop testing.
/// For physical Android phone testing over Wi-Fi, pass your PC's LAN IP via:
/// `flutter run --dart-define=API_BASE_URL=http://<PC_LAN_IP>:8002`
class ApiConfig {
  ApiConfig._();

  static const String defaultBaseUrl = 'http://127.0.0.1:8002';
  static const String _envBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: defaultBaseUrl,
  );

  static String resolveBaseUrl(String configuredUrl) {
    final trimmed = configuredUrl.trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String get baseUrl => resolveBaseUrl(_envBaseUrl);

  static Uri uri(String path, [Map<String, String>? queryParameters]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse(
      '$baseUrl$normalizedPath',
    ).replace(queryParameters: queryParameters);
  }
}
