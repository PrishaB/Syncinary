import 'dart:async';
import 'dart:math' as math;

import '../models/trip_location.dart';
import 'recommendation_to_schedule.dart';

/// Looks up places by free text, e.g. `PlaceService.search`.
typedef PlaceSearch = Future<List<TripLocation>> Function(String query);

/// Gives each of [items] the first valid place found for
/// "`title`, [destination]", so AI items land on the trip map. Lookups run at
/// most [concurrency] at a time, each bounded by [timeout]. An item whose
/// lookup finds nothing, fails or times out is returned without a location;
/// this never throws. [onProgress] gets the number of finished lookups.
/// Returns the items in their original order.
Future<List<PendingScheduleItem>> resolveItemLocations(
  List<PendingScheduleItem> items, {
  required String destination,
  required PlaceSearch search,
  int concurrency = 4,
  Duration timeout = const Duration(seconds: 8),
  void Function(int done)? onProgress,
}) async {
  final results = List<PendingScheduleItem>.of(items);
  var next = 0;
  var done = 0;

  Future<void> worker() async {
    while (next < items.length) {
      final i = next++;
      results[i] = items[i].withLocation(
        await _lookup(items[i].title, destination, search, timeout),
      );
      onProgress?.call(++done);
    }
  }

  await Future.wait([
    for (var w = 0; w < math.min(concurrency, items.length); w++) worker(),
  ]);
  return results;
}

Future<TripLocation?> _lookup(
  String title,
  String destination,
  PlaceSearch search,
  Duration timeout,
) async {
  final place = destination.trim();
  final query = place.isEmpty ? title.trim() : '${title.trim()}, $place';
  try {
    final found = await search(query).timeout(timeout);
    for (final location in found) {
      if (location.isValid) return location;
    }
  } catch (_) {
    // Unresolved items are still added; the "Location needed" flow fixes them.
  }
  return null;
}
