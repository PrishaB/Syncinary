import 'dart:convert';
import 'package:http/http.dart' as http;
import 'proxy_auth.dart';
import '../models/trip_location.dart';

class HotelPlace {
  const HotelPlace({required this.location, this.attributions = const []});

  final TripLocation location;
  final List<String> attributions;
  String get searchQuery => [
    location.name,
    location.address,
  ].where((value) => value.isNotEmpty).join(', ');
}

class HotelPlaceService {
  HotelPlaceService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _proxyUrl = String.fromEnvironment(
    'PROXY_URL',
    defaultValue: 'http://localhost:3000',
  );

  Future<List<HotelPlace>> search(String query) async {
    final response = await _client
        .get(
          Uri.parse(
            '$_proxyUrl/hotel-places',
          ).replace(queryParameters: {'q': query.trim()}),
          headers: await ProxyAuth.headers(),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Hotel suggestions unavailable');
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['hotels'] is! List) {
      throw const FormatException('Invalid hotel suggestions');
    }
    final hotels = <HotelPlace>[];
    for (final raw in data['hotels'] as List) {
      final location = TripLocation.fromMap(raw);
      if (location == null || location.name.trim().isEmpty) continue;
      hotels.add(
        HotelPlace(
          location: location,
          attributions: raw['attributions'] is List
              ? (raw['attributions'] as List).whereType<String>().toList()
              : const [],
        ),
      );
    }
    return hotels;
  }

  void dispose() => _client.close();
}
