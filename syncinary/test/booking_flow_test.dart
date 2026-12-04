import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncinary/pages/amadeus_service.dart';
import 'package:syncinary/pages/flight_search.dart';
import 'package:syncinary/pages/hotel_search.dart';
import 'package:syncinary/pages/itinerary_builder.dart';
import 'package:syncinary/theme/app_theme.dart';
import 'package:syncinary/widgets/airport_search_field.dart';

Map<String, dynamic> _flight({bool returning = false}) => {
  'flights': [
    {
      'airline': 'Test Airline',
      'departure_airport': {
        'id': returning ? 'SFO' : 'ORD',
        'time': returning ? '2027-01-12 08:00' : '2027-01-10 08:00',
      },
      'arrival_airport': {
        'id': returning ? 'ORD' : 'SFO',
        'time': returning ? '2027-01-12 11:00' : '2027-01-10 11:00',
      },
    },
  ],
  'price': 300,
  'total_duration': 180,
  'departure_token': 'outbound-token',
  'booking_token': returning ? 'return-token' : 'one-way-token',
};

class _SearchService extends AmadeusService {
  String? hotelLocation;
  int? hotelAdults;
  String? checkIn;
  String? checkOut;
  String? departureToken;
  String? bookingToken;
  List<dynamic> bookingOptions = [
    {
      'book_with': 'Test provider',
      'price': 300,
      'booking_request': {'url': 'https://example.com/booking'},
    },
  ];

  @override
  Future<List<dynamic>> searchHotels({
    required String location,
    required String checkInDate,
    required String checkOutDate,
    int adults = 1,
  }) async {
    hotelLocation = location;
    hotelAdults = adults;
    checkIn = checkInDate;
    checkOut = checkOutDate;
    return [
      {'name': 'Test Hotel'},
    ];
  }

  @override
  Future<List<dynamic>> searchReturnFlights({
    required String origin,
    required String destination,
    required String departureDate,
    required String returnDate,
    required String departureToken,
    int adults = 1,
  }) async {
    this.departureToken = departureToken;
    return [_flight(returning: true)];
  }

  @override
  Future<List<dynamic>> getBookingOptions({
    required String origin,
    required String destination,
    required String departureDate,
    required String bookingToken,
    int adults = 1,
    String? returnDate,
  }) async {
    this.bookingToken = bookingToken;
    return bookingOptions;
  }
}

Widget _wrap(Widget child) => MaterialApp(theme: buildAppTheme(), home: child);

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    '[201-1] Hotel search asks only for destination, stay dates and adults',
    (tester) async {
      final service = _SearchService();
      await tester.pumpWidget(
        _wrap(
          itinerary_builder(
            initialSearchType: SearchType.hotels,
            service: service,
          ),
        ),
      );
      expect(find.byType(AirportSearchField), findsNothing);
      await _tap(tester, 'Continue');
      expect(
        find.text('Enter a city or destination for your stay.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('hotel-destination')),
        '  Chicago  ',
      );
      await _tap(tester, 'Continue');
      await _tap(tester, 'Choose check-in date');
      await _tap(tester, 'OK');
      await _tap(tester, 'Continue');
      expect(find.text('Choose a check-out date.'), findsOneWidget);
      await _tap(tester, 'Choose check-out date');
      await _tap(tester, 'OK');
      await _tap(tester, 'Continue');
      expect(find.text('Chicago'), findsOneWidget);
      expect(find.text('1 adult'), findsOneWidget);
      await _tap(tester, 'Search Hotels');

      expect(find.byType(HotelSearch), findsOneWidget);
      expect(service.hotelLocation, 'Chicago');
      expect(service.hotelAdults, 1);
      expect(service.checkIn, isNotNull);
      expect(service.checkOut, isNotNull);
      expect(
        find.textContaining('nothing is booked or added automatically'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '[201-1] Search type changes preserve input and one-way remains selectable',
    (tester) async {
      await tester.pumpWidget(
        _wrap(const itinerary_builder(initialSearchType: SearchType.hotels)),
      );
      await tester.enterText(
        find.byKey(const ValueKey('hotel-destination')),
        'Paris',
      );
      await _tap(tester, 'Flights');
      expect(find.byType(AirportSearchField), findsNWidgets(2));
      await _tap(tester, 'Hotels');
      expect(find.text('Paris'), findsOneWidget);
      await _tap(tester, 'Flights');
      await _tap(tester, '2. Dates');
      await _tap(tester, 'Choose departure date');
      await _tap(tester, 'OK');
      await _tap(tester, 'Return date (optional)');
      await _tap(tester, 'OK');
      await _tap(tester, 'Use one-way flight instead');
      await _tap(tester, 'Continue');
      expect(find.textContaining('One-way'), findsOneWidget);
      await _tap(tester, 'Search Flights');
      expect(
        find.text(
          'Select a departure and arrival airport from the suggestions.',
        ),
        findsOneWidget,
      );
      expect(find.byType(AirportSearchField), findsNWidgets(2));
    },
  );

  testWidgets(
    '[101-4] Booking options do not save until Add to itinerary is chosen',
    (tester) async {
      final service = _SearchService();
      final saved = <Map<String, dynamic>>[];
      final offer = _flight();
      await tester.pumpWidget(
        _wrap(
          flight_search(
            title: 'Flight Results',
            initialResults: [offer],
            origin: 'ORD',
            destination: 'SFO',
            departureDate: '2027-01-10',
            service: service,
            onFlightSelected: (flight) async => saved.add(flight),
          ),
        ),
      );

      await _tap(tester, 'View booking options');
      expect(service.bookingToken, 'one-way-token');
      expect(saved, isEmpty);
      expect(find.text('Book with a provider'), findsOneWidget);
      expect(find.text('Test provider'), findsOneWidget);
      await _tap(tester, 'Add to itinerary');
      expect(saved, [offer]);
      expect(find.text('Book with a provider'), findsNothing);
    },
  );

  testWidgets(
    '[101-4] Round-trip flow keeps saving each leg separate from booking',
    (tester) async {
      final service = _SearchService()..bookingOptions = [];
      final saved = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        _wrap(
          flight_search(
            title: 'Select Outbound Flight',
            initialResults: [_flight()],
            origin: 'ORD',
            destination: 'SFO',
            departureDate: '2027-01-10',
            returnDate: '2027-01-12',
            suggestFlight: true,
            service: service,
            onFlightSelected: (flight) async => saved.add(flight),
          ),
        ),
      );

      await _tap(tester, 'Suggest outbound to itinerary');
      expect(saved, [_flight()]);
      expect(service.departureToken, isNull);
      await _tap(tester, 'Choose return flight');
      expect(service.departureToken, 'outbound-token');
      expect(find.text('Select Return Flight'), findsOneWidget);
      await _tap(tester, 'View booking options');
      expect(service.bookingToken, 'return-token');
      expect(saved.length, 1);
      expect(
        find.textContaining('No booking options are available'),
        findsOneWidget,
      );
      await _tap(tester, 'Suggest return to itinerary');
      expect(saved, [_flight(), _flight(returning: true)]);
      expect(tester.takeException(), isNull);
    },
  );
}
