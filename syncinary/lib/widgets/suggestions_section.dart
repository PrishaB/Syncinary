import 'package:flutter/material.dart';

import '../models/recommendation.dart';
import '../services/recommendation_service.dart';
import '../theme/app_theme.dart';

/// A per-destination button that adds the destination's itinerary somewhere
/// (the Schedule Builder's plan). Shown only for destinations with an itinerary.
class ItineraryAction {
  const ItineraryAction({
    required this.label,
    required this.isAlreadyAdded,
    required this.onAdd,
  });

  final String label;
  final bool Function(Destination, Recommendation) isAlreadyAdded;

  /// The button is disabled and shows a spinner until the future completes.
  /// It should handle its own errors; the section only re-enables the button.
  final Future<void> Function(Destination, Recommendation) onAdd;
}

/// FR-104 suggestions panel: fetches when it first has a [searchContext], and
/// again only when the context would send a different request. Renders one
/// of four states — loading, success, empty, or error with retry. It owns its
/// future independently of whatever page embeds it, so a slow or failed
/// recommendation never blocks the rest of that page's content.
///
/// A null [searchContext] means the host is still loading what goes in the
/// request; the panel shows the loading state without fetching.
/// [embedded] drops the outer card, for hosts that already sit in one.
/// [itineraryAction], when set, adds a button to each destination tile.
class SuggestionsSection extends StatefulWidget {
  const SuggestionsSection({
    super.key,
    required this.service,
    required this.searchContext,
    this.embedded = false,
    this.heading = 'Suggestions for you',
    this.itineraryAction,
  });

  final RecommendationService service;
  final SearchContext? searchContext;
  final bool embedded;
  final String heading;
  final ItineraryAction? itineraryAction;

  @override
  State<SuggestionsSection> createState() => _SuggestionsSectionState();
}

class _SuggestionsSectionState extends State<SuggestionsSection> {
  Future<RecommendationResult>? _future;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(SuggestionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final searchContext = widget.searchContext;
    final old = oldWidget.searchContext;
    if (searchContext != null &&
        (old == null || !searchContext.sameRequestAs(old))) {
      _fetch();
    }
  }

  void _fetch() {
    final searchContext = widget.searchContext;
    if (searchContext != null) {
      _future = widget.service.fetchRecommendations(searchContext);
    }
  }

  void _retry() => setState(_fetch);

  Future<void> _add(
    ItineraryAction action,
    Destination destination,
    Recommendation data,
  ) async {
    setState(() => _busy.add(destination.id));
    try {
      await action.onAdd(destination, data);
    } finally {
      if (mounted) setState(() => _busy.remove(destination.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RecommendationResult>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _loadingCard();
        }
        final result = snapshot.data;
        if (result is RecommendationSuccess) {
          return result.data.destinations.isEmpty
              ? _emptyCard()
              : _successCard(result.data);
        }
        if (result is RecommendationFailure) {
          // empty_payload means "not enough data to recommend from", not a
          // failure worth alarming the user about.
          return result.error == RecommendationError.emptyPayload
              ? _emptyCard()
              : _errorCard();
        }
        return _emptyCard();
      },
    );
  }

  Widget _card({required Key key, required Widget child}) => widget.embedded
      ? KeyedSubtree(key: key, child: child)
      : Container(
          key: key,
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(20),
          decoration: AppDecorations.glassCard(context),
          child: child,
        );

  Widget _loadingCard() => _card(
    key: const Key('suggestions-loading'),
    child: Row(
      children: [
        SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.of(context).accentEnd,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            'Finding suggestions…',
            style: AppTextStyles.of(
              context,
            ).body.copyWith(color: AppColors.of(context).textSecondary),
          ),
        ),
      ],
    ),
  );

  Widget _emptyCard() => _card(
    key: const Key('suggestions-empty'),
    child: Row(
      children: [
        Icon(
          Icons.lightbulb_outline_rounded,
          color: AppColors.of(context).textMuted,
          size: 20,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            'No suggestions yet — add preferences to your group to get personalized ideas.',
            style: AppTextStyles.of(
              context,
            ).body.copyWith(color: AppColors.of(context).textMuted),
          ),
        ),
      ],
    ),
  );

  Widget _errorCard() => _card(
    key: const Key('suggestions-error'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: AppColors.of(context).warning,
              size: 20,
            ),
            const SizedBox(width: 14),
            // A generic message, not the raw failure `message` — that can
            // carry backend/upstream detail (e.g. an HTTP status and
            // truncated body) that shouldn't be shown to end users.
            Expanded(
              child: Text(
                "Couldn't load suggestions.",
                style: AppTextStyles.of(context).body,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('suggestions-retry'),
            onPressed: _retry,
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
              color: AppColors.of(context).accentEnd,
            ),
            label: Text(
              'Retry',
              style: AppTextStyles.of(
                context,
              ).body.copyWith(color: AppColors.of(context).accentEnd),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _successCard(Recommendation data) => _card(
    key: const Key('suggestions-success'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              color: AppColors.of(context).accentEnd,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.heading,
                style: AppTextStyles.of(context).title.copyWith(fontSize: 16),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          data.summary,
          style: AppTextStyles.of(
            context,
          ).body.copyWith(color: AppColors.of(context).textSecondary),
        ),
        const SizedBox(height: 16),
        for (final destination in data.destinations)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _destinationTile(destination, data),
          ),
        if (data.warnings.isNotEmpty)
          Text(
            data.warnings.join(' '),
            style: AppTextStyles.of(context).caption,
          ),
      ],
    ),
  );

  Widget _destinationTile(Destination destination, Recommendation data) {
    final activityCount = data.activitiesFor(destination.id).length;
    final dayCount = data.dayCountFor(destination.id);
    final subtitle = [
      if (activityCount > 0)
        '$activityCount ${activityCount == 1 ? 'activity' : 'activities'}',
      if (dayCount > 0) '$dayCount-day itinerary',
    ].join(' · ');
    final action = widget.itineraryAction;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.of(context).surfaceLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  destination.region != null
                      ? '${destination.name}, ${destination.region}'
                      : destination.name,
                  style: AppTextStyles.of(
                    context,
                  ).body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '~\$${destination.estimatedCostPerPerson.amount.round()}/person',
                style: AppTextStyles.of(
                  context,
                ).caption.copyWith(color: AppColors.of(context).accentEnd),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(destination.rationale, style: AppTextStyles.of(context).caption),
          if (destination.matchedPreferences.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final pref in destination.matchedPreferences) _chip(pref),
              ],
            ),
          ],
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: AppTextStyles.of(
                context,
              ).caption.copyWith(color: AppColors.of(context).textMuted),
            ),
          ],
          if (action != null && dayCount > 0) ...[
            const SizedBox(height: 10),
            _addButton(action, destination, data),
          ],
        ],
      ),
    );
  }

  Widget _addButton(
    ItineraryAction action,
    Destination destination,
    Recommendation data,
  ) {
    final busy = _busy.contains(destination.id);
    final added = !busy && action.isAlreadyAdded(destination, data);
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: ValueKey('add-to-itinerary-${destination.id}'),
        onPressed: busy || added ? null : () => _add(action, destination, data),
        icon: busy
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.of(context).accentEnd,
                ),
              )
            : Icon(
                added ? Icons.check_rounded : Icons.playlist_add_rounded,
                size: 18,
              ),
        label: Text(added ? 'Already in itinerary' : action.label),
      ),
    );
  }

  Widget _chip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.of(context).accentStart.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: AppTextStyles.of(
        context,
      ).caption.copyWith(color: AppColors.of(context).accentEnd),
    ),
  );
}
