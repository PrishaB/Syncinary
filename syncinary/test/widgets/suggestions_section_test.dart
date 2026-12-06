import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:syncinary/services/recommendation_service.dart';
import 'package:syncinary/theme/app_theme.dart';
import 'package:syncinary/widgets/suggestions_section.dart';

Map<String, dynamic> _destination(String id, String name) => {
  'id': id,
  'name': name,
  'region': null,
  'rationale': 'Sunny.',
  'matchedPreferences': [],
  'estimatedCostPerPerson': {'amount': 450, 'currency': 'USD'},
};

/// Miami (d1) has a one-day itinerary; Denver (d2) has none.
Map<String, dynamic> _data(String summary) => {
  'summary': summary,
  'destinations': [_destination('d1', 'Miami'), _destination('d2', 'Denver')],
  'activities': [],
  'itinerary': [
    {
      'day': 1,
      'date': null,
      'destinationId': 'd1',
      'items': [
        {
          'timeOfDay': 'morning',
          'activityId': null,
          'title': 'Beach',
          'notes': null,
        },
      ],
    },
  ],
  'assumptions': [],
  'warnings': [],
};

CollectionReference<Map<String, dynamic>> _saved(
  FakeFirebaseFirestore db, [
  String group = 'g1',
]) => db.collection('groups').doc(group).collection('previousRecommendations');

Future<DocumentReference<Map<String, dynamic>>> _save(
  FakeFirebaseFirestore db,
  String summary, {
  String group = 'g1',
  DateTime? at,
}) => _saved(db, group).add({
  'data': _data(summary),
  'createdAt': Timestamp.fromDate(at ?? DateTime.now()),
  'groupId': group,
});

/// Counts proxy calls in [calls] and, like the real proxy, stores the result
/// in [db] before replying. [reply] overrides the answer.
RecommendationService _service(
  FakeFirebaseFirestore db,
  List<http.Request> calls, {
  http.Response Function()? reply,
}) => RecommendationService(
  client: MockClient((request) async {
    calls.add(request);
    if (reply != null) return reply();
    final summary = 'Fresh ${calls.length}';
    final doc = await _save(db, summary);
    return http.Response(
      jsonEncode({
        'ok': true,
        'id': doc.id,
        'data': _data(summary),
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      }),
      200,
    );
  }),
  idTokenProvider: () async => null,
  firestore: db,
);

Widget _host(
  RecommendationService service,
  SearchContext? context, {
  ItineraryAction? action,
}) => MaterialApp(
  theme: buildAppTheme(),
  home: Scaffold(
    body: SingleChildScrollView(
      child: SuggestionsSection(
        service: service,
        searchContext: context,
        itineraryAction: action,
      ),
    ),
  ),
);

Future<void> _pump(WidgetTester tester, {ItineraryAction? action}) async {
  await tester.pumpWidget(
    _host(
      _service(FakeFirebaseFirestore(), []),
      const SearchContext(groupId: 'g1'),
      action: action,
    ),
  );
  await tester.pumpAndSettle();
}

final _miami = find.byKey(const ValueKey('add-to-itinerary-d1'));

