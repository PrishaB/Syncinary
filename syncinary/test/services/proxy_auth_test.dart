import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncinary/pages/amadeus_service.dart';
import 'package:syncinary/services/airport_service.dart';
import 'package:syncinary/services/city_service.dart';
import 'package:syncinary/services/hotel_place_service.dart';
import 'package:syncinary/services/place_service.dart';
import 'package:syncinary/services/proxy_auth.dart';

/// Answers every proxy route with an empty result and records the
/// Authorization header each request carried, by path.
MockClient _recorder(Map<String, String?> seen) => MockClient((request) async {
  seen[request.url.path] = request.headers['Authorization'];
  final body = switch (request.url.path) {
    '/airports' => {'airports': [], 'source': 'test'},
    '/cities' => {'cities': []},
    '/hotel-places' => {'hotels': []},
    '/places' => {'places': []},
    _ => [],
  };
  return http.Response(jsonEncode(body), 200);
});

/// Calls every proxy search route once through the app's services.
Future<void> _searchEverything(http.Client client) async {
  await AirportService(client: client).search('IND');
  await CityService(client: client).search('Paris');
  await HotelPlaceService(client: client).search('Hilton');
  await PlaceService(client: client).search('Louvre');
  // AmadeusService uses the top-level http functions, which honor runWithClient.
  await http.runWithClient(() async {
    final flights = AmadeusService();
    await flights.searchFlights(
      origin: 'IND',
      destination: 'SFO',
      departureDate: '2026-12-10',
    );
    await flights.searchReturnFlights(
      origin: 'IND',
      destination: 'SFO',
      departureDate: '2026-12-10',
      returnDate: '2026-12-12',
      departureToken: 'd',
    );
    await flights.getBookingOptions(
      origin: 'IND',
      destination: 'SFO',
      departureDate: '2026-12-10',
      bookingToken: 'b',
    );
    await flights.searchHotels(
      location: 'Paris',
      checkInDate: '2026-12-10',
      checkOutDate: '2026-12-12',
    );
  }, () => client);
}

const _paths = [
  '/airports',
  '/cities',
  '/hotel-places',
  '/places',
  '/flights',
  '/flights/return',
  '/flights/booking',
  '/hotels',
];

void main() {
  tearDown(ProxyAuth.reset);

  test(
    '[502-7] every proxy search sends the signed-in user\'s ID token',
    () async {
      var calls = 0;
      ProxyAuth.idToken = () async {
        calls++;
        return 'id-token-123';
      };
      final seen = <String, String?>{};
      await _searchEverything(_recorder(seen));
      expect(seen.keys, unorderedEquals(_paths));
      for (final path in _paths) {
        expect(seen[path], 'Bearer id-token-123', reason: path);
      }
      // A fresh token per request, so an expired one is refreshed by Firebase.
      expect(calls, _paths.length);
    },
  );

  test('[502-7] signed out, requests carry no Authorization header', () async {
    for (final token in [null, '']) {
      ProxyAuth.idToken = () async => token;
      final seen = <String, String?>{};
      await _searchEverything(_recorder(seen));
      expect(seen.keys, unorderedEquals(_paths));
      expect(seen.values, everyElement(isNull), reason: 'token: $token');
    }
  });

  test('[502-7] a rejected token surfaces as a failed search', () async {
    ProxyAuth.idToken = () async => 'expired';
    final client = MockClient(
      (_) async => http.Response('{"error":"unauthenticated"}', 401),
    );
    await expectLater(
      PlaceService(client: client).search('Louvre'),
      throwsA(anything),
    );
    await expectLater(
      http.runWithClient(
        () => AmadeusService().searchFlights(
          origin: 'IND',
          destination: 'SFO',
          departureDate: '2026-12-10',
        ),
        () => client,
      ),
      throwsException,
    );
  });
}
