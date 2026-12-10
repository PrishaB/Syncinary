// TODO: rename snake_case types, then drop this ignore (follow-up to #117).
// ignore_for_file: camel_case_types
import 'package:flutter/material.dart';
import '../widgets/page_body.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/recommendation_service.dart';
import '../theme/app_theme.dart';
import '../widgets/suggestions_section.dart';
import '../widgets/gradient_app_bar.dart';
import 'amadeus_service.dart';

class flight_search extends StatefulWidget {
  const flight_search({
    super.key,
    required this.title,
    required this.initialResults,
    required this.origin,
    required this.destination,
    required this.departureDate,
    this.returnDate,
    this.adults = 1,
    this.isReturnLeg = false,
    this.onFlightSelected,
    this.onFlightFlowCompleted,
    this.suggestFlight = false,
    this.service,
    this.recommendationService,
    this.searchContext,
  });

  final String title;
  final List<dynamic> initialResults;
  final String origin;
  final String destination;
  final String departureDate;
  final String? returnDate;
  final int adults;

  /// Called when a flight is added to the itinerary.
  /// Without a callback, the Add to Itinerary button is disabled.
  final Future<void> Function(Map<String, dynamic>)? onFlightSelected;

  /// Returns to the caller's itinerary after a one-way or return leg is saved.
  final VoidCallback? onFlightFlowCompleted;
  final bool suggestFlight;
  final AmadeusService? service;

  /// True when this screen is showing return-leg options for a round trip
  /// (as opposed to the initial outbound-leg list). Tapping a card here
  /// goes straight to booking instead of fetching another leg.
  final bool isReturnLeg;

  // Both optional and only meaningful together (FR-104): when a caller
  // supplies neither, the suggestions section is omitted entirely and this
  // page behaves exactly as it did before that feature existed.
  final RecommendationService? recommendationService;
  final SearchContext? searchContext;

  @override
  State<flight_search> createState() => _flightSearchState();
}

class _flightSearchState extends State<flight_search> {
  bool _busy = false;
  final Set<String> _savedOutboundTokens = {};
  late final AmadeusService _service = widget.service ?? AmadeusService();

  bool get _isRoundTripOutbound =>
      widget.returnDate != null && !widget.isReturnLeg;

  String get _saveLabel {
    final action = widget.suggestFlight ? 'Suggest' : 'Add';
    if (_isRoundTripOutbound) return '$action outbound to itinerary';
    if (widget.isReturnLeg) return '$action return to itinerary';
    return '$action to itinerary';
  }

  String get _saveHelp {
    if (widget.onFlightSelected == null) {
      return 'To add flights to an itinerary, open flight search from your group’s itinerary.';
    }
    return '${widget.suggestFlight ? 'Suggesting' : 'Adding'} a flight '
        '${widget.suggestFlight ? 'sends it for admin approval' : 'saves it to your itinerary'}; '
        'it does not book a ticket.'
        '${_isRoundTripOutbound ? ' Save your outbound flight and continue to select a return. The round-trip cost is copied to the cost splitter when the return is added to the itinerary.' : ''}';
  }

