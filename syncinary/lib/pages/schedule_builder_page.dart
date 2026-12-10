import 'package:flutter/material.dart';
import '../models/travel_cost.dart';
import '../widgets/page_body.dart';
import '../models/group.dart';
import '../models/schedule.dart';
import '../models/trip_location.dart';
import '../models/hotel_selection.dart';
import '../services/search_location_service.dart';
import '../services/hotel_place_service.dart';
import '../services/city_service.dart';
import '../services/place_service.dart';
import '../models/recommendation.dart';
import '../services/recommendation_service.dart';
import '../services/recommendation_to_schedule.dart';
import '../services/itinerary_place_resolver.dart';
import '../services/schedule_service.dart';
import '../theme/app_theme.dart';
import '../widgets/confirmation_dialog.dart';
import '../widgets/gradient_app_bar.dart';
import '../widgets/itinerary_preview_dialog.dart';
import 'groups/group_preferences_page.dart';
import '../widgets/trip_location_picker.dart';
import '../widgets/suggestions_section.dart';
import 'itinerary_builder.dart';
import 'amadeus_service.dart';
import 'trip_map_page.dart';

/// Itinerary landing page ("Schedule Builder"): an AI advisor panel (FR-104
/// suggestions for the group, via [SuggestionsSection]), the plan
/// for one selected day, and an "Add to Trip" panel with a button per item
/// type (activity, flight, hotel). Adding asks for the date, so days are
/// created as items land on them, and a day with nothing planned or suggested
/// on it is dropped from the schedule.
/// The schedule is shared by the whole group and live (Firestore via
/// [ScheduleService]), and every entry is labelled with the member who added
/// it. Members suggest; the admin decides: a member's item goes to the
/// Suggestions panel until the admin approves it into the Day Plan or rejects
/// it, and only the admin edits or removes what's on the itinerary. The
/// Firestore rules enforce the same split.
/// Panels stack below [_wideBreakpoint], add panel first, so the part
/// that does something stays on top at phone width.
const double _wideBreakpoint = 1120;

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "Monday, May 3rd"
String formatScheduleDay(DateTime date) {
  final d = date.day;
  final suffix = (d >= 11 && d <= 13)
      ? 'th'
      : switch (d % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '${_weekdays[date.weekday - 1]}, ${_months[date.month - 1]} $d$suffix';
}

/// Where "Plan Itinerary" on a trip goes.
class ScheduleBuilderPage extends StatefulWidget {
  const ScheduleBuilderPage({
    super.key,
    required this.group,
    ScheduleService? service,
    this.placeService,
    this.searchService,
    this.searchLocationService,
    this.hotelPlaceService,
    this.cityService,
    RecommendationService? recommendationService,
  }) : _service = service,
       _recommendationService = recommendationService;

  final Group group;
  final ScheduleService? _service;
  final PlaceService? placeService;
  final AmadeusService? searchService;
  final SearchLocationService? searchLocationService;
  final HotelPlaceService? hotelPlaceService;
  final CityService? cityService;
  final RecommendationService? _recommendationService;

  @override
  State<ScheduleBuilderPage> createState() => _ScheduleBuilderPageState();
}

class _ScheduleBuilderPageState extends State<ScheduleBuilderPage> {
  late final ScheduleService _service = widget._service ?? ScheduleService();
  late final SearchLocationService _searchLocations =
      widget.searchLocationService ??
      SearchLocationService(hotels: widget.hotelPlaceService);
  late final RecommendationService _recommendationService =
      widget._recommendationService ?? RecommendationService();
  // Created on first use, for placing AI items on the map.
  PlaceService? _ownPlaces;
  PlaceService get _places =>
      widget.placeService ?? (_ownPlaces ??= PlaceService());

  // Kept in state so the advisor survives the wide/narrow layout swap
  // instead of refetching from Gemini.
  final _advisorKey = GlobalKey();

  String get _groupId => widget.group.id;

  @override
  void initState() {
    super.initState();
    // Clear out days left empty (only the admin may delete days). Best
    // effort: empty days are hidden on the page anyway.
    if (_isAdmin) _service.removeEmptyDays(_groupId).catchError((_) {});
  }

  @override
  void dispose() {
    if (widget.searchLocationService == null) _searchLocations.dispose();
    _ownPlaces?.dispose();
    super.dispose();
  }

  /// The day shown in the Day Plan panel. Null, or a day that has since been
  /// removed, falls back to the first day of the trip.
  String? _selectedDayKey;

  ScheduleDay? _selectedDay(List<ScheduleDay> days) {
    for (final day in days) {
      if (day.key == _selectedDayKey) return day;
    }
    return days.isEmpty ? null : days.first;
  }

  void _selectDay(ScheduleDay day) => setState(() => _selectedDayKey = day.key);

  /// The trip's days, in order, keeping only those with something planned or
  /// suggested on them, so a day disappears as soon as its last item goes.
  /// Built from the items (not just the day docs) so a day still shows if its
  /// doc is missing.
  static List<ScheduleDay> _daysWithItems(
    List<ScheduleDay> dayDocs,
    List<ScheduleItem> items,
  ) {
    final docsByKey = {for (final d in dayDocs) d.key: d};
    final days = <ScheduleDay>[];
    for (final key in items.map((i) => i.day).toSet()) {
      final date = docsByKey[key]?.date ?? DateTime.tryParse(key);
      if (date != null) {
        days.add(docsByKey[key] ?? ScheduleDay(key: key, date: date));
      }
    }
    return days..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Only the admin adds straight to the itinerary, approves suggestions, and
  /// edits or removes itinerary items.
  bool get _isAdmin =>
      widget.group.memberById(_service.currentUserId)?.role == GroupRole.admin;

  void _openGroupPreferences() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GroupPreferencesPage(
          groupId: _groupId,
          groupName: widget.group.name,
          service: _service.groupPreferencesService,
        ),
      ),
    );
  }

  /// "Added by …" / "Suggested by …" for [item], or null for items saved
  /// before `addedBy` was read.
  String? _attribution(ScheduleItem item) {
    if (item.addedBy.isEmpty) return null;
    final verb = item.isSuggestion ? 'Suggested' : 'Added';
    if (item.addedBy == _service.currentUserId) return '$verb by you';
    final name =
        widget.group.memberById(item.addedBy)?.username ?? 'a former member';
    return '$verb by $name';
  }

  void _showError(String action, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Couldn\'t $action: $e')));
  }

  /// Maps [rec]'s plan for [dest] onto the schedule, previews it, then writes
  /// it in one batch. An undated plan counts from the first day on the
  /// schedule, or from a date the user picks when there is none.
  Future<void> _addRecommendation(
    Destination dest,
    Recommendation rec,
    List<ScheduleDay> days,
    List<ScheduleItem> items,
  ) async {
    final suggest = !_isAdmin;
    var mapping = scheduleItemsFor(
      rec,
      dest.id,
      tripStart: days.firstOrNull?.date,
      existing: items,
    );
    if (mapping is ScheduleMappingNeedsStartDate) {
      final now = DateTime.now();
      final start = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: DateTime(now.year - 1),
        lastDate: DateTime(now.year + 3),
        helpText: 'When does this plan start?',
      );
      if (start == null || !mounted) return;
      mapping = scheduleItemsFor(
        rec,
        dest.id,
        tripStart: start,
        existing: items,
      );
    }
    if (mapping is! ScheduleMappingReady || mapping.items.isEmpty) return;
    final ready = mapping;
    final selected = await showItineraryPreview(
      context,
      items: ready.items,
      skipped: ready.skippedDuplicates,
      suggest: suggest,
      formatDay: formatScheduleDay,
      // Looks up only the checked items, so they show on the trip map.
      resolve: (items, onProgress) => resolveItemLocations(
        items,
        destination: dest.name,
        search: _places.search,
        onProgress: onProgress,
      ),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    try {
      await _service.addItems(
        _groupId,
        selected,
        status: suggest
            ? ScheduleItemStatus.suggested
            : ScheduleItemStatus.approved,
        sourceDestination: dest.name,
      );
      if (!mounted) return;
      setState(() => _selectedDayKey = selected.first.dayKey);
      final n = selected.length;
      final skipped = ready.skippedDuplicates;
      final noun = n == 1 ? 'item' : 'items';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${suggest ? 'Suggested $n $noun for admin approval' : 'Added $n $noun to the itinerary'}'
            '${skipped > 0 ? ' ($skipped skipped as duplicates)' : ''}',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't add the plan. Try again.")),
      );
    }
  }

  Future<void> _deleteDay(ScheduleDay day) async {
    final confirmed = await showConfirmationDialog(
      context,
      message:
          'Remove ${formatScheduleDay(day.date)} and everything planned on it?',
      confirmLabel: 'Remove',
    );
    if (!confirmed) return;
    try {
      await _service.deleteDay(_groupId, day.key);
    } catch (e) {
      _showError('remove the day', e);
    }
  }

  /// Opens search, preserving any manual item form already open underneath.
  void _openSearch(SearchType searchType) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => itinerary_builder(
          initialSearchType: searchType,
          onFlightSelected: _addSelectedFlight,
          onHotelSelected: _addSelectedHotel,
          onFlightFlowCompleted: _returnToItinerary,
          onReturnToItinerary: _returnToItinerary,
          suggestFlight: !_isAdmin,
          suggestHotel: !_isAdmin,
          cityService: widget.cityService,
          service: widget.searchService,
        ),
      ),
    );
  }

  void _returnToItinerary() {
    if (!mounted) return;
    final itineraryRoute = ModalRoute.of(context);
    if (itineraryRoute == null) return;
    // Close the results, search form, and any underlying manual-entry dialog while
    // keeping this itinerary and any earlier group routes in place.
    Navigator.of(context).popUntil((route) => route == itineraryRoute);
  }

  Future<void> _addSelectedFlight(Map<String, dynamic> offer) async {
    try {
      final flights = offer['flights'] as List<dynamic>? ?? [];

      if (flights.isEmpty) {
        throw Exception('No flight details available.');
      }

      final first = flights.first;
      final last = flights.last;

      final departure = first['departure_airport'];
      final arrival = last['arrival_airport'];

      final origin = departure?['id']?.toString() ?? 'Unknown';
      final destination = arrival?['id']?.toString() ?? 'Unknown';

      final departureTime = departure?['time']?.toString();
      final arrivalTime = arrival?['time']?.toString();

      if (departureTime == null || DateTime.tryParse(departureTime) == null) {
        throw Exception('Flight departure date is missing or invalid.');
      }

      final date = DateTime.parse(departureTime);
      final airline = first['airline']?.toString() ?? 'Unknown airline';
      final flightNumber = first['flight_number']?.toString() ?? '';

      final price = offer['price']?.toString() ?? 'N/A';
      final stops = flights.length - 1;

      final title = '$airline $flightNumber: $origin → $destination';

      final details = [
        'Departure: $departureTime',
        'Arrival: ${arrivalTime ?? 'Unknown'}',
        'Stops: $stops',
        'Listed price: \$$price',
      ].join('\n');

      final suggest = !_isAdmin;

      final location = await _searchLocations.flightArrival(offer);
      await _service.addItem(
        _groupId,
        date: date,
        type: ScheduleItemType.flight,
        cost: offer['deferExpense'] == true ? null : travelCost(offer['price']),
        title: title,
        details: details,
        location: location,
        status: suggest
            ? ScheduleItemStatus.suggested
            : ScheduleItemStatus.approved,
      );

      if (!mounted) return;

      setState(() {
        _selectedDayKey = scheduleDayKey(date);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            suggest
                ? 'Flight suggested for admin approval.'
                : 'Flight added to itinerary!',
          ),
        ),
      );
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _addSelectedHotel(HotelSelection selection) async {
    if (!selection.checkOut.isAfter(selection.checkIn)) {
      throw ArgumentError('Check-out must be after check-in.');
    }
    final hotel = selection.hotel;
    final name = hotel['name']?.toString().trim() ?? '';
    if (name.isEmpty) throw ArgumentError('Hotel name is missing.');
    final location = await _searchLocations.hotel(hotel, selection.destination);
    final rate = hotel['rate_per_night'];
    final price = rate is Map ? rate['lowest'] : null;
    final suggest = !_isAdmin;
    await _service.addItem(
      _groupId,
      date: selection.checkIn,
      type: ScheduleItemType.hotel,
      cost: selection.totalCost,
      title: name.length > scheduleItemTitleMaxLength
          ? name.substring(0, scheduleItemTitleMaxLength)
          : name,
      details: [
        'Check-in: ${scheduleDayKey(selection.checkIn)}',
        'Check-out: ${scheduleDayKey(selection.checkOut)}',
        'Adults: ${selection.adults}',
        if (location.address.isNotEmpty) 'Address: ${location.address}',
        if (price != null) 'Listed price per night: $price',
      ].join('\n'),
      status: suggest
          ? ScheduleItemStatus.suggested
          : ScheduleItemStatus.approved,
      location: location,
    );
    if (!mounted) return;
    setState(() => _selectedDayKey = scheduleDayKey(selection.checkIn));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          suggest
              ? 'Hotel suggested for admin approval.'
              : 'Hotel added to itinerary!',
        ),
      ),
    );
  }

  /// Adds an item on the date picked in the dialog (defaulting to the day open
  /// in the Day Plan), then shows that day. The admin's item goes straight
  /// onto the itinerary; a member's becomes a suggestion.
  Future<void> _addItem(ScheduleItemType type, ScheduleDay? selectedDay) async {
    final suggest = !_isAdmin;
    final result = await _showItemDialog(
      context,
      type: type,
      suggest: suggest,
      placeService: widget.placeService,
      initialDate: selectedDay?.date ?? DateTime.now(),
      search: switch (type) {
        ScheduleItemType.flight => (
          label: 'Search flights',
          onTap: () => _openSearch(SearchType.flights),
        ),
        ScheduleItemType.hotel => (
          label: 'Search hotels',
          onTap: () => _openSearch(SearchType.hotels),
        ),
        ScheduleItemType.activity => null,
      },
    );
    if (result == null) return;
    try {
      await _service.addItem(
        _groupId,
        date: result.date,
        type: type,
        title: result.title,
        details: result.details,
        location: result.location,
        status: suggest
            ? ScheduleItemStatus.suggested
            : ScheduleItemStatus.approved,
      );
      if (!mounted) return;
      setState(() => _selectedDayKey = scheduleDayKey(result.date));
      if (suggest) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Suggestion sent — the trip admin will approve or reject it.',
            ),
          ),
        );
      }
    } catch (e) {
      _showError(
        '${suggest ? 'suggest' : 'add'} the ${_typeInfo(type).noun}',
        e,
      );
    }
  }

  Future<void> _approveItem(ScheduleItem item) async {
    try {
      await _service.approveItem(_groupId, item.id);
      if (mounted) setState(() => _selectedDayKey = item.day);
    } catch (e) {
      _showError('approve the suggestion', e);
    }
  }

  /// Rejecting (admin) and withdrawing (the member who suggested it) both
  /// delete the suggestion.
  Future<void> _discardSuggestion(
    ScheduleItem item, {
    required bool reject,
  }) async {
    final confirmed = await showConfirmationDialog(
      context,
      message: reject
          ? 'Reject the suggestion "${item.title}"?'
          : 'Withdraw your suggestion "${item.title}"?',
      confirmLabel: reject ? 'Reject' : 'Withdraw',
    );
    if (!confirmed) return;
    try {
      await _service.deleteItem(_groupId, item.id);
    } catch (e) {
      _showError('${reject ? 'reject' : 'withdraw'} the suggestion', e);
    }
  }

  Future<void> _editItem(ScheduleItem item, DateTime currentDate) async {
    final result = await _showItemDialog(
      context,
      type: item.type,
      initialDate: currentDate,
      initialTitle: item.title,
      initialDetails: item.details,
      initialLocation: item.location,
      placeService: widget.placeService,
    );
    if (result == null) return;
    try {
      await _service.updateItem(
        _groupId,
        item.id,
        date: result.date,
        title: result.title,
        details: result.details,
        location: result.locationChanged ? result.location : null,
        clearLocation: result.locationChanged && result.location == null,
      );
      if (mounted) {
        setState(() => _selectedDayKey = scheduleDayKey(result.date));
      }
    } catch (e) {
      _showError('save the change', e);
    }
  }

  Future<void> _deleteItem(ScheduleItem item) async {
    final confirmed = await showConfirmationDialog(
      context,
      message: 'Remove "${item.title}" from the schedule?',
      confirmLabel: 'Remove',
    );
    if (!confirmed) return;
    try {
      await _service.deleteItem(_groupId, item.id);
    } catch (e) {
      _showError('remove the item', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GradientAppBar(title: 'Schedule Builder'),
      body: PageBody(
        maxWidth: 1440,
        child: StreamBuilder<List<ScheduleDay>>(
          stream: _service.daysStream(_groupId),
          builder: (context, daysSnapshot) {
            return StreamBuilder<List<ScheduleItem>>(
              stream: _service.itemsStream(_groupId),
              builder: (context, itemsSnapshot) {
                final items = itemsSnapshot.data ?? const <ScheduleItem>[];
                final days = _daysWithItems(
                  daysSnapshot.data ?? const [],
                  items,
                );

                final selectedDay = _selectedDay(days);
                final isAdmin = _isAdmin;
                final itinerary = items.where((i) => !i.isSuggestion).toList();
                final suggestions = items.where((i) => i.isSuggestion).toList();

                final advisor = _AdvisorPanel(
                  key: _advisorKey,
                  service: _recommendationService,
                  groupId: _groupId,
                  // Null until the first snapshot, so the advisor's one
                  // initial request already includes the schedule.
                  items: itemsSnapshot.hasData ? items : null,
                  days: days,
                  isAdmin: isAdmin,
                  onAdd: (dest, rec) =>
                      _addRecommendation(dest, rec, days, items),
                );
                final dayPlan = _DayPlanPanel(
                  days: days,
                  selectedDay: selectedDay,
                  items: itinerary,
                  attribution: _attribution,
                  onSelectDay: _selectDay,
                  // Removing a day removes its itinerary items, so admin only.
                  onDeleteDay: isAdmin ? _deleteDay : null,
                  onEditItem: isAdmin
                      ? (item) => _editItem(item, selectedDay!.date)
                      : null,
                  onDeleteItem: isAdmin ? _deleteItem : null,
                );
                final addPanel = _AddToTripPanel(
                  suggest: !isAdmin,
                  onAdd: (type) => _addItem(type, selectedDay),
                  onSearch: _openSearch,
                );
                final suggestionsPanel = _SuggestionsPanel(
                  suggestions: suggestions,
                  attribution: _attribution,
                  onApprove: isAdmin ? _approveItem : null,
                  onReject: isAdmin
                      ? (item) => _discardSuggestion(item, reject: true)
                      : null,
                  // A member can take back their own pending suggestion.
                  currentUserId: _service.currentUserId,
                  onWithdraw: isAdmin
                      ? null
                      : (item) => _discardSuggestion(item, reject: false),
                );
                final toolbarButtonStyle = OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                );
                final preferencesLink = OutlinedButton.icon(
                  style: toolbarButtonStyle,
                  onPressed: _openGroupPreferences,
                  icon: const Icon(Icons.bar_chart_rounded),
                  label: const Text('Group Preferences'),
                );
                final mapView = OutlinedButton.icon(
                  style: toolbarButtonStyle,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TripMapPage(
                        group: widget.group,
                        service: _service,
                        placeService: widget.placeService,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Map View'),
                );

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final wide =
                        constraints.maxWidth >=
                        _wideBreakpoint *
                            MediaQuery.textScalerOf(context).scale(1);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 12,
                            runSpacing: 8,
                            children: [mapView, preferencesLink],
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                            child: wide
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: advisor),
                                      const SizedBox(width: 16),
                                      Expanded(child: dayPlan),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            addPanel,
                                            const SizedBox(height: 16),
                                            suggestionsPanel,
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      addPanel,
                                      const SizedBox(height: 20),
                                      suggestionsPanel,
                                      const SizedBox(height: 20),
                                      dayPlan,
                                      const SizedBox(height: 20),
                                      advisor,
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Item types
// ─────────────────────────────────────────────────────────

/// Display text and icons for each [ScheduleItemType].
({
  String noun,
  String heading,
  String emptyText,
  IconData icon,
  String titleLabel,
  String detailsLabel,
})
_typeInfo(ScheduleItemType type) => switch (type) {
  ScheduleItemType.flight => (
    noun: 'flight',
    heading: 'Flights',
    emptyText: 'No flights added yet.',
    icon: Icons.flight_rounded,
    titleLabel: 'Flight (e.g. UA 123, ORD → JFK)',
    detailsLabel: 'Details (e.g. departs 8:05 AM)',
  ),
  ScheduleItemType.hotel => (
    noun: 'hotel',
    heading: 'Stay',
    emptyText: 'No hotel added yet.',
    icon: Icons.hotel_rounded,
    titleLabel: 'Hotel name',
    detailsLabel: 'Details (e.g. 1 bed)',
  ),
  ScheduleItemType.activity => (
    noun: 'activity',
    heading: 'Activities',
    emptyText: 'No activities planned yet.',
    icon: Icons.local_activity_rounded,
    titleLabel: 'Activity',
    detailsLabel: 'Details (e.g. time, tickets)',
  ),
};

String _capitalized(String s) => s[0].toUpperCase() + s.substring(1);

// ─────────────────────────────────────────────────────────
// Panels
// ─────────────────────────────────────────────────────────

class _Panel extends StatelessWidget {
  const _Panel({required this.title, this.subtitle, required this.children});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppDecorations.glassCard(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AppTextStyles.of(context).title,
            textAlign: TextAlign.center,
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: AppTextStyles.of(context).caption,
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

/// A rounded inner card, used for day-plan entries and add buttons.
BoxDecoration _innerCard(BuildContext context) => BoxDecoration(
  color: AppColors.of(context).surfaceLight,
  borderRadius: BorderRadius.circular(14),
  border: Border.all(color: AppColors.of(context).border),
);

/// Sends the group's planned flights, hotels and activities as the request's
/// travel results, so suggestions build on what is already scheduled. The
/// advisor refetches only when those items change. Items it added itself
/// (`isFromAi`) are left out, so adding a plan doesn't replace the suggestion.
class _AdvisorPanel extends StatelessWidget {
  const _AdvisorPanel({
    super.key,
    required this.service,
    required this.groupId,
    required this.items,
    required this.days,
    required this.isAdmin,
    required this.onAdd,
  });

  final RecommendationService service;
  final String groupId;
  final List<ScheduleDay> days;
  final bool isAdmin;
  final Future<void> Function(Destination, Recommendation) onAdd;

  /// Null while the schedule is still loading.
  final List<ScheduleItem>? items;

  @override
  Widget build(BuildContext context) {
    final items = this.items;
    return _Panel(
      title: 'AI Advisor',
      subtitle: 'Powered by Gemini',
      children: [
        SuggestionsSection(
          service: service,
          searchContext: items == null
              ? null
              : SearchContext(
                  groupId: groupId,
                  travelResults: scheduleItemsAsTravelResults(
                    items.where((i) => !i.isFromAi).toList(),
                  ),
                ),
          embedded: true,
          heading: 'Ideas for this trip',
          itineraryAction: ItineraryAction(
            label: isAdmin ? 'Add to itinerary' : 'Suggest for itinerary',
            isAlreadyAdded: (dest, rec) {
              final mapping = scheduleItemsFor(
                rec,
                dest.id,
                tripStart: days.firstOrNull?.date,
                existing: items ?? const [],
              );
              return mapping is ScheduleMappingReady && mapping.items.isEmpty;
            },
            onAdd: onAdd,
          ),
        ),
      ],
    );
  }
}

/// Maps schedule items onto the travel-result fields the proxy accepts
/// (`type`, `name`, `departureTime`), earliest day first so the client's
/// result cap keeps the start of the trip.
@visibleForTesting
List<Map<String, String>> scheduleItemsAsTravelResults(
  List<ScheduleItem> items,
) {
  final sorted = [...items]..sort((a, b) => a.day.compareTo(b.day));
  return [
    for (final item in sorted)
      {
        'type': scheduleItemTypeToString(item.type),
        'name': item.details.isEmpty
            ? item.title
            : '${item.title} (${item.details})',
        'departureTime': item.day,
      },
  ];
}

/// The final itinerary for [selectedDay]. Edit/remove controls (and Remove
/// day) appear only when their callback is set, i.e. for the admin.
/// Suggestions are listed in [_SuggestionsPanel] instead.
class _DayPlanPanel extends StatelessWidget {
  const _DayPlanPanel({
    required this.days,
    required this.selectedDay,
    required this.items,
    required this.attribution,
    required this.onSelectDay,
    required this.onDeleteDay,
    required this.onEditItem,
    required this.onDeleteItem,
  });

  final List<ScheduleDay> days;
  final ScheduleDay? selectedDay;
  final List<ScheduleItem> items;
  final String? Function(ScheduleItem) attribution;
  final ValueChanged<ScheduleDay> onSelectDay;
  final ValueChanged<ScheduleDay>? onDeleteDay;
  final ValueChanged<ScheduleItem>? onEditItem;
  final ValueChanged<ScheduleItem>? onDeleteItem;

  @override
  Widget build(BuildContext context) {
    final day = selectedDay;
    if (day == null) {
      return _Panel(
        title: 'Day Plan',
        children: [
          Text(
            'Nothing planned yet. Add a flight, hotel, or activity to start the schedule.',
            style: AppTextStyles.of(
              context,
            ).body.copyWith(color: AppColors.of(context).textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    final dayItems = items.where((i) => i.day == day.key);

    return _Panel(
      title: 'Day Plan',
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: _innerCard(context),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const ValueKey('day-plan-dropdown'),
                    value: day.key,
                    isExpanded: true,
                    dropdownColor: AppColors.of(context).surface,
                    borderRadius: BorderRadius.circular(14),
                    icon: Icon(
                      Icons.expand_more_rounded,
                      color: AppColors.of(context).accentEnd,
                    ),
                    style: AppTextStyles.of(context).body,
                    items: [
                      for (final d in days)
                        DropdownMenuItem(
                          value: d.key,
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 16,
                                color: AppColors.of(context).accentEnd,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  formatScheduleDay(d.date),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    onChanged: (key) {
                      for (final d in days) {
                        if (d.key == key) onSelectDay(d);
                      }
                    },
                  ),
                ),
              ),
            ),
            if (onDeleteDay case final onDeleteDay?)
              IconButton(
                tooltip: 'Remove day',
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.of(context).textMuted,
                  size: 20,
                ),
                onPressed: () => onDeleteDay(day),
              ),
          ],
        ),
        const SizedBox(height: 20),
        for (final type in ScheduleItemType.values) ...[
          _sectionHeader(context, type),
          const SizedBox(height: 8),
          ..._sectionBody(
            context,
            type,
            dayItems.where((i) => i.type == type).toList(),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, ScheduleItemType type) {
    final info = _typeInfo(type);
    return Row(
      children: [
        Icon(info.icon, size: 18, color: AppColors.of(context).accentEnd),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            info.heading,
            style: AppTextStyles.of(
              context,
            ).subtitle.copyWith(color: AppColors.of(context).textPrimary),
          ),
        ),
      ],
    );
  }

  List<Widget> _sectionBody(
    BuildContext context,
    ScheduleItemType type,
    List<ScheduleItem> sectionItems,
  ) {
    if (sectionItems.isEmpty) {
      return [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _innerCard(context),
          child: Text(
            _typeInfo(type).emptyText,
            style: AppTextStyles.of(context).caption,
          ),
        ),
      ];
    }
    return [
      for (final item in sectionItems)
        _ScheduleItemCard(
          item: item,
          attribution: attribution(item),
          onEdit: onEditItem == null ? null : () => onEditItem!(item),
          onDelete: onDeleteItem == null ? null : () => onDeleteItem!(item),
        ),
    ];
  }
}

/// Every pending suggestion, across all days, labelled with its date and who
/// suggested it. The admin gets Approve / Reject; the member who suggested an
/// item can withdraw it; everyone else just sees what's pending.
class _SuggestionsPanel extends StatelessWidget {
  const _SuggestionsPanel({
    required this.suggestions,
    required this.attribution,
    required this.currentUserId,
    required this.onApprove,
    required this.onReject,
    required this.onWithdraw,
  });

  final List<ScheduleItem> suggestions;
  final String? Function(ScheduleItem) attribution;
  final String currentUserId;
  final ValueChanged<ScheduleItem>? onApprove;
  final ValueChanged<ScheduleItem>? onReject;
  final ValueChanged<ScheduleItem>? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final sorted = [...suggestions]..sort((a, b) => a.day.compareTo(b.day));
    return _Panel(
      title: 'Suggestions',
      subtitle: onApprove != null
          ? 'Approve to add to the Day Plan, or reject.'
          : 'Waiting for the trip admin to approve.',
      children: [
        if (sorted.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _innerCard(context),
            child: Text(
              'No suggestions pending.',
              style: AppTextStyles.of(context).caption,
            ),
          ),
        for (final item in sorted)
          _SuggestionCard(
            item: item,
            attribution: attribution(item),
            onApprove: onApprove == null ? null : () => onApprove!(item),
            onReject: onReject == null ? null : () => onReject!(item),
            onWithdraw: onWithdraw != null && item.addedBy == currentUserId
                ? () => onWithdraw!(item)
                : null,
          ),
      ],
    );
  }
}

/// Search and manual entry sit together for flights and hotels. The admin's
/// additions show up in the Day Plan; a member's ([suggest]) go to Suggestions.
class _AddToTripPanel extends StatelessWidget {
  const _AddToTripPanel({
    required this.suggest,
    required this.onAdd,
    required this.onSearch,
  });

  final bool suggest;
  final ValueChanged<ScheduleItemType> onAdd;
  final ValueChanged<SearchType> onSearch;

  static const _order = [
    ScheduleItemType.activity,
    ScheduleItemType.flight,
    ScheduleItemType.hotel,
  ];

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'Add to Trip',
      subtitle: suggest
          ? 'Pick a date and the details — the trip admin approves it for the Day Plan.'
          : 'Pick a date and the details — it shows up in the Day Plan.',
      children: [
        for (final type in _order)
          LayoutBuilder(
            builder: (context, constraints) {
              final manual = _AddTile(
                icon: _typeInfo(type).icon,
                label:
                    '${suggest ? 'Suggest' : 'Add'} ${_capitalized(_typeInfo(type).noun)}',
                description: type == ScheduleItemType.activity
                    ? null
                    : 'Enter manually',
                onTap: () => onAdd(type),
              );
              if (type == ScheduleItemType.activity) return manual;
              final search = _AddTile(
                icon: Icons.search_rounded,
                label: type == ScheduleItemType.flight
                    ? 'Search flights'
                    : 'Search hotels',
                description: 'Compare options',
                prominent: true,
                onTap: () => onSearch(
                  type == ScheduleItemType.flight
                      ? SearchType.flights
                      : SearchType.hotels,
                ),
              );
              if (constraints.maxWidth <
                  280 * MediaQuery.textScalerOf(context).scale(1)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [search, manual],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: 10),
                    Expanded(child: manual),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Title, optional details, and who added it.
class _ItemText extends StatelessWidget {
  const _ItemText({required this.item, required this.attribution});

  final ScheduleItem item;
  final String? attribution;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.title, style: AppTextStyles.of(context).body),
        if (item.details.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(item.details, style: AppTextStyles.of(context).caption),
        ],
        if (attribution != null) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 14,
                color: AppColors.of(context).textMuted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  attribution!,
                  style: AppTextStyles.of(
                    context,
                  ).caption.copyWith(color: AppColors.of(context).textMuted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ScheduleItemCard extends StatelessWidget {
  const _ScheduleItemCard({
    required this.item,
    required this.attribution,
    required this.onEdit,
    required this.onDelete,
  });

  final ScheduleItem item;
  final String? attribution;

  /// Null hides the control (members can't change the itinerary).
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.fromLTRB(
        14,
        10,
        onEdit == null && onDelete == null ? 14 : 4,
        10,
      ),
      decoration: _innerCard(context),
      child: Row(
        children: [
          Icon(
            _typeInfo(item.type).icon,
            color: AppColors.of(context).accentEnd,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _ItemText(item: item, attribution: attribution),
          ),
          if (onEdit != null)
            IconButton(
              tooltip: 'Edit',
              icon: Icon(
                Icons.edit_outlined,
                color: AppColors.of(context).textMuted,
                size: 18,
              ),
              onPressed: onEdit,
            ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Remove',
              icon: Icon(
                Icons.close_rounded,
                color: AppColors.of(context).textMuted,
                size: 18,
              ),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}

/// A pending suggestion: what, which day, who suggested it, and whichever of
/// Approve / Reject / Withdraw the viewer may use (null hides it).
class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.item,
    required this.attribution,
    required this.onApprove,
    required this.onReject,
    required this.onWithdraw,
  });

  final ScheduleItem item;
  final String? attribution;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(item.day);
    final hasActions =
        onApprove != null || onReject != null || onWithdraw != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.fromLTRB(14, 10, hasActions ? 4 : 14, 10),
      decoration: _innerCard(context),
      child: Row(
        children: [
          Icon(
            _typeInfo(item.type).icon,
            color: AppColors.of(context).accentEnd,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (date != null) ...[
                  Text(
                    formatScheduleDay(date),
                    style: AppTextStyles.of(
                      context,
                    ).caption.copyWith(color: AppColors.of(context).accentEnd),
                  ),
                  const SizedBox(height: 2),
                ],
                _ItemText(item: item, attribution: attribution),
              ],
            ),
          ),
          if (onApprove != null)
            IconButton(
              tooltip: 'Approve',
              icon: Icon(
                Icons.check_rounded,
                color: AppColors.of(context).accentEnd,
                size: 20,
              ),
              onPressed: onApprove,
            ),
          if (onReject != null)
            IconButton(
              tooltip: 'Reject',
              icon: Icon(
                Icons.close_rounded,
                color: AppColors.of(context).textMuted,
                size: 18,
              ),
              onPressed: onReject,
            ),
          if (onWithdraw != null)
            IconButton(
              tooltip: 'Withdraw',
              icon: Icon(
                Icons.undo_rounded,
                color: AppColors.of(context).textMuted,
                size: 18,
              ),
              onPressed: onWithdraw,
            ),
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.description,
    this.prominent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? description;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final styles = AppTextStyles.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: prominent
                ? _innerCard(context).copyWith(
                    color: colors.brand,
                    border: Border.all(color: colors.brand),
                  )
                : _innerCard(context),
            child: description != null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        icon,
                        color: prominent ? Colors.white : colors.accentEnd,
                        size: 28,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        label,
                        style: styles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: prominent ? Colors.white : colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description!,
                        style: styles.caption.copyWith(
                          color: prominent
                              ? Colors.white
                              : colors.textSecondary,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Icon(
                        icon,
                        color: AppColors.of(context).accentEnd,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          style: AppTextStyles.of(context).body,
                        ),
                      ),
                      Icon(
                        Icons.add_rounded,
                        color: AppColors.of(context).accentEnd,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Add / edit item dialog
// ─────────────────────────────────────────────────────────

// Keep label metrics and paint style fixed while focus changes to avoid the
// animated label repaint path implicated in the reported TextPainter assertion.
InputDecoration _itemInputDecoration(
  BuildContext context,
  String label, {
  IconData? icon,
}) {
  final labelStyle = AppTextStyles.of(
    context,
  ).caption.copyWith(color: AppColors.of(context).textSecondary);
  return AppDecorations.inputDecoration(
    context,
    label: label,
    prefixIcon: icon,
  ).copyWith(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: labelStyle,
    floatingLabelStyle: labelStyle,
  );
}

Future<
  ({
    DateTime date,
    String title,
    String details,
    TripLocation? location,
    bool locationChanged,
  })?
>
_showItemDialog(
  BuildContext context, {
  required ScheduleItemType type,
  required DateTime initialDate,
  bool suggest = false,
  String initialTitle = '',
  String initialDetails = '',
  TripLocation? initialLocation,
  PlaceService? placeService,
  ({String label, VoidCallback onTap})? search,
}) {
  final info = _typeInfo(type);
  final isEdit = initialTitle.isNotEmpty;
  final titleController = TextEditingController(text: initialTitle);
  final detailsController = TextEditingController(text: initialDetails);
  var date = initialDate;
  var location = initialLocation;
  var locationChanged = false;

  return showDialog<
    ({
      DateTime date,
      String title,
      String details,
      TripLocation? location,
      bool locationChanged,
    })
  >(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 520),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      child: StatefulBuilder(
        builder: (context, setDialogState) => Container(
          padding: const EdgeInsets.all(24),
          decoration: AppDecorations.glassCard(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${isEdit
                            ? 'Edit'
                            : suggest
                            ? 'Suggest'
                            : 'Add'} ${_capitalized(info.noun)}',
                        style: AppTextStyles.of(context).title,
                      ),
                      if (search != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Still comparing options?',
                          style: AppTextStyles.of(context).body,
                        ),
                        TextButton.icon(
                          onPressed: search.onTap,
                          icon: const Icon(Icons.search_rounded, size: 18),
                          label: Text(search.label),
                        ),
                        const Divider(),
                      ],
                      if (type != ScheduleItemType.activity) ...[
                        const SizedBox(height: 8),
                        Text(
                          type == ScheduleItemType.hotel
                              ? 'Enter your chosen stay below. Use the check-in date for '
                                    'the itinerary day and include check-out in the details. '
                                    'Book separately with the hotel or travel provider.'
                              : 'Enter your chosen flight below. Saving it to the '
                                    'itinerary does not book a ticket.',
                          style: AppTextStyles.of(context).body,
                        ),
                      ],
                      const SizedBox(height: 18),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('item-date'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: date,
                              firstDate: DateTime(now.year - 1),
                              lastDate: DateTime(now.year + 3),
                            );
                            if (picked != null) {
                              setDialogState(() => date = picked);
                            }
                          },
                          child: Ink(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: _innerCard(context),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  color: AppColors.of(context).accentEnd,
                                  size: 18,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    formatScheduleDay(date),
                                    style: AppTextStyles.of(context).body,
                                  ),
                                ),
                                Icon(
                                  Icons.edit_calendar_rounded,
                                  color: AppColors.of(context).textMuted,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: titleController,
                        autofocus: search == null,
                        style: AppTextStyles.of(context).body,
                        decoration: _itemInputDecoration(
                          context,
                          info.titleLabel,
                          icon: info.icon,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: detailsController,
                        style: AppTextStyles.of(context).body,
                        decoration: _itemInputDecoration(
                          context,
                          info.detailsLabel,
                        ),
                      ),
                      TripLocationField(
                        location: location,
                        query: () => titleController.text,
                        service: placeService,
                        onChanged: (value) => setDialogState(() {
                          location = value;
                          locationChanged = true;
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: Text(
                        'Cancel',
                        style: AppTextStyles.of(context).button.copyWith(
                          color: AppColors.of(context).textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PrimaryButton(
                      onPressed: () {
                        final title = titleController.text.trim();
                        if (title.isEmpty) return;
                        Navigator.of(dialogContext).pop((
                          date: date,
                          title: title,
                          details: detailsController.text.trim(),
                          location: location,
                          locationChanged: locationChanged,
                        ));
                      },
                      label: suggest ? 'Suggest' : 'Save',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
