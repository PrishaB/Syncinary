import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncinary/services/city_service.dart';
import 'package:syncinary/widgets/hotel_search_field.dart';

class _Cities extends CityService {
  final requests = <String, Completer<List<String>>>{};
  @override
  Future<List<String>> search(String query) =>
      (requests[query] = Completer<List<String>>()).future;
}

void main() {
  const city = 'Columbus, OH, USA';
  testWidgets(
    '[201-1] city suggestions debounce, discard stale responses, and select city with region',
    (tester) async {
      final service = _Cities();
      final controller = TextEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HotelSearchField(controller: controller, service: service),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump(const Duration(milliseconds: 200));
      expect(service.requests, isEmpty);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(find.byType(TextField), 'Colum');
      await tester.pump(const Duration(milliseconds: 450));
      service.requests['London']!.complete(['London, UK']);
      await tester.pump();
      expect(find.text('London, UK'), findsNothing);
      service.requests['Colum']!.complete([city, 'Columbus, IN, USA']);
      await tester.pumpAndSettle();
      expect(find.text('Google Maps'), findsOneWidget);
      expect(find.text('Columbus, IN, USA'), findsOneWidget);
      await tester.tap(find.text(city));
      await tester.pump();
      expect(controller.text, city);
      expect(find.byType(ListTile), findsNothing);
      await tester.enterText(find.byType(TextField), 'Chicago');
      await tester.pump(const Duration(milliseconds: 450));
      service.requests['Chicago']!.completeError(Exception('Offline'));
      await tester.pumpAndSettle();
      expect(find.textContaining('You can still search'), findsOneWidget);
      expect(controller.text, 'Chicago');
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      service.dispose();
    },
  );
}
