import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncinary/services/airport_service.dart';
import 'package:syncinary/services/hotel_place_service.dart';
import 'package:syncinary/services/search_location_service.dart';

void main() {
  test(
    '[202-2] flights resolve the final arrival airport, including return legs',
    () async {
      final queries = <String>[];
      final airports = AirportService(
        client: MockClient((request) async {
          final code = request.url.queryParameters['q']!;
          queries.add(code);
          return http.Response(
            jsonEncode({
              'source': 'OurAirports',
              'airports': [
                {
                  'code': code,
                  'name': '$code Airport',
                  'address': 'City',
                  'latitude': 40,
                  'longitude': -73,
                },
              ],
            }),
            200,
          );
        }),
      );
      final service = SearchLocationService(airports: airports);
      addTearDown(service.dispose);
      addTearDown(airports.dispose);
      for (final destination in ['SFO', 'ORD']) {
        final location = await service.flightArrival({
          'flights': [
            {
              'arrival_airport': {'id': 'DEN'},
            },
            {
              'arrival_airport': {'id': destination},
            },
          ],
        });
        expect(location.name, '$destination Airport');
        expect(location.latitude, 40);
      }
      expect(queries, ['SFO', 'ORD']);
    },
  );

  test(
    '[202-2] hotel result coordinates bypass lookups, including zero coordinates',
    () async {
      final hotels = HotelPlaceService(
        client: MockClient((_) async => throw StateError('No lookup expected')),
      );
      final service = SearchLocationService(hotels: hotels);
      addTearDown(service.dispose);
      addTearDown(hotels.dispose);
      final location = await service.hotel({
        'name': 'Hotel',
        'address': 'Address',
        'gps_coordinates': {'latitude': 0, 'longitude': 0},
      }, 'Destination');
      expect(location.name, 'Hotel');
      expect(location.address, 'Address');
      expect(location.latitude, 0);
      expect(location.longitude, 0);
    },
  );

  test(
    '[202-2] missing or invalid hotel coordinates use a unique Google name match',
    () async {
      final hotels = HotelPlaceService(
        client: MockClient((request) async {
          expect(request.url.path, '/hotel-places');
          expect(request.url.queryParameters['q'], 'Grand Hotel, Paris');
          return http.Response(
            jsonEncode({
              'hotels': [
                {'name': 'Unrelated', 'latitude': 1, 'longitude': 1},
                {
                  'name': 'Grand Hotel',
                  'address': 'Paris',
                  'latitude': 48.86,
                  'longitude': 2.34,
                },
              ],
            }),
            200,
          );
        }),
      );
      final service = SearchLocationService(hotels: hotels);
      addTearDown(service.dispose);
      addTearDown(hotels.dispose);
      final result = await service.hotel({
        'name': 'Grand Hotel',
        'gps_coordinates': {'latitude': 100, 'longitude': 0},
      }, 'Paris');
      expect(result.latitude, 48.86);
    },
  );

  test(
    '[202-2] ambiguous, unrelated and unavailable hotel locations fail rather than guessing',
    () async {
      for (final response in [
        http.Response('{"hotels":[]}', 200),
        http.Response(
          '{"hotels":[{"name":"Wrong","latitude":1,"longitude":1}]}',
          200,
        ),
        http.Response(
          jsonEncode({
            'hotels': [
              {'name': 'Hotel', 'latitude': 1, 'longitude': 1},
              {'name': 'Hotel', 'latitude': 2, 'longitude': 2},
            ],
          }),
          200,
        ),
        http.Response('{}', 503),
      ]) {
        final hotels = HotelPlaceService(
          client: MockClient((_) async => response),
        );
        final service = SearchLocationService(hotels: hotels);
        await expectLater(
          service.hotel({'name': 'Hotel'}, 'Paris'),
          throwsException,
        );
        service.dispose();
        hotels.dispose();
      }
    },
  );

  test('[202-2] invalid airport data cannot produce a map location', () async {
    final airports = AirportService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'source': 'OurAirports',
            'airports': [
              {
                'code': 'ORD',
                'name': 'Airport',
                'address': '',
                'latitude': 91,
                'longitude': 0,
              },
            ],
          }),
          200,
        ),
      ),
    );
    final service = SearchLocationService(airports: airports);
    addTearDown(service.dispose);
    addTearDown(airports.dispose);
    await expectLater(
      service.flightArrival({
        'flights': [
          {
            'arrival_airport': {'id': 'ORD'},
          },
        ],
      }),
      throwsException,
    );
    await expectLater(service.flightArrival({'flights': []}), throwsException);
  });
}
