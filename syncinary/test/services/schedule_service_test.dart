import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:syncinary/models/group.dart';
import 'package:syncinary/models/schedule.dart';
import 'package:syncinary/models/trip_location.dart';
import 'package:syncinary/services/group_service.dart';
import 'package:syncinary/services/schedule_service.dart';

MockFirebaseAuth _auth(String uid) => MockFirebaseAuth(
      mockUser: MockUser(uid: uid, email: '$uid@syncinary.app', displayName: uid),
      signedIn: true,
    );

ScheduleService _schedule(FakeFirebaseFirestore firestore, {String uid = 'me-uid'}) =>
    ScheduleService(firestore: firestore, auth: _auth(uid));

const _eiffel = TripLocation(
  name: 'Eiffel Tower',
  address: 'Champ de Mars, Paris',
  latitude: 48.8584,
  longitude: 2.2945,
);

CollectionReference<Map<String, dynamic>> _items(FakeFirebaseFirestore f, String groupId) =>
    f.collection('groups').doc(groupId).collection('scheduleItems');

CollectionReference<Map<String, dynamic>> _days(FakeFirebaseFirestore f, String groupId) =>
    f.collection('groups').doc(groupId).collection('scheduleDays');

void main() {
  // ── 101-4: itinerary data model ──

  group('[101-4] itinerary data model', () {
    test('[101-4] Two items at the same location are both kept, each with its location',
        () async {
      final firestore = FakeFirebaseFirestore();
      final schedule = _schedule(firestore);

      await schedule.addItem('paris',
          date: DateTime(2026, 6, 1),
          type: ScheduleItemType.activity,
          title: 'Eiffel Tower at sunrise',
          location: _eiffel);
      await schedule.addItem('paris',
          date: DateTime(2026, 6, 1),
          type: ScheduleItemType.activity,
          title: 'Eiffel Tower dinner',
          location: _eiffel);

      final items = await schedule.itemsStream('paris').first;
      expect(items.map((i) => i.title),
          unorderedEquals(['Eiffel Tower at sunrise', 'Eiffel Tower dinner']));
      for (final item in items) {
        expect(item.day, '2026-06-01');
        expect(item.location, isNotNull);
        expect(item.location!.name, 'Eiffel Tower');
        expect(item.location!.address, 'Champ de Mars, Paris');
        expect(item.location!.latitude, 48.8584);
        expect(item.location!.longitude, 2.2945);
      }
      // Both items share one day.
      expect((await _days(firestore, 'paris').get()).docs.map((d) => d.id), ['2026-06-01']);
    });

    test('[101-4] addItem with an invalid location throws and writes no item or day', () async {
      final firestore = FakeFirebaseFirestore();
      final schedule = _schedule(firestore);

      for (final bad in const [
        TripLocation(name: 'Nowhere', latitude: 91, longitude: 0),
        TripLocation(name: 'Nowhere', latitude: 0, longitude: -181),
        TripLocation(name: 'Nowhere', latitude: double.nan, longitude: 0),
      ]) {
        expect(
          () => schedule.addItem('paris',
              date: DateTime(2026, 6, 1),
              type: ScheduleItemType.activity,
              title: 'Bad place',
              location: bad),
          throwsArgumentError,
        );
      }

      expect((await _items(firestore, 'paris').get()).docs, isEmpty);
      expect((await _days(firestore, 'paris').get()).docs, isEmpty);
    });

    test('[101-4] updateItem with an invalid location throws and leaves the item unchanged',
        () async {
      final firestore = FakeFirebaseFirestore();
      final schedule = _schedule(firestore);
      await schedule.addItem('paris',
          date: DateTime(2026, 6, 1),
          type: ScheduleItemType.activity,
          title: 'Louvre',
          location: _eiffel);
      final id = (await _items(firestore, 'paris').get()).docs.single.id;

      await expectLater(
        schedule.updateItem('paris', id,
            date: DateTime(2026, 6, 2),
            title: 'Moved',
            details: '',
            location: const TripLocation(name: 'Bad', latitude: 200, longitude: 0)),
        throwsArgumentError,
      );

      final item = (await schedule.itemsStream('paris').first).single;
      expect(item.title, 'Louvre');
      expect(item.day, '2026-06-01');
      expect(item.location!.name, 'Eiffel Tower');
    });

    test('[101-4] A stored location that is out of range or malformed reads as no location',
        () async {
      final firestore = FakeFirebaseFirestore();
      final items = _items(firestore, 'paris');
      await items.doc('a').set({
        'day': '2026-06-01',
        'title': 'Out of range',
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'location': {'name': 'X', 'latitude': 95, 'longitude': 0},
      });
      await items.doc('b').set({
        'day': '2026-06-01',
        'title': 'Wrong types',
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 2)),
        'location': {'name': 'X', 'latitude': '48.8', 'longitude': '2.2'},
      });

      final read = await _schedule(firestore).itemsStream('paris').first;
      expect(read.map((i) => i.location), [isNull, isNull]);
    });

    test('[101-4] Adding the same date twice keeps one day, and days are ordered by date',
        () async {
      final firestore = FakeFirebaseFirestore();
      final schedule = _schedule(firestore);

      await schedule.addDay('paris', DateTime(2026, 6, 3));
      await schedule.addDay('paris', DateTime(2026, 6, 1));
      await schedule.addDay('paris', DateTime(2026, 6, 3, 18, 30)); // same day, later time
      await schedule.addDay('paris', DateTime(2026, 5, 31));

      final days = await schedule.daysStream('paris').first;
      expect(days.map((d) => d.key), ['2026-05-31', '2026-06-01', '2026-06-03']);
      expect(days.map((d) => d.date), [
        DateTime(2026, 5, 31),
        DateTime(2026, 6, 1),
        DateTime(2026, 6, 3),
      ]);
    });

    test('[101-4] An item added late in the evening lands on that calendar day', () async {
      final firestore = FakeFirebaseFirestore();
      final schedule = _schedule(firestore);

      await schedule.addItem('paris',
          date: DateTime(2026, 6, 1, 23, 59),
          type: ScheduleItemType.flight,
          title: 'Red-eye to Rome');

      final item = (await schedule.itemsStream('paris').first).single;
      expect(item.day, '2026-06-01');
      final day = (await schedule.daysStream('paris').first).single;
      expect(day.date, DateTime(2026, 6, 1));
    });
  });

  // ── 402-2: creating a trip ──

  test('[402-2] Creating a trip stores the group, its days and items, and reads them back',
      () async {
    final firestore = FakeFirebaseFirestore();
    await firestore.collection('users').doc('me-uid').set({
      'username': 'You',
      'email': 'me-uid@syncinary.app',
    });
    final groups = GroupService(firestore: firestore, auth: _auth('me-uid'));
    final schedule = _schedule(firestore);

    final trip = await groups.createGroup('Paris 2026');
    await schedule.addItem(trip.id,
        date: DateTime(2026, 6, 1),
        type: ScheduleItemType.flight,
        title: 'JFK to CDG',
        details: 'AF 23, departs 18:30');
    await schedule.addItem(trip.id,
        date: DateTime(2026, 6, 1),
        type: ScheduleItemType.hotel,
        title: 'Hotel Le Marais');
    await schedule.addItem(trip.id,
        date: DateTime(2026, 6, 2),
        type: ScheduleItemType.activity,
        title: 'Eiffel Tower',
        location: _eiffel);

    // The group, read back from Firestore.
    final stored = Group.fromDoc(await firestore.collection('groups').doc(trip.id).get());
    expect(stored.name, 'Paris 2026');
    expect(stored.inviteCode, trip.inviteCode);
    expect(stored.members.single.id, 'me-uid');
    expect(stored.members.single.role, GroupRole.admin);

    // Its days, in date order.
    final days = await schedule.daysStream(trip.id).first;
    expect(days.map((d) => d.key), ['2026-06-01', '2026-06-02']);

    // Its items, with every field the trip needs.
    final items = await schedule.itemsStream(trip.id).first;
    expect(items, hasLength(3));
    final byTitle = {for (final i in items) i.title: i};
    expect(byTitle['JFK to CDG']!.type, ScheduleItemType.flight);
    expect(byTitle['JFK to CDG']!.details, 'AF 23, departs 18:30');
    expect(byTitle['JFK to CDG']!.day, '2026-06-01');
    expect(byTitle['Hotel Le Marais']!.type, ScheduleItemType.hotel);
    expect(byTitle['Hotel Le Marais']!.day, '2026-06-01');
    expect(byTitle['Eiffel Tower']!.type, ScheduleItemType.activity);
    expect(byTitle['Eiffel Tower']!.day, '2026-06-02');
    expect(byTitle['Eiffel Tower']!.location!.name, 'Eiffel Tower');
    for (final item in items) {
      expect(item.addedBy, 'me-uid');
      expect(item.status, ScheduleItemStatus.approved);
    }
  });

  test('[402-2] A new trip has no days or items, and other trips are untouched', () async {
    final firestore = FakeFirebaseFirestore();
    await firestore.collection('users').doc('me-uid').set({'username': 'You'});
    final groups = GroupService(firestore: firestore, auth: _auth('me-uid'));
    final schedule = _schedule(firestore);

    final paris = await groups.createGroup('Paris 2026');
    await schedule.addItem(paris.id,
        date: DateTime(2026, 6, 1), type: ScheduleItemType.activity, title: 'Louvre');
    final rome = await groups.createGroup('Rome 2027');

    expect(await schedule.daysStream(rome.id).first, isEmpty);
    expect(await schedule.itemsStream(rome.id).first, isEmpty);
    expect((await schedule.itemsStream(paris.id).first).single.title, 'Louvre');
  });
}
