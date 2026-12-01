import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_app_bar.dart';
import '../widgets/page_body.dart';

typedef HotelSelectionCallback =
    Future<void> Function(
      Map<String, dynamic> hotel,
      DateTime checkIn,
      DateTime checkOut,
      String destination,
    );

class HotelSearch extends StatefulWidget {
  const HotelSearch({
    super.key,
    required this.initialResults,
    this.checkInDate,
    this.checkOutDate,
    this.destination = '',
    this.onHotelSelected,
  });

  final List<dynamic> initialResults;
  final DateTime? checkInDate;
  final DateTime? checkOutDate;
  final String destination;
  final HotelSelectionCallback? onHotelSelected;

  @override
  State<HotelSearch> createState() => _HotelSearchState();
}

class _HotelSearchState extends State<HotelSearch> {
  bool _busy = false;

  Future<void> _addHotel(Map hotel) async {
    if (_busy ||
        widget.onHotelSelected == null ||
        widget.checkInDate == null ||
        widget.checkOutDate == null) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onHotelSelected!(
        Map<String, dynamic>.from(hotel),
        widget.checkInDate!,
        widget.checkOutDate!,
        widget.destination,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not add hotel. Please try again.')),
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
      child: widget.initialResults.isEmpty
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
              itemCount: widget.initialResults.length,
              separatorBuilder: (_, _) => const SizedBox(height: 16),
              itemBuilder: (_, i) {
                final hotel = widget.initialResults[i];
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
                        OutlinedButton.icon(
                          onPressed:
                              _busy ||
                                  hotel is! Map ||
                                  widget.checkInDate == null ||
                                  widget.checkOutDate == null
                              ? null
                              : () => _addHotel(hotel),
                          icon: const Icon(Icons.add_rounded),
                          label: Text(_busy ? 'Adding…' : 'Add to Itinerary'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    ),
  );
}
