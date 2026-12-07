import 'dart:convert';
import 'package:http/http.dart' as http;
import 'proxy_auth.dart';

class CityService {
  CityService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _proxyUrl = String.fromEnvironment(
    'PROXY_URL',
    defaultValue: 'http://localhost:3000',
  );

  Future<List<String>> search(String query) async {
    final response = await _client
        .get(
          Uri.parse(
            '$_proxyUrl/cities',
          ).replace(queryParameters: {'q': query.trim()}),
          headers: await ProxyAuth.headers(),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('City suggestions unavailable');
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['cities'] is! List) {
      throw const FormatException('Invalid city suggestions');
    }
    return (data['cities'] as List)
        .whereType<String>()
        .map((city) => city.trim())
        .where((city) => city.isNotEmpty)
        .toSet()
        .toList();
  }

  void dispose() => _client.close();
}
