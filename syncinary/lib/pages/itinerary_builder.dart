// TODO: rename snake_case types, then drop this ignore (follow-up to #117).
// ignore_for_file: camel_case_types
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'flight_search.dart';
import 'hotel_search.dart';
import 'login_page.dart';
import 'groups/my_groups_page.dart';
import 'amadeus_service.dart';
import '../theme/app_theme.dart';
import '../widgets/settings_panel.dart';
import '../widgets/page_body.dart';
import '../services/airport_service.dart';
import '../widgets/airport_search_field.dart';
import '../widgets/hotel_search_field.dart';
import '../models/hotel_selection.dart';
import '../services/city_service.dart';

enum SearchType { flights, hotels }

class itinerary_builder extends StatefulWidget {
  const itinerary_builder({
    super.key,
    this.initialSearchType = SearchType.flights,
    this.onFlightSelected,
    this.onHotelSelected,
    this.suggestHotel = false,
    this.cityService,
    this.onFlightFlowCompleted,
    this.onReturnToItinerary,
    this.suggestFlight = false,
    this.service,
  });

  /// Which search form opens first.
  final SearchType initialSearchType;
  final Future<void> Function(Map<String, dynamic>)? onFlightSelected;
  final Future<void> Function(HotelSelection)? onHotelSelected;
  final bool suggestHotel;
  final CityService? cityService;
  final VoidCallback? onFlightFlowCompleted;
  final VoidCallback? onReturnToItinerary;
  final bool suggestFlight;
  final AmadeusService? service;

  @override
  State<itinerary_builder> createState() => _itineraryState();
}

