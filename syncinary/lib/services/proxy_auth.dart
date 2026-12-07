/// Where proxy requests get the signed-in user's Firebase ID token.
typedef IdTokenSource = Future<String?> Function();

/// Adds `Authorization: Bearer <Firebase ID token>` to proxy requests.
///
/// The proxy's search routes spend the team's paid SerpApi and Google quota,
/// so they only answer signed-in users (#155). This file imports no Firebase
/// package, so the services that use it still run under plain `dart test`;
/// `main.dart` sets [idToken] to read the current Firebase user at startup.
class ProxyAuth {
  ProxyAuth._();

  static IdTokenSource idToken = _noToken;

  static Future<String?> _noToken() async => null;

  /// Restores the default of sending no token. For tests.
  static void reset() => idToken = _noToken;

  /// Headers for a proxy request: the bearer token, or none when signed out.
  static Future<Map<String, String>> headers() async {
    final token = await idToken();
    if (token == null || token.isEmpty) return const {};
    return {'Authorization': 'Bearer $token'};
  }
}
