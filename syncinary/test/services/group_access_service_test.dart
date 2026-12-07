import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncinary/models/group_preferences_summary.dart';
import 'package:syncinary/services/group_access_service.dart';

void main() {
  late MockFirebaseAuth auth;
  setUp(() {
    auth = MockFirebaseAuth(
      mockUser: MockUser(uid: 'member', isEmailVerified: true),
      signedIn: true,
    );
  });

  test(
    '[502-4] invitee lookup sends authentication and the exact email to the proxy',
    () async {
      final service = GroupAccessService(
        auth: auth,
        client: MockClient((request) async {
          expect(request.url.path, '/groups/trip/invitee');
          expect(request.url.queryParameters['email'], 'a+b@example.com');
          expect(request.headers['Authorization'], startsWith('Bearer '));
          return http.Response(
            jsonEncode({
              'recipient': {'uid': 'other', 'username': 'Other'},
            }),
            200,
          );
        }),
      );
      final result = await service.get(
        'trip',
        'invitee',
        email: 'a+b@example.com',
      );
      expect(result['recipient']['uid'], 'other');
    },
  );

  test('[502-4] a response arriving after sign-out is discarded', () async {
    final reply = Completer<http.Response>();
    final requested = Completer<void>();
    final service = GroupAccessService(
      auth: auth,
      client: MockClient((_) {
        requested.complete();
        return reply.future;
      }),
    );
    final pending = service.get('trip', 'preferences');
    final assertion = expectLater(
      pending,
      throwsA(isA<FirebaseAuthException>()),
    );
    await requested.future;
    await auth.signOut();
    reply.complete(http.Response('{}', 200));
    await assertion;
  });

  test(
    '[502-4] denied aggregate requests do not expose server diagnostics',
    () async {
      final service = GroupAccessService(
        auth: auth,
        client: MockClient(
          (_) async => http.Response('private backend diagnostics', 403),
        ),
      );
      await expectLater(
        service.get('trip', 'preferences'),
        throwsA(
          isA<FirebaseException>()
              .having((error) => error.code, 'code', '403')
              .having((error) => error.message, 'message', isNull),
        ),
      );
    },
  );

  test(
    '[502-4] server aggregate results preserve the summary display without raw profiles',
    () {
      final result = GroupPreferencesSummary.fromMap({
        'memberCount': 4,
        'respondentCount': 3,
        'fields': {
          'budgetPerPersonUsd': {
            'responseCount': 3,
            'average': 600,
            'counts': <String, int>{},
          },
          'activities': {
            'responseCount': 3,
            'average': null,
            'counts': {'Hiking': 3},
          },
          'dietaryNeeds': {
            'responseCount': 2,
            'average': null,
            'counts': <String, int>{},
          },
          'tripPace': {
            'responseCount': 0,
            'average': null,
            'counts': <String, int>{},
          },
        },
      });
      expect(result.memberCount, 4);
      expect(result.respondentCount, 3);
      expect(result.fields.first.average, 600);
      expect(result.fields[1].counts, {'Hiking': 3});
      expect(result.fields[2].isVisible, isFalse);
    },
  );
}
