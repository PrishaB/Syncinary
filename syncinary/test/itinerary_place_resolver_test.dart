import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:syncinary/models/trip_location.dart';
import 'package:syncinary/services/itinerary_place_resolver.dart';
import 'package:syncinary/services/recommendation_to_schedule.dart';

PendingScheduleItem _item(String title) => PendingScheduleItem(
      date: DateTime(2026, 6, 1),
      dayKey: '2026-06-01',
      title: title,
      details: '',
    );

TripLocation _at(String name, [double lat = 25.79]) =>
    TripLocation(name: name, latitude: lat, longitude: -80.13);

void main() {
  test('[104-7] each item gets the first valid result for "title, destination"',
      () async {
    final queries = <String>[];
    final out = await resolveItemLocations(
      [_item('Beach walk'), _item(' Art Deco tour ')],
      destination: 'Miami',
      search: (q) async {
        queries.add(q);
        return [_at('bad', 200), _at('$q #1'), _at('$q #2')];
      },
    );

    expect(queries, unorderedEquals(['Beach walk, Miami', 'Art Deco tour, Miami']));
    expect(out.map((i) => i.location?.name),
        ['Beach walk, Miami #1', 'Art Deco tour, Miami #1']);
    expect(out.map((i) => i.title), ['Beach walk', ' Art Deco tour ']);
  });

  test('[104-7] a blank destination searches the title alone', () async {
    final queries = <String>[];
    await resolveItemLocations([_item('Beach walk')], destination: ' ',
        search: (q) async {
      queries.add(q);
      return [];
    });
    expect(queries, ['Beach walk']);
  });

  test('[104-7] empty, failing and slow lookups leave only those items unplaced',
      () async {
    final never = Completer<List<TripLocation>>();
    final out = await resolveItemLocations(
      [_item('none'), _item('ok'), _item('error'), _item('slow'), _item('ok2')],
      destination: '',
      timeout: const Duration(milliseconds: 50),
      search: (q) async => switch (q) {
        'none' => <TripLocation>[],
        'error' => throw Exception('Place search unavailable'),
        'slow' => never.future,
        _ => [_at(q)],
      },
    );

    expect(out.map((i) => i.location?.name), [null, 'ok', null, null, 'ok2']);
  });

  test('[104-7] at most [concurrency] lookups run at once and progress counts up',
      () async {
    var running = 0;
    var peak = 0;
    final progress = <int>[];
    final out = await resolveItemLocations(
      [for (var i = 0; i < 9; i++) _item('stop $i')],
      destination: 'Miami',
      search: (q) async {
        peak = running + 1 > peak ? running + 1 : peak;
        running++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        running--;
        return [_at(q)];
      },
      onProgress: progress.add,
    );

    expect(peak, 4);
    expect(progress, [for (var i = 1; i <= 9; i++) i]);
    expect(out.map((i) => i.location?.name),
        [for (var i = 0; i < 9; i++) 'stop $i, Miami']);
  });

  test('no items means no lookups', () async {
    var calls = 0;
    final out = await resolveItemLocations([], destination: 'Miami',
        search: (_) async {
      calls++;
      return [];
    });
    expect(out, isEmpty);
    expect(calls, 0);
  });
}
