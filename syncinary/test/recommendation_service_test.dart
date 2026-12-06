import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncinary/services/recommendation_service.dart';

SearchContext _context({String groupId = 'g1', List<dynamic> travelResults = const []}) =>
    SearchContext(
      origin: 'JFK',
      destination: 'LAX',
      departureDate: '2026-10-01',
      groupId: groupId,
      travelResults: travelResults,
    );

Map<String, dynamic> _successBody() => {
      'ok': true,
      'id': 'r1',
      'data': {
        'summary': 'A quick west-coast trip.',
        'destinations': [
          {
            'id': 'd1',
            'name': 'Los Angeles',
            'region': null,
            'rationale': 'Matches your preference for beaches.',
            'matchedPreferences': ['beaches'],
            'estimatedCostPerPerson': {'amount': 450, 'currency': 'USD'},
          },
        ],
        'activities': [],
        'itinerary': [],
        'assumptions': [],
        'warnings': [],
      },
    };

void main() {
  group('RecommendationService', () {
    test('posts to /recommendations with the expected body and auth header', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_successBody()), 200);
      });
      final service = RecommendationService(
        client: client,
        baseUrl: 'http://test.local',
        idTokenProvider: () async => 'test-token',
      );

      await service.fetchRecommendations(_context(groupId: 'g1'));

      expect(captured!.method, 'POST');
      expect(captured!.url.toString(), 'http://test.local/recommendations');
      expect(captured!.headers['Authorization'], 'Bearer test-token');
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body['groupId'], 'g1');
      expect(body['search']['destination'], 'LAX');
      expect(body['search']['startDate'], '2026-10-01');
    });

    test('a group-only context sends no search fields', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_successBody()), 200);
      });
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      await service.fetchRecommendations(const SearchContext(groupId: 'g1'));

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body['groupId'], 'g1');
      expect(body['search'], isEmpty);
      expect(body['travelResults'], isEmpty);
    });

    test('a partial context sends only the fields it has', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_successBody()), 200);
      });
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      await service.fetchRecommendations(
          const SearchContext(groupId: 'g1', origin: 'JFK', departureDate: '2026-10-01'));

      final search = (jsonDecode(captured!.body) as Map<String, dynamic>)['search'] as Map;
      expect(search, {'startDate': '2026-10-01'});
    });

    test('omits the Authorization header when there is no token', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_successBody()), 200);
      });
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      await service.fetchRecommendations(_context());

      expect(captured!.headers.containsKey('Authorization'), isFalse);
    });

    test('reduces travel results to allow-listed fields and caps at 15', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_successBody()), 200);
      });
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final raw = List.generate(
        20,
        (i) => {'price': i, 'carrier': 'AA', 'secret_internal_field': 'should not leak'},
      );
      await service.fetchRecommendations(_context(travelResults: raw));

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final sent = (body['travelResults'] as List).cast<Map<String, dynamic>>();
      expect(sent.length, 15);
      expect(sent.every((item) => !item.containsKey('secret_internal_field')), isTrue);
      expect(sent.first['carrier'], 'AA');
    });

    test('parses a successful response into a Recommendation', () async {
      final client = MockClient((request) async => http.Response(jsonEncode(_successBody()), 200));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationSuccess>());
      final data = (result as RecommendationSuccess).data;
      expect(data.summary, 'A quick west-coast trip.');
      expect(data.destinations.single.region, isNull);
      expect(data.destinations.single.estimatedCostPerPerson.amount, 450);
    });

    test('[104-2] maps an {ok:false} response to a failure with its error code', () async {
      final client = MockClient((request) async => http.Response(
            jsonEncode({'ok': false, 'error': 'not_a_member', 'message': 'not a member'}),
            200,
          ));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationFailure>());
      expect((result as RecommendationFailure).error, RecommendationError.notAMember);
    });

    test('[104-2] treats empty_payload as its own code, distinct from other failures', () async {
      final client = MockClient((request) async => http.Response(
            jsonEncode({'ok': false, 'error': 'empty_payload', 'message': 'nothing to recommend from'}),
            200,
          ));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect((result as RecommendationFailure).error, RecommendationError.emptyPayload);
    });

    test('[104-2] maps a 500 response to a failure without throwing', () async {
      final client = MockClient((request) async => http.Response('{"ok":false,"error":"upstream_error","message":"boom"}', 500));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationFailure>());
    });

    test('[104-2] maps a 404 (route not built yet) to a failure without throwing', () async {
      final client = MockClient((request) async => http.Response('Not Found', 404));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationFailure>());
      expect((result as RecommendationFailure).error, RecommendationError.malformedResponse);
    });

    test('[104-2] maps a non-JSON body to a failure without throwing', () async {
      final client = MockClient((request) async => http.Response('<html>not json</html>', 200));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationFailure>());
      expect((result as RecommendationFailure).error, RecommendationError.malformedResponse);
    });

    test('[104-2] maps a schema-invalid success body to a failure without throwing', () async {
      final client = MockClient((request) async => http.Response(
            jsonEncode({
              'ok': true,
              'id': 'r1',
              'data': {'summary': 'oops'}, // missing destinations/activities/itinerary/...
            }),
            200,
          ));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationFailure>());
      expect((result as RecommendationFailure).error, RecommendationError.malformedResponse);
    });

    test('[104-2] maps a timeout to a failure without throwing', () async {
      final client = MockClient((request) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return http.Response(jsonEncode(_successBody()), 200);
      });
      final service = RecommendationService(
        client: client,
        idTokenProvider: () async => null,
        timeout: const Duration(milliseconds: 50),
      );

      final result = await service.fetchRecommendations(_context());

      expect(result, isA<RecommendationFailure>());
      expect((result as RecommendationFailure).error, RecommendationError.unreachable);
    });
  });

  group('RecommendationService saved recommendations', () {
    RecommendationService serviceFor(FakeFirebaseFirestore db, {http.Client? client}) =>
        RecommendationService(
          client: client ?? MockClient((_) async => fail('no proxy call expected')),
          idTokenProvider: () async => null,
          firestore: db,
        );

    Future<void> save(FakeFirebaseFirestore db, String group, String summary, DateTime at) {
      final data = Map<String, dynamic>.of(_successBody()['data'] as Map<String, dynamic>)
        ..['summary'] = summary;
      return db
          .collection('groups')
          .doc(group)
          .collection('previousRecommendations')
          .add({'data': data, 'createdAt': Timestamp.fromDate(at), 'groupId': group});
    }

    test('[104-6] success body carries id and createdAt', () async {
      final body = _successBody()..['createdAt'] = '2026-10-01T12:00:00.000Z';
      final client = MockClient((_) async => http.Response(jsonEncode(body), 200));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final saved = ((await service.fetchRecommendations(_context())) as RecommendationSuccess).saved;

      expect(saved.id, 'r1');
      expect(saved.createdAt, DateTime.utc(2026, 10, 1, 12));
    });

    test('[104-6] a success body without an id is malformed', () async {
      final body = _successBody()..remove('id');
      final client = MockClient((_) async => http.Response(jsonEncode(body), 200));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect((result as RecommendationFailure).error, RecommendationError.malformedResponse);
    });

    test('[104-6] persist_failed maps through', () async {
      final client = MockClient((_) async => http.Response(
            jsonEncode({'ok': false, 'error': 'persist_failed', 'message': 'not saved'}),
            503,
          ));
      final service = RecommendationService(client: client, idTokenProvider: () async => null);

      final result = await service.fetchRecommendations(_context());

      expect((result as RecommendationFailure).error, RecommendationError.persistFailed);
    });

    test('[104-6] loadLatestSaved returns the newest record of that group only', () async {
      final db = FakeFirebaseFirestore();
      await save(db, 'g1', 'older', DateTime(2026, 1, 1));
      await save(db, 'g1', 'newest', DateTime(2026, 3, 1));
      await save(db, 'g2', 'other group', DateTime(2026, 5, 1));

      final result = await serviceFor(db).loadLatestSaved('g1');

      expect((result as RecommendationSuccess).data.summary, 'newest');
      expect(result.saved.createdAt, DateTime(2026, 3, 1));
    });

    test('[104-6] loadLatestSaved reports none when nothing is saved', () async {
      final result = await serviceFor(FakeFirebaseFirestore()).loadLatestSaved('g1');

      expect(result, isA<NoSavedRecommendation>());
    });

    test('[104-6] loadLatestSaved fails on an unreadable record', () async {
      final db = FakeFirebaseFirestore();
      await db
          .collection('groups')
          .doc('g1')
          .collection('previousRecommendations')
          .add({'data': {'summary': 'oops'}, 'createdAt': Timestamp.now()});

      final result = await serviceFor(db).loadLatestSaved('g1');

      expect((result as RecommendationFailure).error, RecommendationError.malformedResponse);
    });
  });

  test('SearchContext.sameRequestAs compares every request field, including result contents', () {
    const base = SearchContext(groupId: 'g1', destination: 'SFO', travelResults: [
      {'type': 'flight', 'name': 'UA 500'},
    ]);
    expect(
        base.sameRequestAs(const SearchContext(groupId: 'g1', destination: 'SFO', travelResults: [
          {'type': 'flight', 'name': 'UA 500'},
        ])),
        isTrue);
    expect(
        base.sameRequestAs(const SearchContext(groupId: 'g1', destination: 'SFO', travelResults: [
          {'type': 'flight', 'name': 'UA 501'},
        ])),
        isFalse);
    expect(base.sameRequestAs(const SearchContext(groupId: 'g2', destination: 'SFO')), isFalse);
    expect(
        base.sameRequestAs(const SearchContext(groupId: 'g1', destination: 'LAX', travelResults: [
          {'type': 'flight', 'name': 'UA 500'},
        ])),
        isFalse);
  });
}
