import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_app_bar.dart';
import '../widgets/page_body.dart';
import '../models/hotel_selection.dart';

class HotelSearch extends StatefulWidget {
  const HotelSearch({
    super.key,
    required this.initialResults,
    this.searchSummary,
    this.onReturnToItinerary,
    this.onHotelSelected,
    this.onHotelFlowCompleted,
    this.checkIn,
    this.checkOut,
    this.destination = '',
    this.adults = 1,
    this.suggestHotel = false,
  });

  final List<dynamic> initialResults;
  final String? searchSummary;
  final VoidCallback? onReturnToItinerary;
  final Future<void> Function(HotelSelection)? onHotelSelected;
  final VoidCallback? onHotelFlowCompleted;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final String destination;
  final int adults;
  final bool suggestHotel;

  @override
  State<HotelSearch> createState() => _HotelSearchState();
}

class _HotelSearchState extends State<HotelSearch> {
  bool _busy = false;
  final Set<int> _saved = {};

  Future<void> _addHotel(Map<String, dynamic> hotel, int index) async {
    if (_busy || _saved.contains(index) || widget.onHotelSelected == null) {
      return;
    }
    final checkIn = widget.checkIn;
    final checkOut = widget.checkOut;
    if (checkIn == null || checkOut == null || !checkOut.isAfter(checkIn)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Choose valid check-in and check-out dates before adding a hotel.',
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onHotelSelected!(
        HotelSelection(
          hotel: hotel,
          checkIn: checkIn,
          checkOut: checkOut,
          destination: widget.destination,
          adults: widget.adults,
        ),
      );
      if (!mounted) return;
      setState(() => _saved.add(index));
      widget.onHotelFlowCompleted?.call();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save the hotel and its map location. Please try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const GradientAppBar(title: 'Hotel Results'),
    body: PageBody(
      maxWidth: 880,
      child: Column(
        children: [
          Expanded(child: _buildResults(context)),
          if (widget.onReturnToItinerary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  onPressed: _busy ? null : widget.onReturnToItinerary,
                  icon: Icons.arrow_back_rounded,
                  label: 'Back to itinerary',
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buildResults(BuildContext context) => widget.initialResults.isEmpty
      ? Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.hotel_outlined,
                  size: 56,
                  color: AppColors.of(context).accentEnd,
                ),
                SizedBox(height: 16),
                Text(
                  'No hotels found.',
                  style: AppTextStyles.of(context).subtitle,
                ),
                SizedBox(height: 8),
                Text(
                  'Try another destination or travel dates.',
                  style: AppTextStyles.of(context).body,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        )
      : ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          itemCount: widget.initialResults.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (_, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Compare hotels',
                    style: AppTextStyles.of(context).title,
                  ),
                  if (widget.searchSummary != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      widget.searchSummary!,
                      style: AppTextStyles.of(context).body,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    widget.onHotelSelected == null
                        ? 'Open hotel search from your group’s itinerary to add a stay. '
                              'Book on the hotel or travel provider’s website.'
                        : '${widget.suggestHotel ? 'Suggest' : 'Add'} a hotel with your stay dates and map location. '
                              '${widget.suggestHotel ? 'Suggestions need admin approval. ' : ''}'
                              'Saving a stay does not book a room.',
                    style: AppTextStyles.of(context).body,
                  ),
                ],
              );
            }
            final hotel = widget.initialResults[i - 1];
            if (hotel is! Map) return const SizedBox.shrink();
            final name = hotel['name']?.toString() ?? 'Unknown Hotel';
            final rating = hotel['overall_rating'];
            final reviews = hotel['reviews'];
            final price = hotel['rate_per_night']?['lowest'];
            final hotelClass = hotel['hotel_class'];
            return Container(
              decoration: AppDecorations.glassCard(context),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.of(context).surfaceLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.hotel_rounded,
                          color: AppColors.of(context).accentEnd,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: AppTextStyles.of(
                                context,
                              ).title.copyWith(fontSize: 18),
                            ),
                            const SizedBox(height: 6),
                            if (rating != null)
                              Text(
                                '⭐ $rating${reviews != null ? ' ($reviews reviews)' : ''}',
                                style: AppTextStyles.of(context).caption,
                              ),
                            if (hotelClass != null)
                              Text(
                                '$hotelClass-star hotel',
                                style: AppTextStyles.of(context).caption,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (price != null) ...[
                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          price.toString(),
                          style: AppTextStyles.of(context).title.copyWith(
                            color: AppColors.of(context).accentEnd,
                          ),
                        ),
                        Text(
                          'per night',
                          style: AppTextStyles.of(context).caption,
                        ),
                      ],
                    ),
                  ],
                  if (widget.onHotelSelected != null) ...[
                    const SizedBox(height: 16),
                    PrimaryButton(
                      key: ValueKey('add-hotel-${i - 1}'),
                      onPressed: _busy || _saved.contains(i - 1)
                          ? null
                          : () => _addHotel(
                              Map<String, dynamic>.from(hotel),
                              i - 1,
                            ),
                      icon: widget.suggestHotel
                          ? Icons.lightbulb_outline
                          : Icons.add_rounded,
                      label: _saved.contains(i - 1)
                          ? (widget.suggestHotel
                                ? 'Hotel suggested'
                                : 'Hotel added')
                          : _busy
                          ? 'Saving hotel…'
                          : widget.suggestHotel
                          ? 'Suggest hotel'
                          : 'Add hotel to itinerary',
                    ),
                  ],
                ],
              ),
            );
          },
        );
}
