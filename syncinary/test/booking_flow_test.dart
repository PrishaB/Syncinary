import 'dart:async';
import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncinary/models/group.dart';
import 'package:syncinary/pages/amadeus_service.dart';
import 'package:syncinary/pages/flight_search.dart';
import 'package:syncinary/pages/hotel_search.dart';
import 'package:syncinary/pages/itinerary_builder.dart';
import 'package:syncinary/pages/schedule_builder_page.dart';
import 'package:syncinary/pages/trip_map_page.dart';
import 'package:syncinary/services/airport_service.dart';
import 'package:syncinary/services/city_service.dart';
import 'package:syncinary/services/search_location_service.dart';
import 'package:syncinary/models/schedule.dart';
import 'package:syncinary/services/recommendation_service.dart';
import 'package:syncinary/services/schedule_service.dart';
import 'package:syncinary/services/expense_service.dart';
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
  List<dynamic> hotelResults = [
    {
      'name': 'Test Hotel',
      'gps_coordinates': {'latitude': 41.88, 'longitude': -87.63},
      'address': 'Chicago',
      'rate_per_night': {'lowest': '\$150'},
    },
  ];
  String? hotelLocation;
  int? hotelAdults;
  String? checkIn;
  String? checkOut;
  String? departureToken;
  String? bookingToken;
  bool failReturnSearch = false;
  List<dynamic> bookingOptions = [
    {
      'book_with': 'Test provider',
      'price': 300,
      'booking_request': {'url': 'https://example.com/booking'},
    },
  ];

  @override
  Future<List<dynamic>> searchFlights({
    required String origin,
    required String destination,
    required String departureDate,
    int adults = 1,
    String? returnDate,
  }) async => [_flight()];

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
    return hotelResults;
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
    if (failReturnSearch) throw Exception('Return search failed');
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

class _OfflineTiles extends TileProvider {
  @override
  ImageProvider getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
}

Future<void> _verifyMap(WidgetTester tester, ScheduleService service) async {
  final planner = tester.widget<ScheduleBuilderPage>(
    find.byType(ScheduleBuilderPage),
  );
  final context = tester.element(find.byType(ScheduleBuilderPage));
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TripMapPage(
        group: planner.group,
        service: service,
        tileProvider: _OfflineTiles(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final items = await service.itemsStream('trip').first;
  for (final item in items) {
    expect(find.byKey(ValueKey('marker-${item.id}')), findsOneWidget);
  }
  await tester.pageBack();
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

late FakeFirebaseFirestore bookingFirestore;

Future<({ScheduleService service, State plannerState})> _openPlanner(
  WidgetTester tester,
  AmadeusService searchService, {
  GroupRole role = GroupRole.admin,
  SearchLocationService? locations,
}) async {
  final service = ScheduleService(
    firestore: bookingFirestore = FakeFirebaseFirestore(),
    auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'me')),
  );
  await bookingFirestore.collection('groups').doc('trip').set({
    'memberIds': ['me', 'friend'],
    'members': {
      'me': {'username': 'Me', 'role': role.name},
      'friend': {'username': 'Friend', 'role': 'user'},
    },
  });
  final group = Group(
    id: 'trip',
    name: 'Test Trip',
    members: [
      GroupMember(
        id: 'me',
        username: 'Me',
        email: 'me@example.com',
        role: role,
      ),
    ],
  );
  final advisor = RecommendationService(
    client: MockClient(
      (_) async => http.Response(
        jsonEncode({
          'ok': false,
          'error': 'empty_payload',
          'message': 'No recommendations',
        }),
        422,
      ),
    ),
    idTokenProvider: () async => null,
  );
  final navigator = GlobalKey<NavigatorState>();
  // Keep a group route below the planner to catch over-popping to home.
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      navigatorKey: navigator,
      home: const Scaffold(body: Text('Group screen')),
    ),
  );
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => ScheduleBuilderPage(
        group: group,
        service: service,
        searchService: searchService,
        searchLocationService:
            locations ??
            SearchLocationService(
              airports: AirportService(
                client: MockClient((request) async {
                  final code = request.url.queryParameters['q'];
                  return http.Response(
                    jsonEncode({
                      'source': 'OurAirports',
                      'airports': [
                        {
                          'code': code,
                          'name': '$code Airport',
                          'address': '',
                          'latitude': code == 'SFO' ? 37.62 : 41.98,
                          'longitude': code == 'SFO' ? -122.38 : -87.90,
                        },
                      ],
                    }),
                    200,
                  );
                }),
              ),
            ),
        cityService: CityService(
          client: MockClient((request) async {
            expect(request.url.path, '/cities');
            return http.Response('{"cities":["Chicago, IL, USA"]}', 200);
          }),
        ),
        recommendationService: advisor,
      ),
    ),
  );
  await tester.pumpAndSettle();
  final plannerState = tester.state(find.byType(ScheduleBuilderPage));
  return (service: service, plannerState: plannerState);
}

