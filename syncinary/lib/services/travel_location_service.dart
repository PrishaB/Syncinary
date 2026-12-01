import '../models/schedule.dart';
import '../models/trip_location.dart';
import 'airport_service.dart';
import 'place_service.dart';

/// Resolves travel locations before saving an itinerary item. A failed lookup
/// must not prevent saving the trip, or invent a pin for an ambiguous place.
class TravelLocationService {
  TravelLocationService({PlaceService? places, AirportService? airports})
    : _places = places ?? PlaceService(),
      _airports = airports ?? AirportService(),
      _ownsPlaces = places == null,
      _ownsAirports = airports == null;

  final PlaceService _places;
  final AirportService _airports;
  final bool _ownsPlaces;
  final bool _ownsAirports;

  TripLocation? _coordinates(Map data, String name, String address) {
    final coordinates = data['gps_coordinates'] ?? data;
    if (coordinates is! Map) return null;
    return TripLocation.fromMap({
      ...coordinates,
      'name': name,
      'address': address,
    });
  }

  Future<TripLocation?> _airport(String code) async {
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) return null;
    final results = await _airports.search(code);
    return results.airports.where((a) => a.code == code).firstOrNull?.location;
  }

  Future<TripLocation?> _place(String query, String name) async {
    if (query.trim().length < 2) return null;
    final results = await _places.search(query);
    if (results.length == 1) return results.single;
    final matches = results
        .where(
          (place) =>
              place.name.trim().toLowerCase() == name.trim().toLowerCase(),
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  /// Pin a connecting flight at its final arrival airport, including returns.
  Future<TripLocation?> flight(Map<String, dynamic> offer) async {
    try {
      final flights = offer['flights'];
      if (flights is! List || flights.isEmpty || flights.last is! Map) {
        return null;
      }
      final arrival = flights.last['arrival_airport'];
      if (arrival is! Map) return null;
      final name =
          arrival['name']?.toString() ?? arrival['id']?.toString() ?? '';
      final embedded = _coordinates(arrival, name, '');
      if (embedded != null) return embedded;
      final airport = await _airport(
        arrival['id']?.toString().toUpperCase() ?? '',
      );
      if (airport != null) return airport;
      if (name.length <= 3) return null;
      return await _place(name, name);
    } catch (_) {
      return null;
    }
  }

  Future<TripLocation?> hotel(
    Map<String, dynamic> hotel, {
    String destination = '',
  }) async {
    final name = hotel['name']?.toString() ?? '';
    final address = hotel['address']?.toString() ?? '';
    final embedded = _coordinates(hotel, name, address);
    if (embedded != null) return embedded;
    try {
      if (name.trim().isEmpty) return null;
      return await _place(
        [
          name,
          address.isNotEmpty ? address : destination,
        ].where((part) => part.trim().isNotEmpty).join(', '),
        name,
      );
    } catch (_) {
      return null;
    }
  }

  Future<TripLocation?> manual({
    required ScheduleItemType type,
    required String title,
    String details = '',
  }) async {
    if (type == ScheduleItemType.activity) return null;
    if (type == ScheduleItemType.hotel) {
      return hotel({'name': title}, destination: details);
    }
    // Use an explicit route, not an airline designator or a flight number.
    final route = RegExp(
      r'\b[A-Z]{3}\s*(?:→|->|\bto\b|–|-)\s*([A-Z]{3})\b',
      caseSensitive: false,
    ).firstMatch('$title $details');
    if (route == null) return null;
    try {
      return await _airport(route.group(1)!.toUpperCase());
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    if (_ownsPlaces) _places.dispose();
    if (_ownsAirports) _airports.dispose();
  }
}
