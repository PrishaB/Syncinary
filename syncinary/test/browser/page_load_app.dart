// Browser-only N-101-1 entry point. Never shipped as the production entry point.
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:syncinary/pages/flight_search.dart';
import 'package:syncinary/pages/groups/group_detail_page.dart';
import 'package:syncinary/pages/groups/group_preferences_page.dart';
import 'package:syncinary/pages/groups/join_group_page.dart';
import 'package:syncinary/pages/groups/my_groups_page.dart';
import 'package:syncinary/pages/hotel_search.dart';
import 'package:syncinary/pages/itinerary_builder.dart';
import 'package:syncinary/pages/login_page.dart';
import 'package:syncinary/pages/onboarding_page.dart';
import 'package:syncinary/pages/schedule_builder_page.dart';
import 'package:syncinary/pages/signup_page.dart';
import 'package:syncinary/pages/trip_expenses_page.dart';
import 'package:syncinary/pages/trip_map_page.dart';
import 'package:syncinary/pages/user_preferences_page.dart';
import 'package:syncinary/pages/verify_email_page.dart';
import 'package:syncinary/theme/app_theme.dart';

import 'page_load_data.dart';

@JS('window.pageLoadNavigate')
external set _navigate(JSFunction value);
@JS('window.pageLoadIdle')
external set _idle(JSFunction value);
@JS('window.pageLoadMetadata')
external set _metadata(JSString value);
@JS('window.pageLoadReady')
external set _ready(JSString value);
@JS('window.pageLoadError')
external set _error(JSString value);

void main() {
  WidgetsFlutterBinding.ensureInitialized().ensureSemantics();
  FlutterError.onError = (details) {
    _error = details.exceptionAsString().toJS;
    FlutterError.presentError(details);
  };
  final data = PageLoadData(
    large: Uri.base.queryParameters['dataset'] == 'large',
  )..prepare();
  final schedule = BenchmarkSchedule(data);
  final groups = BenchmarkGroups(data, schedule);
  final preferences = BenchmarkPreferences(data);
  final group = data.groups.first;
  final pages = <String, Widget Function()>{
    'login': () => LoginPage(auth: data.auth, groupService: groups),
    'signup': () => SignUpPage(auth: data.auth, groupService: groups),
    'verify': () => VerifyEmailPage(auth: data.auth, groupService: groups),
    'onboarding': () => OnboardingPage(groupService: groups),
    'groups': () => MyGroupsPage(service: groups),
    'join': () => JoinGroupPage(service: groups),
    'detail': () => GroupDetailPage(
      group: group,
      service: groups,
      preferencesService: preferences,
    ),
    'preferences': () => UserPreferencesPage(service: preferences),
    'expenses': () =>
        TripExpensesPage(group: group, service: BenchmarkExpenses(data)),
    'schedule': () => ScheduleBuilderPage(
      group: group,
      service: schedule,
      recommendationService: BenchmarkRecommendations(),
    ),
    'group-preferences': () => GroupPreferencesPage(
      groupId: group.id,
      groupName: group.name,
      service: schedule.groupPreferencesService,
    ),
    'map': () => TripMapPage(
      group: group,
      service: schedule,
      tileProvider: BenchmarkTiles(),
    ),
    'flight-form': () => const itinerary_builder(),
    'flights': () => flight_search(
      title: 'Flight Results',
      initialResults: data.flights,
      origin: 'ORD',
      destination: 'SEA',
      departureDate: '2027-01-01',
    ),
    'hotel-form': () =>
        const itinerary_builder(initialSearchType: SearchType.hotels),
    'hotels': () => HotelSearch(initialResults: data.hotels),
    // Negative control: the title appears immediately but its data takes >2s.
    'slow-groups': () => MyGroupsPage(
      service: BenchmarkGroups(
        data,
        schedule,
        delay: const Duration(milliseconds: 2300),
      ),
    ),
  };
  final navigator = GlobalKey<NavigatorState>();
  _metadata = jsonEncode({
    'release': kReleaseMode,
    'counts': data.counts,
    'pages': pages.keys.where((name) => name != 'slow-groups').toList(),
  }).toJS;
  _idle = (() => SchedulerBinding.instance.transientCallbackCount == 0).toJS;
  _navigate = ((JSString destination) {
    final name = destination.toDart;
    final builder = pages[name];
    if (builder == null) throw ArgumentError('Unknown benchmark page: $name');
    _ready = ''.toJS;
    final route = MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => builder(),
    );
    navigator.currentState!.pushReplacement(route);
    void completed(AnimationStatus status) {
      if (status != AnimationStatus.completed) return;
      route.animation!.removeStatusListener(completed);
      _ready = name.toJS;
    }

    route.animation!.addStatusListener(completed);
  }).toJS;
  runApp(
    MaterialApp(
      navigatorKey: navigator,
      theme: buildAppTheme(),
      home: pages['login']!(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => _ready = 'login'.toJS);
}
