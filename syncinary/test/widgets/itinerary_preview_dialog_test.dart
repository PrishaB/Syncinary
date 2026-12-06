import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:syncinary/services/recommendation_to_schedule.dart';
import 'package:syncinary/theme/app_theme.dart';
import 'package:syncinary/widgets/itinerary_preview_dialog.dart';

PendingScheduleItem _item(int day, String title) => PendingScheduleItem(
  date: DateTime(2026, 6, day),
  dayKey: '2026-06-0$day',
  title: title,
  details: '',
);

final _items = [
  _item(1, 'A'),
  _item(1, 'B'),
  _item(2, 'C'),
  _item(2, 'D'),
  _item(2, 'E'),
  _item(3, 'F'),
  _item(3, 'G'),
];

void main() {
  late List<PendingScheduleItem>? result;
  var closed = false;

  Future<void> open(
    WidgetTester tester, {
    bool suggest = false,
    int skipped = 0,
    ItemResolver? resolve,
  }) async {
    result = null;
    closed = false;
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showItineraryPreview(
                context,
                items: _items,
                skipped: skipped,
                suggest: suggest,
                formatDay: (d) => 'Day ${d.day}',
                resolve: resolve,
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder box(int i) => find.byKey(ValueKey('preview-item-$i'));

  testWidgets(
    '[104-5] every item starts checked and confirming returns them in order',
    (tester) async {
      await open(tester);
      expect(find.byType(CheckboxListTile), findsNWidgets(7));
      expect(find.text('Add 7 items?'), findsOneWidget);

      await tester.tap(find.text('Add 7 items'));
      await tester.pumpAndSettle();
      expect(result, _items);
    },
  );

  testWidgets(
    '[104-5] unchecking shows N of T and returns only the checked items',
    (tester) async {
      await open(tester);
      await tester.tap(box(1));
      await tester.tap(box(4));
      await tester.pump();
      expect(find.text('Add 5 of 7 items?'), findsOneWidget);

      await tester.tap(box(1));
      await tester.pump();
      expect(find.text('Add 6 of 7 items'), findsOneWidget);
      await tester.tap(box(1));
      await tester.pump();

      await tester.tap(find.text('Add 5 of 7 items'));
      await tester.pumpAndSettle();
      expect(result!.map((i) => i.title), ['A', 'C', 'D', 'F', 'G']);
    },
  );

  testWidgets(
    '[104-5] Clear all disables confirm and Select all restores everything',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('Clear all'));
      await tester.pump();
      expect(find.text('Select all'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      await tester.tap(find.text('Select all'));
      await tester.pump();
      expect(find.text('Clear all'), findsOneWidget);
      expect(find.text('Add 7 items'), findsOneWidget);
    },
  );

  testWidgets('[104-5] cancel and barrier dismiss return null', (tester) async {
    await open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);

    await open(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
  });

  testWidgets('[104-5] a member sees Suggest wording for a partial selection', (
    tester,
  ) async {
    await open(tester, suggest: true);
    await tester.tap(box(0));
    await tester.tap(box(1));
    await tester.pump();
    expect(find.text('Suggest 5 of 7 items?'), findsOneWidget);
    expect(find.text('Suggest 5 of 7 items'), findsOneWidget);
  });

  testWidgets('[104-5] skipped duplicates are a caption, not checkboxes', (
    tester,
  ) async {
    await open(tester, skipped: 2);
    expect(
      find.text('2 already in the itinerary will be skipped.'),
      findsOneWidget,
    );
    expect(find.byType(CheckboxListTile), findsNWidgets(_items.length));
  });

  group('with a resolver', () {
    late List<PendingScheduleItem> asked;
    late Completer<List<PendingScheduleItem>> done;
    late void Function(int) report;

    Future<List<PendingScheduleItem>> resolve(
      List<PendingScheduleItem> items,
      void Function(int) onProgress,
    ) {
      asked = items;
      report = onProgress;
      return done.future;
    }

    testWidgets(
      '[254-3] only checked items are resolved, with progress, and the result is returned',
      (tester) async {
        done = Completer();
        await open(tester, resolve: resolve);
        for (var i = 2; i < 7; i++) {
          await tester.tap(box(i));
        }
        await tester.pump();
        await tester.tap(find.text('Add 2 of 7 items'));
        await tester.pump();

        expect(asked.map((i) => i.title), ['A', 'B']);
        expect(find.text('Finding places… 0 of 2'), findsOneWidget);
        expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNull);
        expect(tester.widget<CheckboxListTile>(box(0)).onChanged, isNull);

        report(1);
        await tester.pump();
        expect(find.text('Finding places… 1 of 2'), findsOneWidget);

        final resolved = [_item(1, 'A*'), _item(1, 'B*')];
        done.complete(resolved);
        await tester.pump(); // let the lookup result reach the dialog
        await tester.pumpAndSettle();
        expect(closed, isTrue);
        expect(result, resolved);
      },
    );

    testWidgets('[254-3] cancelling during lookups returns null', (
      tester,
    ) async {
      done = Completer();
      await open(tester, resolve: resolve);
      await tester.tap(find.text('Add 7 items'));
      await tester.pump();
      await tester.tapAt(const Offset(5, 5)); // barrier is locked
      await tester.pump();
      expect(find.text('Finding places… 0 of 7'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      done.complete(_items);
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
