import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/group.dart';
import '../models/schedule.dart';
import '../models/travel_cost.dart';
import 'group_preferences_service.dart';
import '../models/trip_location.dart';
import 'recommendation_to_schedule.dart';

/// Firestore-backed data access for a trip's day-by-day schedule.
///
/// Accepts [FirebaseFirestore] / [FirebaseAuth] via constructor (mirroring
/// [ExpenseService]) so tests can pass fakes.
///
/// Schema is documented on [ScheduleDay] and [ScheduleItem] in
/// `models/schedule.dart`.
class ScheduleService {
  ScheduleService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String get currentUserId => _auth.currentUser!.uid;

  GroupPreferencesService get groupPreferencesService =>
      GroupPreferencesService(firestore: _firestore, auth: _auth);

  DocumentReference<Map<String, dynamic>> _group(String groupId) =>
      _firestore.collection('groups').doc(groupId);

  CollectionReference<Map<String, dynamic>> _days(String groupId) =>
      _group(groupId).collection('scheduleDays');

  CollectionReference<Map<String, dynamic>> _items(String groupId) =>
      _group(groupId).collection('scheduleItems');

  Stream<List<ScheduleDay>> daysStream(String groupId) {
    return _days(groupId)
        .orderBy('date')
        .snapshots()
        .map((snap) => snap.docs.map(ScheduleDay.fromDoc).toList());
  }

  Stream<List<ScheduleItem>> itemsStream(String groupId) {
    return _items(groupId)
        .orderBy('createdAt')
        .snapshots()
        .map((snap) => snap.docs.map(ScheduleItem.fromDoc).toList());
  }

  /// Adding a day that already exists is a no-op (the doc id is the date).
  Future<void> addDay(String groupId, DateTime date) {
    final batch = _firestore.batch();
    _setDay(batch, groupId, date);
    return batch.commit();
  }

  /// Writes the day doc for [date] into [batch] and returns its key.
  String _setDay(WriteBatch batch, String groupId, DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final key = scheduleDayKey(day);
    batch.set(_days(groupId).doc(key), {'date': Timestamp.fromDate(day)});
    return key;
  }

  /// Admin only: removes the day and every item scheduled on it.
  Future<void> deleteDay(String groupId, String dayKey) async {
    final items = await _items(groupId).where('day', isEqualTo: dayKey).get();
    final batch = _firestore.batch();
    for (final doc in items.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_days(groupId).doc(dayKey));
    await batch.commit();
  }

  /// Adds an item on [date], creating that day if the trip doesn't have it yet.
  ///
  /// Members add with [ScheduleItemStatus.suggested]; only the admin may add
  /// [ScheduleItemStatus.approved] items (the Firestore rules enforce this).
  Future<void> addItem(
    String groupId, {
    required DateTime date,
    required ScheduleItemType type,
    required String title,
    String details = '',
    ScheduleItemStatus status = ScheduleItemStatus.approved,
    TripLocation? location,
    double? cost,
  }) {
    if (location != null && !location.isValid) {
      throw ArgumentError('Invalid trip location');
    }
    if (cost != null &&
        (travelCost(cost) == null || type == ScheduleItemType.activity)) {
      throw ArgumentError('Enter a valid flight or hotel cost.');
    }
    final batch = _firestore.batch();
    final dayKey = _setDay(batch, groupId, date);
    final item = _items(groupId).doc();
    batch.set(item, {
      ..._itemData(dayKey, type, title, details, status),
      if (location != null) 'location': location.toMap(),
      if (cost != null) 'cost': travelCost(cost),
    });
    if (cost != null && status == ScheduleItemStatus.approved) {
      return _commitWithExpense(batch, groupId, item.id, title, cost);
    }
    return batch.commit();
  }

