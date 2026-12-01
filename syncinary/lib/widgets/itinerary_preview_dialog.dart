import 'package:flutter/material.dart';

import '../services/recommendation_to_schedule.dart';
import '../theme/app_theme.dart';

/// Lists [items] by day with a checkbox each, all checked, and asks to add the
/// checked ones, or to suggest them when [suggest]. [skipped] items already in
/// the itinerary are only counted. Returns the checked items in their original
/// order, or null on cancel.
Future<List<PendingScheduleItem>?> showItineraryPreview(
  BuildContext context, {
  required List<PendingScheduleItem> items,
  required int skipped,
  required bool suggest,
  required String Function(DateTime) formatDay,
}) {
  return showDialog<List<PendingScheduleItem>>(
    context: context,
    builder: (_) => _ItineraryPreviewDialog(
      items: items,
      skipped: skipped,
      suggest: suggest,
      formatDay: formatDay,
    ),
  );
}

class _ItineraryPreviewDialog extends StatefulWidget {
  const _ItineraryPreviewDialog({
    required this.items,
    required this.skipped,
    required this.suggest,
    required this.formatDay,
  });

  final List<PendingScheduleItem> items;
  final int skipped;
  final bool suggest;
  final String Function(DateTime) formatDay;

  @override
  State<_ItineraryPreviewDialog> createState() =>
      _ItineraryPreviewDialogState();
}

class _ItineraryPreviewDialogState extends State<_ItineraryPreviewDialog> {
  // Indices, so a selection never depends on how titles compare.
  late final Set<int> _selected = {
    for (var i = 0; i < widget.items.length; i++) i,
  };

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    final n = _selected.length;
    final allSelected = n == total;
    final byDay = <String, List<int>>{};
    for (var i = 0; i < total; i++) {
      byDay.putIfAbsent(widget.items[i].dayKey, () => []).add(i);
    }
    final verb = widget.suggest ? 'Suggest' : 'Add';
    final count = allSelected
        ? '$n ${n == 1 ? 'item' : 'items'}'
        : '$n of $total items';

    return AlertDialog(
      title: Text('$verb $count?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (total > 1)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                      } else {
                        _selected.addAll([for (var i = 0; i < total; i++) i]);
                      }
                    }),
                    child: Text(allSelected ? 'Clear all' : 'Select all'),
                  ),
                ),
              for (final day in byDay.values) ...[
                Text(
                  widget.formatDay(widget.items[day.first].date),
                  style: AppTextStyles.of(
                    context,
                  ).body.copyWith(fontWeight: FontWeight.w600),
                ),
                for (final i in day)
                  CheckboxListTile(
                    key: ValueKey('preview-item-$i'),
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _selected.contains(i),
                    onChanged: (on) => setState(() {
                      on == true ? _selected.add(i) : _selected.remove(i);
                    }),
                    title: Text(
                      widget.items[i].title,
                      style: AppTextStyles.of(context).caption,
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              if (widget.skipped > 0)
                Text(
                  '${widget.skipped} already in the itinerary will be skipped.',
                  style: AppTextStyles.of(
                    context,
                  ).caption.copyWith(color: AppColors.of(context).textMuted),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: n == 0
              ? null
              : () => Navigator.pop(context, [
                  for (final i in _selected.toList()..sort()) widget.items[i],
                ]),
          child: Text('$verb $count'),
        ),
      ],
    );
  }
}