class _itineraryState extends State<itinerary_builder> {
  final TextEditingController _startController = TextEditingController();
  final TextEditingController _endController = TextEditingController();
  final TextEditingController _hotelController = TextEditingController();
  Airport? _originAirport;
  Airport? _destinationAirport;

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    _hotelController.dispose();
    super.dispose();
  }

  int currentDisplay = 0;
  DateTime? _departureDate;
  DateTime? _returnDate;
  int _passengers = 1;
  late SearchType _searchType = widget.initialSearchType;
  bool _loading = false;
  bool get _isHotel => _searchType == SearchType.hotels;
  late final AmadeusService _service = widget.service ?? AmadeusService();

  void updateDisplay(int display) {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      currentDisplay = display;
    });
  }

  @override
  Widget build(BuildContext context) {
    // ── Step labels & icons for the nav bar ──
    final steps = [
      _StepInfo(Icons.search_rounded, '1. Search', 0),
      _StepInfo(Icons.calendar_month_rounded, '2. Dates', 1),
      _StepInfo(Icons.group_rounded, '3. Review', 2),
    ];

    final List<Widget> screens = [
      // Choose the search type before asking for its relevant fields.
      _buildStepBody(
        icon: _isHotel ? Icons.hotel_rounded : Icons.flight_rounded,
        heading: _isHotel ? 'Find a place to stay' : 'Find a flight',
        subtitle: _isHotel
            ? 'Compare hotels in your destination.'
            : 'Choose your departure and arrival airports.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: AppDecorations.glassCard(context),
              child: Row(
                children: [
                  for (final type in SearchType.values)
                    Expanded(
                      child: _TypeToggleButton(
                        icon: type == SearchType.flights
                            ? Icons.flight_rounded
                            : Icons.hotel_rounded,
                        label: type == SearchType.flights
                            ? 'Flights'
                            : 'Hotels',
                        isActive: _searchType == type,
                        onTap: () => setState(() => _searchType = type),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (_isHotel)
              HotelSearchField(
                controller: _hotelController,
                service: widget.cityService,
              )
            else ...[
              AirportSearchField(
                key: const ValueKey('origin-airport'),
                controller: _startController,
                label: 'Departure airport',
                onSelected: (airport) =>
                    setState(() => _originAirport = airport),
              ),
              const SizedBox(height: 16),
              AirportSearchField(
                key: const ValueKey('destination-airport'),
                controller: _endController,
                label: 'Arrival airport',
                onSelected: (airport) =>
                    setState(() => _destinationAirport = airport),
              ),
            ],
            const SizedBox(height: 28),
            PrimaryButton(
              onPressed: () {
                if (_validateDestination()) updateDisplay(1);
              },
              label: 'Continue',
              icon: Icons.arrow_forward_rounded,
            ),
          ],
        ),
      ),

      // Dates use the language and requirements of the chosen search.
      _buildStepBody(
        icon: Icons.calendar_month_rounded,
        heading: _isHotel ? 'When are you staying?' : 'When are you flying?',
        subtitle: _isHotel
            ? 'Choose your check-in and check-out dates.'
            : 'Choose a departure date. Add a return date for a round trip.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Departure date
            _DatePickerTile(
              icon: Icons.event_rounded,
              label: _departureDate == null
                  ? (_isHotel
                        ? 'Choose check-in date'
                        : 'Choose departure date')
                  : '${_isHotel ? 'Check-in' : 'Departure'}: ${_formatDate(_departureDate!)}',
              isSet: _departureDate != null,
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _departureDate ?? DateTime.now(),
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) {
                  setState(() {
                    _departureDate = picked;
                    // Keep return date valid relative to the new departure date.
                    if (_returnDate != null && _returnDate!.isBefore(picked)) {
                      _returnDate = null;
                    }
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            // Return / arrival date
            _DatePickerTile(
              icon: Icons.event_available_rounded,
              label: _returnDate == null
                  ? (_isHotel
                        ? 'Choose check-out date'
                        : 'Return date (optional)')
                  : '${_isHotel ? 'Check-out' : 'Return'}: ${_formatDate(_returnDate!)}',
              isSet: _returnDate != null,
              onTap: () async {
                final departure = _departureDate ?? DateTime.now();
                final firstAvailable = _isHotel
                    ? DateTime(
                        departure.year,
                        departure.month,
                        departure.day + 1,
                      )
                    : departure;
                final picked = await showDatePicker(
                  context: context,
                  initialDate:
                      _returnDate != null &&
                          !_returnDate!.isBefore(firstAvailable)
                      ? _returnDate
                      : firstAvailable,
                  firstDate: firstAvailable,
                  lastDate: DateTime.now().add(const Duration(days: 366)),
                );
                if (picked != null) setState(() => _returnDate = picked);
              },
            ),
            if (!_isHotel && _returnDate != null)
              TextButton(
                onPressed: () => setState(() => _returnDate = null),
                child: const Text('Use one-way flight instead'),
              ),
            const SizedBox(height: 28),
            PrimaryButton(
              onPressed: () {
                if (_validateDates()) updateDisplay(2);
              },
              label: 'Continue',
              icon: Icons.arrow_forward_rounded,
            ),
          ],
        ),
      ),

      // Review the existing search inputs before requesting results.
      _buildStepBody(
        icon: Icons.group_rounded,
        heading: 'Review your search',
        subtitle: _isHotel
            ? 'Confirm your stay and number of adult guests.'
            : 'Confirm your route, dates, and number of adults.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            //only allow user to enter # passengers with step counter
            //might consider adding adults/children diffrentiator later
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.of(context).surfaceLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.of(context).border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.person_outline_rounded,
                        color: AppColors.of(context).textSecondary,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '$_passengers ${_passengers == 1 ? 'adult' : 'adults'}',
                          style: AppTextStyles.of(context).body,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _StepperButton(
                        icon: Icons.remove_rounded,
                        onTap: _passengers > 1
                            ? () => setState(() => _passengers--)
                            : null,
                      ),
                      const SizedBox(width: 16),
                      _StepperButton(
                        icon: Icons.add_rounded,
                        onTap: _passengers < 9
                            ? () => setState(() => _passengers++)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_isHotel ? 'Destination' : 'Route'),
              subtitle: Text(
                _isHotel
                    ? (_hotelController.text.trim().isEmpty
                          ? 'Choose a destination'
                          : _hotelController.text.trim())
                    : '${_originAirport?.code ?? 'From'} → ${_destinationAirport?.code ?? 'To'}',
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => updateDisplay(0),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_isHotel ? 'Stay dates' : 'Travel dates'),
              subtitle: Text(
                [
                  _departureDate == null
                      ? 'Choose ${_isHotel ? 'check-in' : 'departure'} date'
                      : _formatDate(_departureDate!),
                  _returnDate == null
                      ? (_isHotel ? 'Choose check-out date' : 'One-way')
                      : _formatDate(_returnDate!),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => updateDisplay(1),
            ),
            const SizedBox(height: 28),
            PrimaryButton(
              onPressed: _loading ? null : _handleSearch,
              label: _searchType == SearchType.flights
                  ? 'Search Flights'
                  : 'Search Hotels',
              icon: Icons.search_rounded,
              isLoading: _loading,
            ),
          ],
        ),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Search flights & hotels'),
        shape: Border(bottom: BorderSide(color: AppColors.of(context).border)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: SizedBox(
            height: 64,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: steps
                    .map(
                      (step) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _NavChip(
                          icon: step.icon,
                          label: step.label,
                          isActive: currentDisplay == step.index,
                          onTap: () => updateDisplay(step.index),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              Icons.groups_rounded,
              color: AppColors.of(context).textMuted,
            ),
            tooltip: 'My Groups',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyGroupsPage()),
              );
            },
          ),
          IconButton(
            icon: Icon(
              Icons.logout_rounded,
              color: AppColors.of(context).textMuted,
            ),
            tooltip: 'Log out',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              if (context.mounted) {
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const LoginPage()),
                  (route) => false,
                );
              }
            },
          ),
          const SettingsButton(),
          const SizedBox(width: 8),
        ],
      ),

      body: PageBody(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: KeyedSubtree(
            key: ValueKey(currentDisplay),
            child: AbsorbPointer(
              absorbing: _loading,
              child: screens[currentDisplay],
            ),
          ),
        ),
      ),
    );
  }

  /// Builds the shared layout wrapper for each step screen.
  Widget _buildStepBody({
    required IconData icon,
    required String heading,
    required String subtitle,
    required Widget child,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Icon badge
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppColors.of(context).brand,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: Colors.white, size: 32),
              ),
              const SizedBox(height: 28),
              Text(
                heading,
                style: AppTextStyles.of(context).headline,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: AppTextStyles.of(context).subtitle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 36),
              // Glass card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: AppDecorations.glassCard(context),
                child: Material(color: Colors.transparent, child: child),
              ),
              if (currentDisplay > 0) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _loading
                      ? null
                      : () => updateDisplay(currentDisplay - 1),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Back'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Formats a DateTime as the YYYY-MM-DD string SerpApi expects.
  String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  bool _showValidation(String message, int step) {
    updateDisplay(step);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    return false;
  }

  bool _validateDestination() {
    if (_isHotel) {
      return _hotelController.text.trim().isNotEmpty ||
          _showValidation('Enter a city or destination for your stay.', 0);
    }
    if (_originAirport == null || _destinationAirport == null) {
      return _showValidation(
        'Select a departure and arrival airport from the suggestions.',
        0,
      );
    }
    if (_originAirport!.code == _destinationAirport!.code) {
      return _showValidation(
        'Choose different departure and arrival airports.',
        0,
      );
    }
    return true;
  }

  bool _validateDates() {
    if (_departureDate == null) {
      return _showValidation(
        'Choose a ${_isHotel ? 'check-in' : 'departure'} date.',
        1,
      );
    }
    if (_isHotel && _returnDate == null) {
      return _showValidation('Choose a check-out date.', 1);
    }
    if (_isHotel && !_returnDate!.isAfter(_departureDate!)) {
      return _showValidation('Check-out must be after check-in.', 1);
    }
    return true;
  }

  Future<void> _handleSearch() async {
    if (_loading || !_validateDestination() || !_validateDates()) return;

    // Hotel search
    if (_searchType == SearchType.hotels) {
      setState(() => _loading = true);

      List<dynamic> results = const [];
      String? errorMessage;

      try {
        results = await _service.searchHotels(
          location: _hotelController.text.trim(),
          checkInDate: _formatDate(_departureDate!),
          checkOutDate: _formatDate(_returnDate!),
          adults: _passengers,
        );
      } catch (e) {
        errorMessage = 'Hotel search failed: $e';
      }

      if (!mounted) return;
      setState(() => _loading = false);

      if (errorMessage != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage)));
        return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => HotelSearch(
            initialResults: results,
            checkIn: _departureDate,
            checkOut: _returnDate,
            destination: _hotelController.text.trim(),
            adults: _passengers,
            onHotelSelected: widget.onHotelSelected,
            onHotelFlowCompleted: widget.onReturnToItinerary,
            suggestHotel: widget.suggestHotel,
            onReturnToItinerary: widget.onReturnToItinerary,
            searchSummary:
                '${_hotelController.text.trim()} · '
                '${_formatDate(_departureDate!)} – ${_formatDate(_returnDate!)} · '
                '$_passengers ${_passengers == 1 ? 'adult' : 'adults'}',
          ),
        ),
      );

      return;
    }

    setState(() => _loading = true);

    final origin = _originAirport!.code;
    final destination = _destinationAirport!.code;
    final departureDateStr = _formatDate(_departureDate!);
    final returnDateStr = _returnDate != null
        ? _formatDate(_returnDate!)
        : null;

    List<dynamic> results = const [];
    String? errorMessage;
    try {
      results = await _service.searchFlights(
        origin: origin,
        destination: destination,
        departureDate: departureDateStr,
        adults: _passengers,
        returnDate: returnDateStr,
      );
    } catch (e) {
      errorMessage = 'Flight search failed: $e';
    }

    if (!mounted) return;
    setState(() => _loading = false);

    if (errorMessage != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorMessage)));
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => flight_search(
          title: returnDateStr != null
              ? 'Select Outbound Flight'
              : 'Flight Results',
          initialResults: results,
          origin: origin,
          destination: destination,
          departureDate: departureDateStr,
          returnDate: returnDateStr,
          adults: _passengers,
          onFlightSelected: widget.onFlightSelected,
          onFlightFlowCompleted: widget.onFlightFlowCompleted,
          suggestFlight: widget.suggestFlight,
          service: _service,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────
// Private helpers (no logic — pure presentation)
// ─────────────────────────────────────────────────────────

class _StepInfo {
  _StepInfo(this.icon, this.label, this.index);
  final IconData icon;
  final String label;
  final int index;
}

/// A pill-shaped nav chip for the app bar.
class _NavChip extends StatelessWidget {
  const _NavChip({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: isActive,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: isActive
              ? AppColors.of(context).accentEnd
              : AppColors.of(context).textSecondary,
          backgroundColor: isActive
              ? AppColors.of(context).surfaceLight
              : Colors.transparent,
          side: BorderSide(
            color: isActive
                ? AppColors.of(context).accentStart
                : AppColors.of(context).border,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      ),
    );
  }
}

///a tappable tile used for the departure/return date pickers.
class _DatePickerTile extends StatelessWidget {
  const _DatePickerTile({
    required this.icon,
    required this.label,
    required this.isSet,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: BoxDecoration(
          color: AppColors.of(context).surfaceLight,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.of(context).border),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSet
                  ? AppColors.of(context).accentEnd
                  : AppColors.of(context).textMuted,
              size: 20,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.of(context).body.copyWith(
                  color: isSet
                      ? AppColors.of(context).textPrimary
                      : AppColors.of(context).textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

///small circular +/- button used by the passenger stepper
class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton.outlined(
      onPressed: onTap,
      tooltip: icon == Icons.add_rounded ? 'Add passenger' : 'Remove passenger',
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    );
  }
}

///one half of the flights/hotels segmented toggl
class _TypeToggleButton extends StatelessWidget {
  const _TypeToggleButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: isActive,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: isActive
              ? AppColors.of(context).accentStart.withValues(alpha: 0.18)
              : Colors.transparent,
          foregroundColor: isActive
              ? AppColors.of(context).accentEnd
              : AppColors.of(context).textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