  Map<String, dynamic> _travelExpenseData(
    Group group,
    String itemId,
    String title,
    double cost,
  ) {
    final member = group.memberById(currentUserId);
    if (member == null) throw StateError('You are no longer in this group.');
    return {
      'name': title.trim(),
      'amount': travelCost(cost),
      'addedBy': currentUserId,
      'addedByUsername': member.username,
      'splitWith': group.members.map((member) => member.id).toList(),
      'scheduleItemId': itemId,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  Future<void> _commitWithExpense(
    WriteBatch batch,
    String groupId,
    String itemId,
    String title,
    double cost,
  ) async {
    final group = Group.fromDoc(await _group(groupId).get());
    batch.set(
      _group(groupId).collection('expenses').doc(itemId),
      _travelExpenseData(group, itemId, title, cost),
    );
    await batch.commit();
  }

  /// Most writes Firestore allows in one batch.
  static const maxBatchWrites = 500;

  /// Adds every item, and the days they need, in one atomic batch, tagged as
  /// AI-sourced from [sourceDestination], with each item's location when it
  /// has one. Throws [ArgumentError], writing nothing, if that would exceed
  /// [maxBatchWrites] or an item's location is invalid.
  Future<void> addItems(
    String groupId,
    List<PendingScheduleItem> items, {
    required ScheduleItemStatus status,
    required String sourceDestination,
  }) {
    if (items.isEmpty) return Future.value();
    final dayKeys = {for (final item in items) scheduleDayKey(item.date)};
    if (items.length + dayKeys.length > maxBatchWrites) {
      throw ArgumentError('Too many schedule items for one batch');
    }
    if (items.any((item) => item.location?.isValid == false)) {
      throw ArgumentError('Invalid trip location');
    }
    final batch = _firestore.batch();
    final seen = <String>{};
    for (final item in items) {
      final dayKey = scheduleDayKey(item.date);
      if (seen.add(dayKey)) _setDay(batch, groupId, item.date);
      batch.set(_items(groupId).doc(), {
        ..._itemData(dayKey, item.type, item.title, item.details, status),
        'source': 'ai',
        'sourceDestination': sourceDestination,
        if (item.location != null) 'location': item.location!.toMap(),
      });
    }
    return batch.commit();
  }

  Map<String, dynamic> _itemData(
    String dayKey,
    ScheduleItemType type,
    String title,
    String details,
    ScheduleItemStatus status,
  ) => {
    'day': dayKey,
    'type': scheduleItemTypeToString(type),
    'title': title,
    'details': details,
    'addedBy': currentUserId,
    'status': scheduleItemStatusToString(status),
    'createdAt': FieldValue.serverTimestamp(),
  };

  /// Admin only: moves a suggestion onto the itinerary. Rejecting one is
  /// [deleteItem].
  Future<void> approveItem(
    String groupId,
    String itemId,
  ) => _firestore.runTransaction((transaction) async {
    final ref = _items(groupId).doc(itemId);
    final item = (await transaction.get(ref)).data();
    if (item == null) throw StateError('This itinerary item no longer exists.');
    if (item['status'] != 'suggested') return;
    final cost = travelCost(item['cost']);
    if (cost != null && (item['type'] == 'flight' || item['type'] == 'hotel')) {
      final group = Group.fromDoc(await transaction.get(_group(groupId)));
      transaction.set(
        _group(groupId).collection('expenses').doc(itemId),
        _travelExpenseData(group, itemId, item['title'] as String, cost),
      );
    }
    transaction.update(ref, {'status': 'approved'});
  });

  /// Saves edits to an item, moving it to [date] (and creating that day) if
  /// the date changed. The day it moved from is removed if that left it empty.
  Future<void> updateItem(
    String groupId,
    String itemId, {
    required DateTime date,
    required String title,
    required String details,
    TripLocation? location,
    bool clearLocation = false,
  }) async {
    if (location != null && !location.isValid) {
      throw ArgumentError('Invalid trip location');
    }
    final ref = _items(groupId).doc(itemId);
    final oldDay = (await ref.get()).data()?['day'] as String?;
    final batch = _firestore.batch();
    final dayKey = _setDay(batch, groupId, date);
    batch.update(ref, {
      'day': dayKey,
      'title': title,
      'details': details,
      if (location != null) 'location': location.toMap(),
      if (clearLocation) 'location': FieldValue.delete(),
    });
    await batch.commit();
    if (oldDay != null && oldDay != dayKey) {
      await _removeDayIfEmpty(groupId, oldDay);
    }
  }

  /// Removes an item (also how a suggestion is rejected or withdrawn), and
  /// its day if nothing else is planned or suggested on it.
  Future<void> deleteItem(String groupId, String itemId) async {
    final ref = _items(groupId).doc(itemId);
    final day = (await ref.get()).data()?['day'] as String?;
    await ref.delete();
    if (day != null) await _removeDayIfEmpty(groupId, day);
  }

  /// Admin only: updates the location, preserving concurrent title/date edits.
  Future<void> setItemLocation(
    String groupId,
    String itemId,
    TripLocation location,
  ) async {
    if (!location.isValid) throw ArgumentError('Invalid trip location');
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Only trip admins can change locations.');
    await _firestore.runTransaction((transaction) async {
      final group = Group.fromDoc(await transaction.get(_group(groupId)));
      if (group.memberById(uid)?.role != GroupRole.admin) {
        throw StateError('Only trip admins can change locations.');
      }
      transaction.update(_items(groupId).doc(itemId), {
        'location': location.toMap(),
      });
    });
  }

  /// Admin only: deletes every day doc with nothing planned or suggested on
  /// it. Catches days emptied while cleanup couldn't run, e.g. a member
  /// withdrawing the last suggestion (members can't delete days).
  Future<void> removeEmptyDays(String groupId) async {
    final days = await _days(groupId).get();
    final items = await _items(groupId).get();
    final usedKeys = items.docs.map((d) => d.data()['day']).toSet();
    final empty = days.docs.where((d) => !usedKeys.contains(d.id)).toList();
    if (empty.isEmpty) return;
    final batch = _firestore.batch();
    for (final day in empty) {
      batch.delete(day.reference);
    }
    await batch.commit();
  }

  /// Deletes the day doc once no items are left on it. Only the admin may
  /// delete days, so when a member withdraws the last suggestion the doc
  /// stays; the page hides days without items, so it doesn't show either way.
  Future<void> _removeDayIfEmpty(String groupId, String dayKey) async {
    final remaining = await _items(
      groupId,
    ).where('day', isEqualTo: dayKey).limit(1).get();
    if (remaining.docs.isNotEmpty) return;
    try {
      await _days(groupId).doc(dayKey).delete();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
    }
  }
}
