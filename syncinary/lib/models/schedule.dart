import 'package:cloud_firestore/cloud_firestore.dart';
import 'trip_location.dart';

enum ScheduleItemType { flight, hotel, activity }

/// Unknown or missing values read as an activity.
ScheduleItemType scheduleItemTypeFromString(String? value) => switch (value) {
      'flight' => ScheduleItemType.flight,
      'hotel' => ScheduleItemType.hotel,
      _ => ScheduleItemType.activity,
    };

String scheduleItemTypeToString(ScheduleItemType type) => type.name;

/// A member's item is a suggestion until the trip admin approves it; only
/// approved items are on the itinerary (the Day Plan).
enum ScheduleItemStatus { suggested, approved }

/// Missing values (items saved before suggestions existed) read as approved,
/// so existing itineraries stay put.
ScheduleItemStatus scheduleItemStatusFromString(String? value) =>
    value == 'suggested' ? ScheduleItemStatus.suggested : ScheduleItemStatus.approved;

String scheduleItemStatusToString(ScheduleItemStatus status) => status.name;

/// Formats a calendar date as the `yyyy-MM-dd` key used for schedule days.
String scheduleDayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Longest title a schedule item may have.
const int scheduleItemTitleMaxLength = 100;

/// Backed by a document in the `groups/{groupId}/scheduleDays` subcollection,
/// keyed by its own date so a day can't be added twice:
/// ```
/// groups/{groupId}/scheduleDays/{yyyy-MM-dd}: {
///   date: Timestamp,   // midnight local time of that day
/// }
/// ```
class ScheduleDay {
  ScheduleDay({required this.key, required this.date});

  final String key;
  final DateTime date;

  factory ScheduleDay.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return ScheduleDay(
      key: doc.id,
      date: (data['date'] as Timestamp?)?.toDate() ?? DateTime.parse(doc.id),
    );
  }
}

/// Backed by a document in the `groups/{groupId}/scheduleItems` subcollection:
/// ```
/// groups/{groupId}/scheduleItems/{itemId}: {
///   day: 'yyyy-MM-dd',   // the ScheduleDay this item belongs to
///   type: 'flight' | 'hotel' | 'activity',
///   title: string,
///   details: string,
///   addedBy: uid,
///   status: 'suggested' | 'approved',   // missing on legacy docs = approved
///   createdAt: Timestamp,
///   source: 'ai',              // optional: set on AI-recommended items
///   sourceDestination: string, // optional: destination name of an AI item
///   location: { name, address, latitude, longitude }, // optional
///   cost: number, // optional USD travel cost, copied to expenses on approval
/// }
/// ```
class ScheduleItem {
  ScheduleItem({
    required this.id,
    required this.day,
    required this.type,
    required this.title,
    required this.details,
    this.addedBy = '',
    this.status = ScheduleItemStatus.approved,
    this.source,
    this.location,
  });

  final String id;
  final String day;
  final ScheduleItemType type;
  final String title;
  final String details;
  final TripLocation? location;

  /// Uid of the group member who added this item; empty on legacy docs.
  final String addedBy;

  final ScheduleItemStatus status;

  /// `'ai'` for recommended items; null on manual and legacy docs.
  final String? source;

  bool get isSuggestion => status == ScheduleItemStatus.suggested;

  bool get isFromAi => source == 'ai';

  factory ScheduleItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return ScheduleItem(
      id: doc.id,
      day: data['day'] as String? ?? '',
      type: scheduleItemTypeFromString(data['type'] as String?),
      title: data['title'] as String? ?? '',
      details: data['details'] as String? ?? '',
      addedBy: data['addedBy'] as String? ?? '',
      status: scheduleItemStatusFromString(data['status'] as String?),
      source: data['source'] as String?,
      location: TripLocation.fromMap(data['location']),
    );
  }
}
