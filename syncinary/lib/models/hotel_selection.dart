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
}
