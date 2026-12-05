import 'package:flutter/material.dart';

import '../services/recommendation_to_schedule.dart';
import '../theme/app_theme.dart';

/// Lists [items] by day with a checkbox each, all checked, and asks to add the
/// checked ones, or to suggest them when [suggest]. [skipped] items already in
/// the itinerary are only counted. Returns the checked items in their original
/// order, or null on cancel.
///
/// With [resolve], confirming first passes the checked items through it (e.g.
/// place lookups) while the dialog shows progress, and returns its result.
/// Only checked items are resolved.
Future<List<PendingScheduleItem>?> showItineraryPreview(
  BuildContext context, {
  required List<PendingScheduleItem> items,
  required int skipped,
  required bool suggest,
  required String Function(DateTime) formatDay,
  ItemResolver? resolve,
}) {
  return showDialog<List<PendingScheduleItem>>(
    context: context,
    barrierDismissible: resolve == null,
    builder: (_) => _ItineraryPreviewDialog(
      items: items,
      skipped: skipped,
      suggest: suggest,
      formatDay: formatDay,
      resolve: resolve,
    ),
  );
}

/// Transforms the checked items before they are returned, reporting how many
/// are done through `onProgress`.
typedef ItemResolver =
    Future<List<PendingScheduleItem>> Function(
      List<PendingScheduleItem> items,
      void Function(int done) onProgress,
    );

class _ItineraryPreviewDialog extends StatefulWidget {
  const _ItineraryPreviewDialog({
    required this.items,
    required this.skipped,
    required this.suggest,
    required this.formatDay,
    this.resolve,
  });

  final List<PendingScheduleItem> items;
  final int skipped;
  final bool suggest;
  final String Function(DateTime) formatDay;
  final ItemResolver? resolve;

  @override
  State<_ItineraryPreviewDialog> createState() =>
      _ItineraryPreviewDialogState();
}

class _ItineraryPreviewDialogState extends State<_ItineraryPreviewDialog> {
  // Indices, so a selection never depends on how titles compare.
  late final Set<int> _selected = {
    for (var i = 0; i < widget.items.length; i++) i,
  };

  // Set while [ItemResolver] runs: how many of how many are done.
  (int, int)? _progress;
  bool _cancelled = false;

  Future<void> _confirm() async {
    final checked = [
      for (final i in _selected.toList()..sort()) widget.items[i],
    ];
    final resolve = widget.resolve;
    if (resolve == null) {
      Navigator.pop(context, checked);
      return;
    }
    setState(() => _progress = (0, checked.length));
    final resolved = await resolve(checked, (done) {
      if (mounted && !_cancelled) {
        setState(() => _progress = (done, checked.length));
      }
    });
    if (mounted && !_cancelled) Navigator.pop(context, resolved);
  }

  void _cancel() {
    _cancelled = true;
    Navigator.pop(context);
  }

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
    final progress = _progress;
    final busy = progress != null;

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
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            if (allSelected) {
                              _selected.clear();
                            } else {
                              _selected.addAll([
                                for (var i = 0; i < total; i++) i,
                              ]);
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
                    onChanged: busy
                        ? null
                        : (on) => setState(() {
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
              if (progress != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Finding places… ${progress.$1} of ${progress.$2}',
                  style: AppTextStyles.of(context).caption,
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: progress.$2 == 0 ? null : progress.$1 / progress.$2,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: const Text('Cancel')),
        FilledButton(
          onPressed: n == 0 || busy ? null : _confirm,
          child: Text('$verb $count'),
        ),
      ],
    );
  }
}