  Future<void> _addFlightToItinerary(dynamic offer) async {
    if (_busy || widget.onFlightSelected == null) return;
    if (offer is! Map) return;

    setState(() => _busy = true);

    try {
      await widget.onFlightSelected!(Map<String, dynamic>.from(offer));
      if (mounted && !_isRoundTripOutbound) {
        widget.onFlightFlowCompleted?.call();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not add flight: $e')));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleOfferTap(dynamic offer) async {
    if (_busy) return;
    setState(() => _busy = true);

    try {
      if (_isRoundTripOutbound) {
        final departureToken = offer['departure_token'] as String?;
        if (departureToken == null) {
          throw Exception('This offer has no departure_token.');
        }
        if (widget.onFlightSelected != null &&
            !_savedOutboundTokens.contains(departureToken)) {
          // Round-trip prices cover both legs. Copy the final fare only once,
          // when the return is selected, rather than charging for both legs.
          await widget.onFlightSelected!({
            ...Map<String, dynamic>.from(offer),
            'deferExpense': true,
          });
          _savedOutboundTokens.add(departureToken);
          if (!mounted) return;
        }
        final returnResults = await _service.searchReturnFlights(
          origin: widget.origin,
          destination: widget.destination,
          departureDate: widget.departureDate,
          returnDate: widget.returnDate!,
          departureToken: departureToken,
          adults: widget.adults,
        );
        if (!mounted) return;
        setState(() => _busy = false);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => flight_search(
              title: 'Select Return Flight',
              initialResults: returnResults,
              origin: widget.origin,
              destination: widget.destination,
              departureDate: widget.departureDate,
              returnDate: widget.returnDate,
              adults: widget.adults,
              isReturnLeg: true,
              onFlightSelected: widget.onFlightSelected,
              onFlightFlowCompleted: widget.onFlightFlowCompleted,
              suggestFlight: widget.suggestFlight,
              service: _service,
            ),
          ),
        );
        return;
      }

      // Final leg (one-way, or the return leg of a round trip) — go to booking.
      final bookingToken = offer['booking_token'] as String?;
      if (bookingToken == null) {
        throw Exception('This offer has no booking_token.');
      }
      final bookingOptions = await _service.getBookingOptions(
        origin: widget.origin,
        destination: widget.destination,
        departureDate: widget.departureDate,
        bookingToken: bookingToken,
        adults: widget.adults,
        returnDate: widget.returnDate,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _showBookingSheet(offer, bookingOptions);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  void _showBookingSheet(dynamic offer, List<dynamic> bookingOptions) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      backgroundColor: AppColors.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Book with a provider',
                    style: AppTextStyles.of(context).title,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${widget.origin} → ${widget.destination} · ${widget.departureDate}'
                    '${widget.returnDate != null ? ' – ${widget.returnDate}' : ''}',
                    style: AppTextStyles.of(context).subtitle,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose a provider to finish booking outside Syncinary.'
                    '${widget.onFlightSelected != null ? ' Return here afterward to ${widget.suggestFlight ? 'suggest' : 'add'} this ${widget.isReturnLeg ? 'return flight' : 'flight'} to your itinerary, or save it now while you plan.' : ''}',
                    style: AppTextStyles.of(context).body,
                  ),
                  const SizedBox(height: 16),
                  if (bookingOptions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        'No booking options are available for this flight. '
                        'Try another flight'
                        '${widget.onFlightSelected != null ? ' or keep this one in your itinerary' : ''}.',
                        style: AppTextStyles.of(context).body,
                      ),
                    ),
                  ...bookingOptions.map(
                    (raw) => _BookingOptionTile(
                      option: raw,
                      origin: widget.origin,
                      destination: widget.destination,
                    ),
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  Text(_saveHelp, style: AppTextStyles.of(context).body),
                  const SizedBox(height: 12),
                  if (widget.onFlightSelected != null)
                    PrimaryButton(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _addFlightToItinerary(offer);
                      },
                      label: _saveLabel,
                      icon: Icons.playlist_add_rounded,
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Back to flights'),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.recommendationService;
    final searchCtx = widget.searchContext;
    final showSuggestions = service != null && searchCtx != null;
    final results = widget.initialResults;

    return Scaffold(
      appBar: GradientAppBar(title: widget.title),
      body: PageBody(
        maxWidth: 880,
        child: Stack(
          children: [
            ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              itemCount:
                  (results.isEmpty ? 1 : results.length) +
                  (showSuggestions ? 1 : 0) +
                  1,
              itemBuilder: (_, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isRoundTripOutbound
                              ? 'Choose an outbound flight, then a return'
                              : widget.isReturnLeg
                              ? 'Choose a return flight to see booking options'
                              : 'Compare flights, then choose a provider',
                          style: AppTextStyles.of(context).subtitle,
                        ),
                        const SizedBox(height: 8),
                        Text(_saveHelp, style: AppTextStyles.of(context).body),
                      ],
                    ),
                  );
                }
                if (showSuggestions && index == 1) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: SuggestionsSection(
                      service: service,
                      searchContext: searchCtx,
                    ),
                  );
                }
                if (results.isEmpty) {
                  return Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: Column(
                      children: [
                        Icon(
                          Icons.flight_outlined,
                          size: 56,
                          color: AppColors.of(context).accentEnd,
                        ),
                        SizedBox(height: 16),
                        Text(
                          'No flights found.',
                          style: AppTextStyles.of(context).subtitle,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Try another route or travel dates.',
                          style: AppTextStyles.of(context).body,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                }
                final offer = results[index - 1 - (showSuggestions ? 1 : 0)];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _FlightCard(
                    offer: offer,
                    isLoading: _busy,
                    buttonLabel: _isRoundTripOutbound
                        ? widget.onFlightSelected == null
                              ? 'Choose return flight'
                              : '${widget.suggestFlight ? 'Suggest' : 'Add'} to itinerary and select return'
                        : 'View booking options',
                    showSaveButton: !_isRoundTripOutbound,
                    saveLabel: _saveLabel,
                    onSelect: () => _handleOfferTap(offer),
                    onAddToItinerary:
                        widget.onFlightSelected == null || offer is! Map
                        ? null
                        : () => _addFlightToItinerary(offer),
                  ),
                );
              },
            ),
            if (_busy)
              Container(
                color: Colors.black.withValues(alpha: 0.4),
                child: const Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }
}

