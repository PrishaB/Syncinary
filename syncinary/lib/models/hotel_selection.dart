import 'travel_cost.dart';

/// A search result together with the stay the user searched for.
class HotelSelection {
  const HotelSelection({
    required this.hotel,
    required this.checkIn,
    required this.checkOut,
    required this.destination,
    required this.adults,
  });

  final Map<String, dynamic> hotel;
  final DateTime checkIn;
  final DateTime checkOut;
  final String destination;
  final int adults;

  /// Prefer the quoted stay total; otherwise multiply the nightly rate by nights.
  double? get totalCost {
    double? readRate(dynamic rate) => rate is Map
        ? travelCost(rate['extracted_lowest']) ?? travelCost(rate['lowest'])
        : null;
    final nights = DateTime.utc(
      checkOut.year,
      checkOut.month,
      checkOut.day,
    ).difference(DateTime.utc(checkIn.year, checkIn.month, checkIn.day)).inDays;
    if (nights <= 0) return null;
    final total = readRate(hotel['total_rate']);
    if (total != null) return total;
    final nightly = readRate(hotel['rate_per_night']);
    return nightly == null ? null : travelCost(nightly * nights);
  }
}