void main() {
  for (final roundTrip in [false, true]) {
    testWidgets(
      '[101-3] Saving the ${roundTrip ? 'return' : 'one-way'} flight returns to the existing itinerary',
      (tester) async {
        final (:service, :plannerState) = await _openPlanner(
          tester,
          _SearchService(),
        );
        if (roundTrip) {
          await _tap(tester, 'Add Flight');
        }
        await _tap(tester, 'Search flights');

        // Select confirmed airports without calling the external suggestions API.
        for (final entry in {
          'origin-airport': 'ORD',
          'destination-airport': 'SFO',
        }.entries) {
          final field = tester.widget<AirportSearchField>(
            find.byKey(ValueKey(entry.key)),
          );
          final airport = Airport(
            code: entry.value,
            name: entry.value,
            address: '',
          );
          field.controller.text = airport.label;
          field.onSelected(airport);
        }
        await tester.pumpAndSettle();
        await _tap(tester, 'Continue');
        await _tap(tester, 'Choose departure date');
        await _tap(tester, 'OK');
        if (roundTrip) {
          await _tap(tester, 'Return date (optional)');
          await _tap(tester, 'OK');
        }
        await _tap(tester, 'Continue');
        await _tap(tester, 'Search Flights');

        if (roundTrip) {
          await _tap(tester, 'Add to itinerary and select return');
          expect(find.byType(flight_search), findsOneWidget);
          expect((await service.itemsStream('trip').first).length, 1);
          await _tap(tester, 'View booking options');
          await _tap(tester, 'Add return to itinerary');
        } else {
          await _tap(tester, 'Add to itinerary');
        }

        expect(find.byType(ScheduleBuilderPage), findsOneWidget);
        expect(
          tester.state(find.byType(ScheduleBuilderPage)),
          same(plannerState),
        );
        expect(find.byType(flight_search, skipOffstage: false), findsNothing);
        expect(
          find.byType(itinerary_builder, skipOffstage: false),
          findsNothing,
        );
        expect(find.byType(Dialog), findsNothing);
        final items = await service.itemsStream('trip').first;
        final expenses = await ExpenseService(
          firestore: bookingFirestore,
          auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'me')),
        ).expensesStream('trip').first;
        expect(expenses.length, 1);
        expect(expenses.single.amount, 300);
        expect(expenses.single.split.amountsFor(300), {
          'me': 150,
          'friend': 150,
        });
        expect(items.length, roundTrip ? 2 : 1);
        expect(items.first.location?.name, 'SFO Airport');
        expect(items.first.location?.latitude, 37.62);
        if (roundTrip) expect(items.last.location?.name, 'ORD Airport');
        expect(find.text(items.last.title), findsOneWidget);
        await _verifyMap(tester, service);
        // The earlier group route is still available via the planner's Back.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Group screen'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final role in [GroupRole.admin, GroupRole.user]) {
    testWidgets(
      '[202-2] searched hotels save stay details and appear on the map for ${role.name}',
      (tester) async {
        final search = _SearchService();
        final (:service, :plannerState) = await _openPlanner(
          tester,
          search,
          role: role,
        );
        // Exercise the search button inside the existing manual hotel form too.
        if (role == GroupRole.admin) await _tap(tester, 'Add Hotel');
        await _tap(tester, 'Search hotels');
        await tester.enterText(
          find.byKey(const ValueKey('hotel-destination')),
          'Chicago',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.text('Test Hotel'), findsNothing);
        await _tap(tester, 'Chicago, IL, USA');
        await _tap(tester, 'Continue');
        await _tap(tester, 'Choose check-in date');
        await _tap(tester, 'OK');
        await _tap(tester, 'Choose check-out date');
        await _tap(tester, 'OK');
        await _tap(tester, 'Continue');
        await _tap(tester, 'Search Hotels');
        expect(search.hotelLocation, 'Chicago, IL, USA');
        expect(find.text('Test Hotel'), findsOneWidget);
        await _tap(
          tester,
          role == GroupRole.admin ? 'Add hotel to itinerary' : 'Suggest hotel',
        );
        expect(
          tester.state(find.byType(ScheduleBuilderPage)),
          same(plannerState),
        );
        expect(find.byType(Dialog), findsNothing);
        final item = (await service.itemsStream('trip').first).single;
        expect(item.type, ScheduleItemType.hotel);
        expect(item.title, 'Test Hotel');
        expect(item.day, search.checkIn);
        expect(item.details, contains('Check-out: ${search.checkOut}'));
        expect(item.details, contains('Adults: 1'));
        expect(item.details, contains('Listed price per night: \$150'));
        expect(item.location?.latitude, 41.88);
        expect(item.location?.longitude, -87.63);
        expect(item.isSuggestion, role == GroupRole.user);
        final expenses = ExpenseService(
          firestore: bookingFirestore,
          auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'me')),
        );
        if (item.isSuggestion) {
          expect(await expenses.expensesStream('trip').first, isEmpty);
        }
        if (item.isSuggestion) await service.approveItem('trip', item.id);
        final savedExpense =
            (await expenses.expensesStream('trip').first).single;
        final nights = DateTime.parse(
          search.checkOut!,
        ).difference(DateTime.parse(search.checkIn!)).inDays;
        expect(savedExpense.amount, 150 * nights);
        expect(savedExpense.splitWith, ['me', 'friend']);
        expect(savedExpense.splitPercentages, isNull);
        await _verifyMap(tester, service);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final fromManualForm in [false, true]) {
    testWidgets(
      '[101-3] Hotel results return to the existing itinerary ${fromManualForm ? "from a manual form with no results" : "from direct search"}',
      (tester) async {
        final searchService = _SearchService();
        if (fromManualForm) searchService.hotelResults = [];
        final (:service, :plannerState) = await _openPlanner(
          tester,
          searchService,
        );
        if (fromManualForm) {
          await _tap(tester, 'Add Hotel');
        }
        await _tap(tester, 'Search hotels');
        expect(find.byType(AirportSearchField), findsNothing);
        await tester.enterText(
          find.byKey(const ValueKey('hotel-destination')),
          'Chicago',
        );
        await _tap(tester, 'Continue');
        await _tap(tester, 'Choose check-in date');
        await _tap(tester, 'OK');
        await _tap(tester, 'Choose check-out date');
        await _tap(tester, 'OK');
        await _tap(tester, 'Continue');
        await _tap(tester, 'Search Hotels');
        expect(find.byType(HotelSearch), findsOneWidget);
        expect(
          find.text(fromManualForm ? 'No hotels found.' : 'Test Hotel'),
          findsOneWidget,
        );
        // The return action is visible without scrolling the results.
        expect(find.text('Back to itinerary').hitTestable(), findsOneWidget);
        await _tap(tester, 'Back to itinerary');
        expect(
          tester.state(find.byType(ScheduleBuilderPage)),
          same(plannerState),
        );
        expect(find.byType(HotelSearch, skipOffstage: false), findsNothing);
        expect(
          find.byType(itinerary_builder, skipOffstage: false),
          findsNothing,
        );
        expect(find.byType(Dialog), findsNothing);
        expect(await service.itemsStream('trip').first, isEmpty);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Group screen'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    '[101-3] A failed or pending flight save does not finish the search',
    (tester) async {
      final pending = Completer<void>();
      var fail = true;
      var completions = 0;
      await tester.pumpWidget(
        _wrap(
          flight_search(
            title: 'Flight Results',
            initialResults: [_flight()],
            origin: 'ORD',
            destination: 'SFO',
            departureDate: '2027-01-10',
            onFlightSelected: (_) =>
                fail ? pending.future : Future<void>.value(),
            onFlightFlowCompleted: () => completions++,
          ),
        ),
      );
      await tester.ensureVisible(find.text('Add to itinerary'));
      await tester.tap(find.text('Add to itinerary'));
      await tester.pump();
      expect(completions, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.completeError(Exception('Save failed'));
      await tester.pumpAndSettle();
      expect(completions, 0);
      expect(find.textContaining('Could not add flight'), findsOneWidget);
      fail = false;
      await _tap(tester, 'Add to itinerary');
      expect(completions, 1);
    },
  );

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
        find.textContaining('Open hotel search from your group’s itinerary'),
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

      expect(find.text('Suggest outbound to itinerary'), findsNothing);
      await _tap(tester, 'Suggest to itinerary and select return');
      expect(saved, [
        {..._flight(), 'deferExpense': true},
      ]);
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
      expect(saved, [
        {..._flight(), 'deferExpense': true},
        _flight(returning: true),
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '[101-4] Combined outbound action retries failures and avoids duplicate saves',
    (tester) async {
      final service = _SearchService()..failReturnSearch = true;
      final saved = <Map<String, dynamic>>[];
      var failSave = true;
      await tester.pumpWidget(
        _wrap(
          flight_search(
            title: 'Select Outbound Flight',
            initialResults: [_flight()],
            origin: 'ORD',
            destination: 'SFO',
            departureDate: '2027-01-10',
            returnDate: '2027-01-12',
            service: service,
            onFlightSelected: (flight) async {
              if (failSave) throw Exception('Save failed');
              saved.add(flight);
            },
          ),
        ),
      );

      const label = 'Add to itinerary and select return';
      await _tap(tester, label);
      expect(saved, isEmpty);
      expect(service.departureToken, isNull);
      expect(find.textContaining('Save failed'), findsOneWidget);

      failSave = false;
      await _tap(tester, label);
      expect(saved, [
        {..._flight(), 'deferExpense': true},
      ]);
      expect(find.text('Select Return Flight'), findsNothing);

      service.failReturnSearch = false;
      await _tap(tester, label);
      expect(find.text('Select Return Flight'), findsOneWidget);
      expect(saved.length, 1);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, label);
      expect(find.text('Select Return Flight'), findsOneWidget);
      expect(saved.length, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