/// Redesigned flight result card. Uses only data already in the offer.
class _FlightCard extends StatelessWidget {
  const _FlightCard({
    required this.offer,
    required this.onSelect,
    this.onAddToItinerary,
    required this.buttonLabel,
    required this.saveLabel,
    required this.isLoading,
    this.showSaveButton = true,
  });

  final dynamic offer;
  final VoidCallback onSelect;
  final VoidCallback? onAddToItinerary;
  final String buttonLabel;
  final String saveLabel;
  final bool isLoading;
  final bool showSaveButton;

  String _formatTime(dynamic value) {
    if (value == null) return '--:--';
    final raw = value.toString();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final hour = parsed.hour % 12 == 0 ? 12 : parsed.hour % 12;
    final minute = parsed.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${parsed.hour >= 12 ? 'PM' : 'AM'}';
  }

  String _formatDuration(dynamic value) {
    if (value is! num) return '';
    final minutes = value.toInt();
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    if (hours == 0) return '${remainder}m';
    if (remainder == 0) return '${hours}h';
    return '${hours}h ${remainder}m';
  }

  @override
  Widget build(BuildContext context) {
    final flights = offer['flights'] as List<dynamic>? ?? [];
    if (flights.isEmpty) return const SizedBox.shrink();

    final first = flights.first;
    final last = flights.last;
    final departure = first['departure_airport'];
    final arrival = last['arrival_airport'];
    final origin = departure?['id']?.toString() ?? '---';
    final destination = arrival?['id']?.toString() ?? '---';
    final departureTime = _formatTime(departure?['time']);
    final arrivalTime = _formatTime(arrival?['time']);
    final airline = first['airline']?.toString() ?? 'Airline';
    final duration = _formatDuration(offer['total_duration']);
    final stops = flights.length - 1;
    final stopLabel = stops == 0
        ? 'Nonstop'
        : '$stops ${stops == 1 ? 'stop' : 'stops'}';
    final price = offer['price']?.toString() ?? 'N/A';

    return Container(
      decoration: AppDecorations.glassCard(context),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.of(context).brand,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.flight_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  airline,
                  style: AppTextStyles.of(context).title.copyWith(fontSize: 16),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.of(
                    context,
                  ).accentStart.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  stopLabel,
                  style: AppTextStyles.of(
                    context,
                  ).caption.copyWith(color: AppColors.of(context).accentEnd),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      departureTime,
                      style: AppTextStyles.of(
                        context,
                      ).title.copyWith(fontSize: 18),
                    ),
                    const SizedBox(height: 4),
                    Text(origin, style: AppTextStyles.of(context).subtitle),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    Text(duration, style: AppTextStyles.of(context).caption),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 7,
                          color: AppColors.of(context).accentStart,
                        ),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: AppColors.of(context).textMuted,
                          ),
                        ),
                        Icon(
                          Icons.flight_rounded,
                          size: 18,
                          color: AppColors.of(context).accentEnd,
                        ),
                        Expanded(
                          child: Container(
                            height: 1,
                            color: AppColors.of(context).textMuted,
                          ),
                        ),
                        Icon(
                          Icons.circle,
                          size: 7,
                          color: AppColors.of(context).accentStart,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      arrivalTime,
                      style: AppTextStyles.of(
                        context,
                      ).title.copyWith(fontSize: 18),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      destination,
                      style: AppTextStyles.of(context).subtitle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Divider(
            color: AppColors.of(context).textMuted.withValues(alpha: 0.2),
          ),
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '\$$price',
                style: AppTextStyles.of(context).title.copyWith(
                  fontSize: 22,
                  color: AppColors.of(context).accentEnd,
                ),
              ),
              const SizedBox(height: 4),
              Text('Listed price', style: AppTextStyles.of(context).caption),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final addButton = OutlinedButton.icon(
                onPressed: isLoading ? null : onAddToItinerary,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(saveLabel, textAlign: TextAlign.center),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.of(context).accentEnd,
                  side: BorderSide(color: AppColors.of(context).accentEnd),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
              final selectButton = IgnorePointer(
                ignoring: isLoading,
                child: Opacity(
                  opacity: isLoading ? 0.5 : 1,
                  child: PrimaryButton(
                    onPressed: onSelect,
                    label: buttonLabel,
                    icon: Icons.arrow_forward_rounded,
                  ),
                ),
              );

              if (!showSaveButton) {
                return SizedBox(width: double.infinity, child: selectButton);
              }
              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    selectButton,
                    const SizedBox(height: 10),
                    addButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: selectButton),
                  const SizedBox(width: 10),
                  Expanded(child: addButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One row in the booking bottom sheet. Handles both booking-option shapes:
/// a direct `url` you can open right away, and a `booking_request` that
/// needs a POST (which the app can't just open as a link) — that case
/// falls back to a Google Flights search link instead.
class _BookingOptionTile extends StatelessWidget {
  const _BookingOptionTile({
    required this.option,
    required this.origin,
    required this.destination,
  });

  final dynamic option;
  final String origin;
  final String destination;

  @override
  Widget build(BuildContext context) {
    // SerpApi nests round-trip booking info under "together"; one-way
    // options may be flat. Fall back gracefully either shape.
    final data = (option is Map && option['together'] != null)
        ? option['together']
        : option;

    final bookWith = data?['book_with'] as String? ?? 'Unknown provider';
    final price = data?['price'];
    final directUrl = data?['booking_request']?['url'] as String?;
    final hasPostData = data?['booking_request']?['post_data'] != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: AppDecorations.glassCard(context),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: ListTile(
            title: Text(bookWith, style: AppTextStyles.of(context).body),
            subtitle: Text(
              '${price != null ? '\$$price · ' : ''}'
              '${directUrl != null && !hasPostData ? 'Continue on provider website' : 'Find this option on Google Flights'}',
              style: AppTextStyles.of(context).caption,
            ),
            trailing: const Icon(Icons.open_in_new_rounded, size: 18),
            onTap: () async {
              Uri? uri;
              if (directUrl != null && !hasPostData) {
                uri = Uri.tryParse(directUrl);
              } else {
                // Fallback: this booking option needs a POST checkout flow we
                // can't open directly, so send the user to a Google Flights
                // search instead.
                uri = Uri.parse(
                  'https://www.google.com/travel/flights?q=flights%20from%20$origin%20to%20$destination',
                );
              }
              if (uri != null && await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
        ),
      ),
    );
  }
}
