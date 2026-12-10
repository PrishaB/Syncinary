import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:syncinary/pages/flight_search.dart';
import 'package:syncinary/theme/app_theme.dart';

import 'package:syncinary/pages/amadeus_service.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

Widget makeTestableWidget(Widget child) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: child,
  );
}

Map<String, dynamic> makeFlight({
  required int number,
}) {
  return {
    'flights': [
      {
        'departure_airport': {
          'id': 'ORD',
          'time': '2026-10-${(number % 20) + 1} 08:00',
        },
        'arrival_airport': {
          'id': 'SFO',
          'time': '2026-10-${(number % 20) + 1} 11:00',
        },
        'airline': 'Test Airline $number',
      }
    ],
    'price': 200 + number,
    'total_duration': 240,
    'booking_token': 'booking_token_$number',
  };
}

// Mock booking API responses without making real API requests.
class FakeBookingService extends AmadeusService {
  final List<dynamic> bookingOptions;

  FakeBookingService(this.bookingOptions);

  @override
  Future<List<dynamic>> getBookingOptions({
    required String origin,
    required String destination,
    required String departureDate,
    required String bookingToken,
    int adults = 1,
    String? returnDate,
  }) async {
    return bookingOptions;
  }
}

// Record URLs without actually opening a browser.
class FakeUrlLauncher extends UrlLauncherPlatform {
  final List<String> launchedUrls = [];

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async {
    return true;
  }

  @override
  Future<bool> launchUrl(
    String url,
    LaunchOptions options,
  ) async {
    launchedUrls.add(url);
    return true;
  }
}

