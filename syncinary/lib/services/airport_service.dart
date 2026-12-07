import 'dart:convert';
import 'package:http/http.dart' as http;
import 'proxy_auth.dart';
import '../models/trip_location.dart';

class Airport {
  const Airport({
    required this.code,
    required this.name,
    required this.address,
    this.attributions = const [],
    this.location,
  });

  final String code;
  final String name;
  final String address;
  final List<String> attributions;
  final TripLocation? location;
  String get label => '$name ($code)';
}

class AirportSuggestions {
  const AirportSuggestions(this.airports, this.source);
  final List<Airport> airports;
  final String source;
}

class AirportService {
  AirportService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _proxyUrl = String.fromEnvironment(
    'PROXY_URL',
    defaultValue: 'http://localhost:3000',
  );

  Future<AirportSuggestions> search(String query) async {
    final uri = Uri.parse(
      '$_proxyUrl/airports',
    ).replace(queryParameters: {'q': query});
    final response = await _client
        .get(uri, headers: await ProxyAuth.headers())
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Airport suggestions unavailable');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final airports = (data['airports'] as List).map((raw) {
      final code = raw['code'] as String;
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
        throw const FormatException('Invalid airport code');
      }
      return Airport(
        code: code,
        name: raw['name'] as String,
        address: raw['address'] as String,
        location: TripLocation.fromMap(raw),
        attributions: (raw['attributions'] as List? ?? [])
            .map((a) => a['provider'] as String? ?? '')
            .where((a) => a.isNotEmpty)
            .toList(),
      );
    }).toList();
    return AirportSuggestions(airports, data['source'] as String);
  }

  void dispose() => _client.close();
}
