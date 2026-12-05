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

/// FR-104 suggestions panel. Shows the group's latest saved recommendation
/// and calls the proxy only when none is saved yet or the user taps Refresh
/// (each call is billed). Later changes to [searchContext] just flag the
/// result as out of date. Renders one of four states — loading, success,
/// empty, or error with retry — independently of whatever page embeds it, so
/// a slow or failed recommendation never blocks the rest of that page.
///
/// A null [searchContext] means the host is still loading what goes in the
/// request; the panel shows the loading state without fetching. A different
/// group reloads. [embedded] drops the outer card, for hosts that already sit
/// in one. [itineraryAction], when set, adds a button to each destination tile.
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
  final _busy = <String>{};
  SavedRecommendation? _saved;
  bool _loading = true;
  bool _failed = false;
  bool _noData = false;
  bool _refreshing = false;
  bool _refreshFailed = false;
  bool _stale = false;
  // The context the shown recommendation was loaded or refreshed for.
  SearchContext? _basis;
  // Bumped on each load so a result for an earlier group is dropped.
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    if (widget.searchContext != null) _load();
  }

  @override
  void didUpdateWidget(SuggestionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final searchContext = widget.searchContext;
    if (searchContext == null) return;
    final basis = _basis;
    if (basis == null || basis.groupId != searchContext.groupId) {
      _load();
    } else if (!_stale && !searchContext.sameRequestAs(basis)) {
      setState(() => _stale = true);
    }
  }

  /// Reads the saved recommendation; asks the proxy once only if none exists.
  /// A failed read is an error, never a reason to call the proxy.
  Future<void> _load() async {
    final searchContext = widget.searchContext!;
    final loadId = ++_loadId;
    setState(() {
      _basis = searchContext;
      _saved = null;
      _loading = true;
      _failed = _noData = _refreshing = _refreshFailed = _stale = false;
    });
    var result = await widget.service.loadLatestSaved(searchContext.groupId);
    if (result is NoSavedRecommendation) {
      result = await widget.service.fetchRecommendations(searchContext);
    }
    if (!mounted || loadId != _loadId) return;
    setState(() {
      _loading = false;
      if (result is RecommendationSuccess) {
        _saved = result.saved;
      } else {
        // empty_payload means "not enough data to recommend from", not a
        // failure worth alarming the user about.
        _noData = result is RecommendationFailure &&
            result.error == RecommendationError.emptyPayload;
        _failed = !_noData;
      }
    });
  }

  Future<void> _refresh() async {
    final searchContext = widget.searchContext;
    if (searchContext == null || _refreshing) return;
    final loadId = _loadId;
    setState(() {
      _refreshing = true;
      _refreshFailed = false;
    });
    final result = await widget.service.fetchRecommendations(searchContext);
    if (!mounted || loadId != _loadId) return;
    setState(() {
      _refreshing = false;
      if (result is RecommendationSuccess) {
        _saved = result.saved;
        _basis = searchContext;
        _stale = false;
      } else {
        _refreshFailed = true;
      }
    });
  }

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
    final saved = _saved;
    if (_loading) return _loadingCard();
    if (_failed) return _errorCard();
    if (saved == null || _noData || saved.data.destinations.isEmpty) {
      return _emptyCard();
    }
    return _successCard(saved.data, saved.createdAt);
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
            onPressed: _load,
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

  Widget _successCard(Recommendation data, DateTime createdAt) => _card(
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
        const SizedBox(height: 6),
        _refreshBar(createdAt),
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

  Widget _refreshBar(DateTime createdAt) {
    final colors = AppColors.of(context);
    final caption = AppTextStyles.of(context).caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Generated ${_ago(createdAt)}', style: caption),
            ),
            if (_refreshing)
              SizedBox(
                key: const Key('suggestions-refreshing'),
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accentEnd,
                ),
              )
            else
              TextButton.icon(
                key: const Key('suggestions-refresh'),
                onPressed: _refresh,
                icon: Icon(Icons.refresh_rounded, size: 18, color: colors.accentEnd),
                label: Text(
                  'Refresh',
                  style: caption.copyWith(color: colors.accentEnd),
                ),
              ),
          ],
        ),
        if (_stale && !_refreshing)
          Text(
            'Your plan changed. Refresh for new suggestions.',
            key: const Key('suggestions-stale'),
            style: caption.copyWith(color: colors.warning),
          ),
        if (_refreshFailed)
          Text(
            "Couldn't refresh. Showing the previous suggestions.",
            key: const Key('suggestions-refresh-error'),
            style: caption.copyWith(color: colors.warning),
          ),
      ],
    );
  }

  static String _ago(DateTime time) {
    final age = DateTime.now().difference(time);
    if (age.inMinutes < 1) return 'just now';
    if (age.inHours < 1) return '${age.inMinutes} min ago';
    if (age.inDays < 1) return '${age.inHours} h ago';
    return '${age.inDays} d ago';
  }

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