void main() {
  testWidgets('Flight search displays flight information', (tester) async {
    final flights = [
      {
        'flights': [
          {
            'departure_airport': {
              'id': 'ORD',
              'time': '2026-10-10 08:00',
            },
            'arrival_airport': {
              'id': 'SFO',
              'time': '2026-10-10 11:00',
            },
            'airline': 'United',
          }
        ],
        'price': 350,
        'total_duration': 270,
        'booking_token': 'test_token',
      }
    ];

    await tester.pumpWidget(
      makeTestableWidget(
        flight_search(
          title: 'Flight Results',
          initialResults: flights,
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-10-10',
          adults: 1,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('ORD'), findsOneWidget);
    expect(find.text('SFO'), findsOneWidget);
    expect(find.textContaining('United'), findsOneWidget);
    expect(find.text('4h 30m'), findsOneWidget);
    expect(find.text('Nonstop'), findsOneWidget);
    expect(find.text('\$350'), findsOneWidget);
    expect(find.text('View booking options'), findsOneWidget);
  });

  testWidgets('Flight search displays empty state', (tester) async {
    await tester.pumpWidget(
      makeTestableWidget(
        const flight_search(
          title: 'Flight Results',
          initialResults: [],
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-10-10',
          adults: 1,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('No flights found.'), findsOneWidget);
    expect(find.byIcon(Icons.flight_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Flight search handles more than 50 results', (tester) async {
    final flights = List.generate(
      60,
      (index) => makeFlight(number: index),
    );

    await tester.pumpWidget(
      makeTestableWidget(
        flight_search(
          title: 'Flight Results',
          initialResults: flights,
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-10-10',
          adults: 1,
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Verify the results page successfully loads.
    expect(find.text('Flight Results'), findsOneWidget);

    // Verify the long result set is displayed using a scrollable ListView.
    expect(find.byType(ListView), findsOneWidget);

    // Verify the first result rendered correctly.
    expect(find.textContaining('Test Airline 0'), findsOneWidget);
    expect(find.text('\$200'), findsOneWidget);

    // Scroll through the long list.
    await tester.fling(
      find.byType(ListView),
      const Offset(0, -5000),
      1000,
    );

    await tester.pumpAndSettle();

    // A large result set should not cause a Flutter rendering exception.
    expect(tester.takeException(), isNull);
  });

  testWidgets('Flight search correctly displays connecting flight', (
    tester,
  ) async {
    final flights = [
      {
        'flights': [
          {
            'departure_airport': {
              'id': 'ORD',
              'time': '2026-10-10 08:00',
            },
            'arrival_airport': {
              'id': 'DEN',
              'time': '2026-10-10 10:00',
            },
            'airline': 'United',
          },
          {
            'departure_airport': {
              'id': 'DEN',
              'time': '2026-10-10 11:00',
            },
            'arrival_airport': {
              'id': 'SFO',
              'time': '2026-10-10 13:00',
            },
            'airline': 'United',
          },
        ],
        'price': 300,
        'total_duration': 300,
        'booking_token': 'test_token',
      }
    ];

    await tester.pumpWidget(
      makeTestableWidget(
        flight_search(
          title: 'Flight Results',
          initialResults: flights,
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-10-10',
          adults: 1,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('ORD'), findsOneWidget);
    expect(find.text('SFO'), findsOneWidget);
    expect(find.text('5h'), findsOneWidget);
    expect(find.text('1 stop'), findsOneWidget);
    expect(find.text('\$300'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
  '[102-1] Correct booking links are opened for 50 flight options',
  (tester) async {
    final originalLauncher = UrlLauncherPlatform.instance;
    final fakeLauncher = FakeUrlLauncher();

    UrlLauncherPlatform.instance = fakeLauncher;

    addTearDown(() {
      UrlLauncherPlatform.instance = originalLauncher;
    });

    // Generate 50 mock booking options with unique URLs.
    final bookingOptions = List.generate(
      50,
      (index) => {
        'book_with': 'Provider $index',
        'price': 200 + index,
        'booking_request': {
          'url': 'https://example.com/booking/$index',
        },
      },
    );

    await tester.pumpWidget(
      makeTestableWidget(
        flight_search(
          title: 'Flight Results',
          initialResults: [makeFlight(number: 0)],
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-12-20',
          adults: 1,
          service: FakeBookingService(bookingOptions),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final bookingButton = find.text('View booking options');
    await tester.ensureVisible(bookingButton);
    await tester.tap(bookingButton);
    await tester.pumpAndSettle();

    // Verify each provider opens its corresponding URL.
    for (int i = 0; i < 50; i++) {
      final provider = find.text('Provider $i');

      await tester.ensureVisible(provider);
      await tester.pumpAndSettle();
      await tester.tap(provider);
      await tester.pumpAndSettle();

      expect(
        fakeLauncher.launchedUrls.last,
        'https://example.com/booking/$i',
      );
    }

    expect(fakeLauncher.launchedUrls.length, 50);
    expect(tester.takeException(), isNull);
  },
);

testWidgets(
  '[102-2] Missing booking token does not launch a URL',
  (tester) async {
    final originalLauncher = UrlLauncherPlatform.instance;
    final fakeLauncher = FakeUrlLauncher();

    UrlLauncherPlatform.instance = fakeLauncher;

    addTearDown(() {
      UrlLauncherPlatform.instance = originalLauncher;
    });

    // Create a mock flight with a null booking token.
    final flight = makeFlight(number: 0);
    flight['booking_token'] = null;

    await tester.pumpWidget(
      makeTestableWidget(
        flight_search(
          title: 'Flight Results',
          initialResults: [flight],
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-12-20',
          adults: 1,
          service: FakeBookingService([]),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Attempt to view booking options.
    final bookingButton = find.text('View booking options');

    await tester.ensureVisible(bookingButton);
    await tester.tap(bookingButton);
    await tester.pumpAndSettle();

    // Verify that no URL was launched.
    expect(fakeLauncher.launchedUrls, isEmpty);

    // Verify that an error message is displayed.
    expect(
      find.textContaining('no booking_token'),
      findsOneWidget,
    );

    // Verify that the application does not crash.
    expect(tester.takeException(), isNull);
  },
);

testWidgets(
  '[102-2] Null booking URL uses Google Flights fallback',
  (tester) async {
    final originalLauncher = UrlLauncherPlatform.instance;
    final fakeLauncher = FakeUrlLauncher();

    UrlLauncherPlatform.instance = fakeLauncher;

    addTearDown(() {
      UrlLauncherPlatform.instance = originalLauncher;
    });

    // Create mock booking data with a null provider URL.
    final bookingOptions = [
      {
        'book_with': 'Test Provider',
        'price': 250,
        'booking_request': {
          'url': null,
        },
      },
    ];

    await tester.pumpWidget(
      makeTestableWidget(
        flight_search(
          title: 'Flight Results',
          initialResults: [makeFlight(number: 0)],
          origin: 'ORD',
          destination: 'SFO',
          departureDate: '2026-12-20',
          adults: 1,
          service: FakeBookingService(bookingOptions),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Open the booking options.
    final bookingButton = find.text('View booking options');

    await tester.ensureVisible(bookingButton);
    await tester.tap(bookingButton);
    await tester.pumpAndSettle();

    // Verify that the fallback option is displayed.
    expect(
      find.textContaining('Find this option on Google Flights'),
      findsOneWidget,
    );

    // Select the booking provider.
    final provider = find.text('Test Provider');

    await tester.ensureVisible(provider);
    await tester.tap(provider);
    await tester.pumpAndSettle();

    // Verify that exactly one fallback URL was launched.
    expect(fakeLauncher.launchedUrls.length, 1);

    final uri = Uri.parse(fakeLauncher.launchedUrls.single);

    // Verify that the fallback URL is correct.
    expect(uri.scheme, 'https');
    expect(uri.host, 'www.google.com');
    expect(uri.path, '/travel/flights');
    expect(
      uri.queryParameters['q'],
      'flights from ORD to SFO',
    );

    expect(tester.takeException(), isNull);
  },
);
}
