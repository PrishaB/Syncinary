import '../models/trip_location.dart';
import 'airport_service.dart';
import 'hotel_place_service.dart';

/// Resolves the actual selected property or final arrival airport, never a
/// destination city's centre or an arbitrary first search result.
class SearchLocationService {
  SearchLocationService({AirportService? airports, HotelPlaceService? hotels})
    : _airports = airports ?? AirportService(),
      _hotels = hotels ?? HotelPlaceService(),
      _ownsAirports = airports == null,
      _ownsHotels = hotels == null;

  final AirportService _airports;
  final HotelPlaceService _hotels;
  final bool _ownsAirports;
  final bool _ownsHotels;

  TripLocation? _coordinates(Map data) {
    final gps = data['gps_coordinates'];
    if (gps is! Map) return null;
    return TripLocation.fromMap({
      ...gps,
      'name': data['name'] ?? '',
      'address': data['address'] ?? '',
    });
  }

  Future<TripLocation> flightArrival(Map<String, dynamic> offer) async {
    final flights = offer['flights'];
    final last = flights is List && flights.isNotEmpty ? flights.last : null;
    final arrival = last is Map ? last['arrival_airport'] : null;
    if (arrival is! Map) throw Exception('Flight arrival airport is missing.');
    final coordinates = _coordinates(arrival);
    if (coordinates != null) return coordinates;
    final code = arrival['id']?.toString().trim().toUpperCase() ?? '';
    if (RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
      final results = await _airports.search(code);
      for (final airport in results.airports) {
        if (airport.code == code && airport.location != null) {
          return airport.location!;
        }
      }
    }
    throw Exception('Could not locate the arrival airport. Please try again.');
  }

  Future<TripLocation> hotel(
    Map<String, dynamic> hotel,
    String destination,
  ) async {
    final coordinates = _coordinates(hotel);
    if (coordinates != null) return coordinates;
    final name = hotel['name']?.toString().trim() ?? '';
    if (name.isEmpty) throw Exception('Hotel name is missing.');
    final address = hotel['address']?.toString().trim() ?? '';
    final query = '$name, ${address.isNotEmpty ? address : destination}';
    final results = await _hotels.search(query);
    String normalize(String text) => text.toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]', unicode: true),
      '',
    );
    final matches = results
        .where((p) => normalize(p.location.name) == normalize(name))
        .toList();
    if (matches.length == 1) return matches.single.location;
    throw Exception(
      'Could not confirm this hotel’s location. Please try again.',
    );
  }

  void dispose() {
    if (_ownsAirports) _airports.dispose();
    if (_ownsHotels) _hotels.dispose();
  }
}
