// Release-compatible, offline service boundaries for the N-101-1 benchmark.
// Unexpected calls fail instead of silently reaching Firebase or an API.
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:syncinary/models/expense.dart';
import 'package:syncinary/models/group.dart';
import 'package:syncinary/models/group_preferences_summary.dart';
import 'package:syncinary/models/schedule.dart';
import 'package:syncinary/models/trip_location.dart';
import 'package:syncinary/models/user_preferences.dart';
import 'package:syncinary/services/expense_service.dart';
import 'package:syncinary/services/group_preferences_service.dart';
import 'package:syncinary/services/group_service.dart';
import 'package:syncinary/services/recommendation_service.dart';
import 'package:syncinary/services/schedule_service.dart';
import 'package:syncinary/services/user_preferences_service.dart';

class PageLoadData {
  PageLoadData({required bool large})
    : counts = {
        'groups': large ? 100 : 3,
        'members': large ? 20 : 4,
        'invites': large ? 30 : 2,
        'days': large ? 14 : 3,
        'itemsPerDay': large ? 10 : 2,
        'expenses': large ? 100 : 5,
        'searchResults': large ? 50 : 5,
      };

  final Map<String, int> counts;
  final FirebaseAuth auth = MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: 'traveler-0', email: 'traveler@example.com'),
  );
  late final members = List.generate(
    counts['members']!,
    (i) => GroupMember(
      id: 'traveler-$i',
      username: 'Traveler $i',
      email: 'traveler$i@example.com',
      role: i == 0 ? GroupRole.admin : GroupRole.user,
    ),
  );
  late final groups = List.generate(
    counts['groups']!,
    (i) => Group(
      id: 'trip-$i',
      name: 'Trip $i',
      members: members,
      inviteCode: 'TRIP$i',
    ),
  );
  late final invites = List.generate(
    counts['invites']!,
    (i) => GroupInvite(
      id: 'invite-$i',
      senderUsername: 'Host $i',
      groupId: 'invited-$i',
      groupName: 'Invited trip $i',
      role: GroupRole.user,
    ),
  );
  late final days = List.generate(counts['days']!, (i) {
    final date = DateTime(2027, 1, 1 + i);
    return ScheduleDay(key: scheduleDayKey(date), date: date);
  });
  late final items = [
    for (final day in days)
      for (var i = 0; i < counts['itemsPerDay']!; i++)
        ScheduleItem(
          id: '${day.key}-$i',
          day: day.key,
          type: ScheduleItemType.activity,
          title: 'Activity $i',
          details: 'Explore the city',
          addedBy: 'traveler-0',
          location: TripLocation(
            name: 'Stop $i',
            latitude: 47.60 + i * .002,
            longitude: -122.33 + i * .002,
          ),
        ),
  ];
  late final expenses = List.generate(
    counts['expenses']!,
    (i) => Expense(
      id: 'expense-$i',
      name: 'Expense $i',
      amount: 25.0 + i,
      addedBy: 'traveler-0',
      addedByUsername: 'Traveler 0',
      splitWith: members.map((m) => m.id).toList(),
    ),
  );
  final preferences = UserPreferences.fromMap({
    'budgetPerPersonUsd': 1500,
    'activities': ['Hiking', 'Food & dining'],
    'dietaryNeeds': ['Vegetarian'],
    'tripPace': 'Balanced',
  });
  late final flights = List.generate(
    counts['searchResults']!,
    (i) => {
      'flights': [
        {
          'airline': 'Benchmark Air $i',
          'departure_airport': {'id': 'ORD', 'time': '2027-01-01 08:00'},
          'arrival_airport': {'id': 'SEA', 'time': '2027-01-01 10:15'},
        },
      ],
      'price': 325 + i,
      'total_duration': 255,
    },
  );
  late final hotels = List.generate(
    counts['searchResults']!,
    (i) => {
      'name': 'Benchmark Hotel $i',
      'overall_rating': 4.8,
      'reviews': 1284,
      'hotel_class': 4,
      'rate_per_night': {'lowest': '\$249'},
    },
  );

  // Models are prepared before timing; service delivery remains asynchronous.
  void prepare() {
    groups;
    invites;
    days;
    items;
    expenses;
    preferences;
    flights;
    hotels;
  }
}

mixin _UnsupportedCalls {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Unexpected benchmark service call: ${invocation.memberName}',
  );
}

class BenchmarkGroups with _UnsupportedCalls implements GroupService {
  BenchmarkGroups(
    this.data,
    this.scheduleService, {
    this.delay = Duration.zero,
  });
  final PageLoadData data;
  final Duration delay;
  @override
  final ScheduleService scheduleService;
  @override
  FirebaseAuth get auth => data.auth;
  @override
  String get currentUserId => 'traveler-0';
  @override
  String get currentUserEmail => 'traveler@example.com';
  @override
  GroupRole roleOf(Group group) => GroupRole.admin;
  @override
  bool isAdmin(Group group) => true;
  @override
  Stream<List<Group>> myGroupsStream() =>
      Stream.fromFuture(Future.delayed(delay, () => data.groups));
  @override
  Stream<Group?> groupStream(String groupId) => Stream.value(data.groups.first);
  @override
  Stream<List<GroupInvite>> pendingInvitesStream() =>
      Stream.value(data.invites);
}

class BenchmarkSchedule with _UnsupportedCalls implements ScheduleService {
  BenchmarkSchedule(this.data);
  final PageLoadData data;
  @override
  String get currentUserId => 'traveler-0';
  @override
  late final GroupPreferencesService groupPreferencesService =
      BenchmarkGroupPreferences(data);
  @override
  Future<void> removeEmptyDays(String groupId) async {}
  @override
  Stream<List<ScheduleDay>> daysStream(String groupId) =>
      Stream.value(data.days);
  @override
  Stream<List<ScheduleItem>> itemsStream(String groupId) =>
      Stream.value(data.items);
}

class BenchmarkExpenses with _UnsupportedCalls implements ExpenseService {
  BenchmarkExpenses(this.data);
  final PageLoadData data;
  @override
  String get currentUserId => 'traveler-0';
  @override
  Stream<List<Expense>> expensesStream(String groupId) =>
      Stream.value(data.expenses);
}

class BenchmarkPreferences
    with _UnsupportedCalls
    implements UserPreferencesService {
  BenchmarkPreferences(this.data);
  final PageLoadData data;
  @override
  String get currentUserId => 'traveler-0';
  @override
  Future<UserPreferences> load() async => data.preferences;
}

class BenchmarkGroupPreferences
    with _UnsupportedCalls
    implements GroupPreferencesService {
  BenchmarkGroupPreferences(this.data);
  final PageLoadData data;
  @override
  Stream<GroupPreferencesSummary?> watchSummary(String groupId) => Stream.value(
    GroupPreferencesSummary.fromPreferences(
      data.members.map((_) => data.preferences),
    ),
  );
}

class BenchmarkRecommendations
    with _UnsupportedCalls
    implements RecommendationService {
  @override
  Future<RecommendationResult> loadLatestSaved(String groupId) async =>
      const NoSavedRecommendation();

  @override
  Future<RecommendationResult> fetchRecommendations(
    SearchContext context,
  ) async => const RecommendationFailure(
    RecommendationError.emptyPayload,
    'Offline fixture',
  );
}

class BenchmarkTiles extends TileProvider {
  final _image = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _image;
}
