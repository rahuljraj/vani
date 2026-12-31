// lib/core/login_config.dart
//
// Where login goes. The values come in when the app is built:
//   flutter build apk --dart-define-from-file=login.json
// See docs/login-setup.md. Without all four, the app has no login at all and
// everything else works as before. None of them is a secret: anyone can read
// them out of the app. A secret key is refused below.

class LoginConfig {
  const LoginConfig({
    required this.apiUrl,
    required this.supabaseUrl,
    required this.supabaseKey,
    required this.googleClientId,
  });

  static const fromBuild = LoginConfig(
    apiUrl: String.fromEnvironment('VANI_API_URL'),
    supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
    supabaseKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    googleClientId: String.fromEnvironment('GOOGLE_WEB_CLIENT_ID'),
  );

  /// VANI's own server, such as https://api.example.com
  final String apiUrl;
  final String supabaseUrl, supabaseKey;

  /// The "Web application" client ID, not the Android one.
  final String googleClientId;

  bool get isComplete =>
      _isHttps(apiUrl) &&
      _isHttps(supabaseUrl) &&
      supabaseKey.startsWith('sb_publishable_') &&
      googleClientId.endsWith('.apps.googleusercontent.com');

  /// Only the address of a server: https, and no path, login or query.
  static bool _isHttps(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.isScheme('https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  Uri api(String path) => Uri.parse(apiUrl).replace(path: '/app/v1$path');

  Uri auth(String path, Map<String, String> query) => Uri.parse(supabaseUrl)
      .replace(path: '/auth/v1$path', queryParameters: query);
}