void main() {
  testWidgets('[104-5] no itineraryAction shows no add button', (tester) async {
    await _pump(tester);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets(
    '[104-5] the add button appears only for destinations with an itinerary',
    (tester) async {
      await _pump(
        tester,
        action: ItineraryAction(
          label: 'Add to itinerary',
          isAlreadyAdded: (_, _) => false,
          onAdd: (_, _) async {},
        ),
      );
      expect(find.text('Add to itinerary'), findsOneWidget);
      expect(_miami, findsOneWidget);
      expect(find.byKey(const ValueKey('add-to-itinerary-d2')), findsNothing);
    },
  );

  testWidgets(
    '[104-5] the button is busy while onAdd runs and enabled again after',
    (tester) async {
      final completer = Completer<void>();
      String? added;
      await _pump(
        tester,
        action: ItineraryAction(
          label: 'Add to itinerary',
          isAlreadyAdded: (_, _) => false,
          onAdd: (d, _) {
            added = d.name;
            return completer.future;
          },
        ),
      );

      await tester.tap(_miami);
      await tester.pump();
      expect(added, 'Miami');
      expect(tester.widget<OutlinedButton>(_miami).onPressed, isNull);
      expect(
        find.descendant(
          of: _miami,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      completer.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(_miami).onPressed, isNotNull);
      expect(
        find.descendant(
          of: _miami,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    '[104-5] an already-added destination shows a disabled "Already in itinerary"',
    (tester) async {
      await _pump(
        tester,
        action: ItineraryAction(
          label: 'Add to itinerary',
          isAlreadyAdded: (_, _) => true,
          onAdd: (_, _) async {},
        ),
      );
      expect(find.text('Already in itinerary'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(_miami).onPressed, isNull);
    },
  );

  group('[104-6] saved recommendations', () {
    final refresh = find.byKey(const Key('suggestions-refresh'));
    const g1 = SearchContext(groupId: 'g1');

    testWidgets('a saved recommendation shows without calling the proxy', (
      tester,
    ) async {
      final db = FakeFirebaseFirestore();
      final calls = <http.Request>[];
      await _save(
        db,
        'Saved plan',
        at: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      await tester.pumpWidget(_host(_service(db, calls), g1));
      await tester.pumpAndSettle();

      expect(find.text('Saved plan'), findsOneWidget);
      expect(find.text('Generated 5 min ago'), findsOneWidget);
      expect(calls, isEmpty);
    });

    testWidgets('with nothing saved it fetches once and keeps the saved doc', (
      tester,
    ) async {
      final db = FakeFirebaseFirestore();
      final calls = <http.Request>[];
      await _save(db, 'Other group', group: 'g2');
      await tester.pumpWidget(_host(_service(db, calls), g1));
      await tester.pumpAndSettle();

      expect(find.text('Fresh 1'), findsOneWidget);
      expect(calls, hasLength(1));
      expect((await _saved(db).get()).docs, hasLength(1));
    });

    testWidgets(
      'a context change only shows the stale hint; a group change reloads',
      (tester) async {
        final db = FakeFirebaseFirestore();
        final calls = <http.Request>[];
        final service = _service(db, calls);
        await _save(db, 'Plan one');
        await _save(db, 'Plan two', group: 'g2');
        await tester.pumpWidget(_host(service, g1));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggestions-stale')), findsNothing);

        await tester.pumpWidget(
          _host(
            service,
            const SearchContext(
              groupId: 'g1',
              travelResults: [
                {'name': 'x'},
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggestions-stale')), findsOneWidget);
        expect(find.text('Plan one'), findsOneWidget);
        expect(calls, isEmpty);

        await tester.pumpWidget(
          _host(service, const SearchContext(groupId: 'g2')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Plan two'), findsOneWidget);
        expect(find.byKey(const Key('suggestions-stale')), findsNothing);
        expect(calls, isEmpty);
      },
    );

    testWidgets(
      'Refresh makes one call and the old plan stays visible meanwhile',
      (tester) async {
        final db = FakeFirebaseFirestore();
        final calls = <http.Request>[];
        final pending = Completer<void>();
        await _save(db, 'Old plan', at: DateTime(2026, 1, 1));
        final service = RecommendationService(
          client: MockClient((request) async {
            calls.add(request);
            await pending.future;
            return http.Response(
              jsonEncode({'ok': true, 'id': 'n1', 'data': _data('New plan')}),
              200,
            );
          }),
          idTokenProvider: () async => null,
          firestore: db,
        );
        await tester.pumpWidget(_host(service, g1));
        await tester.pumpAndSettle();

        await tester.tap(refresh);
        await tester.pump();
        expect(find.text('Old plan'), findsOneWidget);
        expect(find.byKey(const Key('suggestions-refreshing')), findsOneWidget);
        expect(refresh, findsNothing);

        pending.complete();
        await tester.pumpAndSettle();
        expect(calls, hasLength(1));
        expect(find.text('New plan'), findsOneWidget);
        expect(find.text('Old plan'), findsNothing);
      },
    );

    testWidgets(
      'a failed Refresh keeps the old plan and shows an inline error',
      (tester) async {
        final db = FakeFirebaseFirestore();
        await _save(db, 'Old plan');
        final service = _service(
          db,
          [],
          reply: () => http.Response('boom', 502),
        );
        await tester.pumpWidget(_host(service, g1));
        await tester.pumpAndSettle();

        await tester.tap(refresh);
        await tester.pumpAndSettle();

        expect(find.text('Old plan'), findsOneWidget);
        expect(
          find.byKey(const Key('suggestions-refresh-error')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('suggestions-error')), findsNothing);
      },
    );

    testWidgets(
      '[104-2] a failed saved read shows the error card and never calls the proxy',
      (tester) async {
        final calls = <http.Request>[];
        final service = RecommendationService(
          client: MockClient((request) async {
            calls.add(request);
            return http.Response('{}', 200);
          }),
          idTokenProvider: () async => null,
          firestore: _DeniedFirestore(),
        );
        await tester.pumpWidget(_host(service, g1));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('suggestions-error')), findsOneWidget);
        expect(calls, isEmpty);
      },
    );

    testWidgets('[104-2] empty_payload with nothing saved shows the empty card', (
      tester,
    ) async {
      final service = _service(
        FakeFirebaseFirestore(),
        [],
        reply: () => http.Response(
          jsonEncode({
            'ok': false,
            'error': 'empty_payload',
            'message': 'nothing',
          }),
          422,
        ),
      );
      await tester.pumpWidget(_host(service, g1));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('suggestions-empty')), findsOneWidget);
    });
  });
}

/// A Firestore whose reads are denied, like undeployed security rules.
class _DeniedFirestore extends FakeFirebaseFirestore {
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
}
