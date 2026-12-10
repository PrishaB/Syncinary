import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncinary/models/hotel_selection.dart';
import 'package:syncinary/models/schedule.dart';
import 'package:syncinary/models/travel_cost.dart';
import 'package:syncinary/services/expense_service.dart';
import 'package:syncinary/services/schedule_service.dart';

void main() {
  late FakeFirebaseFirestore db;
  late ScheduleService schedule;
  late ExpenseService expenses;
  setUp(() async {
    db = FakeFirebaseFirestore();
    final auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'admin'),
    );
    schedule = ScheduleService(firestore: db, auth: auth);
    expenses = ExpenseService(firestore: db, auth: auth);
    await db.collection('groups').doc('trip').set({
      'memberIds': ['admin', 'member'],
      'members': {
        'admin': {'username': 'Admin', 'role': 'admin'},
        'member': {'username': 'Member', 'role': 'user'},
      },
    });
  });

  for (final type in [ScheduleItemType.flight, ScheduleItemType.hotel]) {
    test(
      '[103-3] Adding a priced ${type.name} creates one evenly split expense',
      () async {
        await schedule.addItem(
          'trip',
          date: DateTime(2027, 1, 10),
          type: type,
          title: 'Travel',
          cost: 301.01,
        );
        final item = (await schedule.itemsStream('trip').first).single;
        final expense = (await expenses.expensesStream('trip').first).single;
        expect(expense.id, item.id);
        expect(expense.name, 'Travel');
        expect(expense.amount, 301.01);
        expect(expense.split.amountsFor(expense.amount), {
          'admin': 150.51,
          'member': 150.50,
        });
        expect(expense.splitPercentages, isNull);
      },
    );
  }

  test('[103-3] Suggestions copy their cost only on approval, once', () async {
    final member = ScheduleService(
      firestore: db,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'member')),
    );
    await member.addItem(
      'trip',
      date: DateTime(2027, 1, 10),
      type: ScheduleItemType.hotel,
      title: 'Stay',
      cost: 600,
      status: ScheduleItemStatus.suggested,
    );
    expect(await expenses.expensesStream('trip').first, isEmpty);
    final item = (await schedule.itemsStream('trip').first).single;
    await schedule.approveItem('trip', item.id);
    await schedule.approveItem('trip', item.id);
    final expense = (await expenses.expensesStream('trip').first).single;
    expect(expense.amount, 600);
    expect(expense.addedBy, 'admin');
    expect(expense.splitWith, ['admin', 'member']);
  });

  test(
    '[103-3] Missing prices save travel without inventing an expense',
    () async {
      await schedule.addItem(
        'trip',
        date: DateTime(2027, 1, 10),
        type: ScheduleItemType.flight,
        title: 'Flight',
      );
      expect(await expenses.expensesStream('trip').first, isEmpty);
      expect(await schedule.itemsStream('trip').first, hasLength(1));
    },
  );

  test(
    '[103-3] Failed expense preparation leaves no partial itinerary item',
    () async {
      await db.collection('groups').doc('trip').delete();
      await expectLater(
        schedule.addItem(
          'trip',
          date: DateTime(2027, 1, 10),
          type: ScheduleItemType.flight,
          title: 'Flight',
          cost: 300,
        ),
        throwsStateError,
      );
      expect(await schedule.itemsStream('trip').first, isEmpty);
      expect(await schedule.daysStream('trip').first, isEmpty);
      expect(await expenses.expensesStream('trip').first, isEmpty);
    },
  );

  test(
    '[103-3] Price parsing rejects unavailable, foreign, and invalid costs',
    () {
      expect(travelCost(r'$1,234.56'), 1234.56);
      expect(travelCost('USD 150'), 150);
      expect(travelCost(123.456), 123.46);
      for (final value in [
        null,
        'N/A',
        '€150',
        '-20',
        r'$12,34',
        'from 200',
        double.nan,
        double.infinity,
        -1,
        0,
      ]) {
        expect(travelCost(value), isNull, reason: '$value');
      }
    },
  );

  test(
    '[103-3] Hotel costs use the stay total or nightly price times calendar nights',
    () {
      HotelSelection stay(Map<String, dynamic> hotel) => HotelSelection(
        hotel: hotel,
        checkIn: DateTime(2027, 3, 13),
        checkOut: DateTime(2027, 3, 16),
        destination: 'Chicago',
        adults: 2,
      );
      expect(
        stay({
          'total_rate': {'extracted_lowest': 500},
          'rate_per_night': {'lowest': r'$150'},
        }).totalCost,
        500,
      );
      expect(
        stay({
          'rate_per_night': {'lowest': r'$150'},
        }).totalCost,
        450,
      );
      expect(
        stay({
          'rate_per_night': {'lowest': 'Unavailable'},
        }).totalCost,
        isNull,
      );
    },
  );
}
