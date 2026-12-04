import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncinary/services/city_service.dart';

void main() {
  test(
    '[201-4] city search uses the city endpoint and preserves full destination labels',
    () async {
      final service = CityService(
        client: MockClient((request) async {
          expect(request.url.path, '/cities');
          expect(request.url.queryParameters['q'], 'Colum & Dublin');
          return http.Response(
            '{"cities":["Columbus, OH, USA","Columbus, IN, USA",null,"",42,"Columbus, OH, USA"]}',
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      expect(await service.search(' Colum & Dublin '), [
        'Columbus, OH, USA',
        'Columbus, IN, USA',
      ]);
    },
  );

  test(
    '[201-4] city search distinguishes empty results from invalid and failed responses',
    () async {
      for (final response in [
        http.Response('{}', 200),
        http.Response('not json', 200),
        http.Response('{}', 503),
      ]) {
        final service = CityService(client: MockClient((_) async => response));
        addTearDown(service.dispose);
        await expectLater(service.search('Columbus'), throwsException);
      }
      final service = CityService(
        client: MockClient((_) async => http.Response('{"cities":[]}', 200)),
      );
      addTearDown(service.dispose);
      expect(await service.search('Columbus'), isEmpty);
    },
  );
}
