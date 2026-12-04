import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_app_bar.dart';
import '../widgets/page_body.dart';

class HotelSearch extends StatelessWidget {
  const HotelSearch({
    super.key,
    required this.initialResults,
    this.searchSummary,
    this.onReturnToItinerary,
  });

  final List<dynamic> initialResults;
  final String? searchSummary;
  final VoidCallback? onReturnToItinerary;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const GradientAppBar(title: 'Hotel Results'),
    body: PageBody(
      maxWidth: 880,
      child: Column(
        children: [
          Expanded(child: _buildResults(context)),
          if (onReturnToItinerary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  onPressed: onReturnToItinerary,
                  icon: Icons.arrow_back_rounded,
                  label: 'Back to itinerary',
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buildResults(BuildContext context) => initialResults.isEmpty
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
          itemCount: initialResults.length + 1,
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
                  if (searchSummary != null) ...[
                    const SizedBox(height: 8),
                    Text(searchSummary!, style: AppTextStyles.of(context).body),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Book your chosen hotel on the hotel or travel provider’s website. '
                    'Then return to your itinerary to add '
                    'or suggest the stay, including its dates and booking details. '
                    'These results are for comparison; nothing is booked or added automatically.',
                    style: AppTextStyles.of(context).body,
                  ),
                ],
              );
            }
            final hotel = initialResults[i - 1];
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
                ],
              ),
            );
          },
        );
}
