import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_frontend/models/category_model.dart';
import 'package:flutter_frontend/widgets/category_selector.dart';

final _categories = [
  CategoryModel(id: 1, name: 'Burgers'),
  CategoryModel(id: 2, name: 'Pizza'),
  CategoryModel(id: 3, name: 'Drinks'),
  CategoryModel(id: 4, name: 'Desserts'),
  CategoryModel(id: 5, name: 'Salads'),
  CategoryModel(id: 6, name: 'Sides'),
];

const _counts = {
  kAllCategories: 42,
  'Burgers': 12,
  'Pizza': 8,
  'Drinks': 9,
  'Desserts': 5,
  'Salads': 4,
  'Sides': 4,
};

Future<void> _pump(WidgetTester tester, Widget child, {Size size = const Size(900, 600)}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft, child: child))),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('CategoryDropdownButton', () {
    testWidgets('opens a popup listing All plus every category', (tester) async {
      await _pump(
        tester,
        CategoryDropdownButton(
          categories: _categories,
          selected: kAllCategories,
          productCounts: _counts,
          onSelected: (_) {},
        ),
      );

      // Closed: only the trigger icon is on screen.
      expect(find.text('Burgers'), findsNothing);

      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();

      expect(find.text(kAllCategories), findsOneWidget);
      for (final category in _categories) {
        expect(find.text(category.name), findsOneWidget);
      }
      // Counts ride along as badges.
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('reports the picked category', (tester) async {
      String? picked;
      await _pump(
        tester,
        CategoryDropdownButton(
          categories: _categories,
          selected: kAllCategories,
          onSelected: (name) => picked = name,
        ),
      );

      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks'));
      await tester.pumpAndSettle();

      expect(picked, 'Drinks');
    });

    testWidgets('check-marks the active category', (tester) async {
      await _pump(
        tester,
        CategoryDropdownButton(
          categories: _categories,
          selected: 'Pizza',
          onSelected: (_) {},
        ),
      );

      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });
  });

  group('CategoryCardsRow', () {
    testWidgets('renders a card per category and reports taps', (tester) async {
      String? picked;
      await _pump(
        tester,
        SizedBox(
          width: 880,
          child: CategoryCardsRow(
            categories: _categories,
            selected: kAllCategories,
            productCounts: _counts,
            onSelected: (name) => picked = name,
          ),
        ),
      );

      expect(find.text(kAllCategories), findsOneWidget);
      expect(find.text('Burgers'), findsOneWidget);
      expect(find.text('12 items'), findsOneWidget);

      await tester.tap(find.text('Burgers'));
      await tester.pumpAndSettle();
      expect(picked, 'Burgers');
    });

    testWidgets('arrows scroll the row and reflect their reachable ends',
        (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 600,
          child: CategoryCardsRow(
            categories: _categories,
            selected: kAllCategories,
            onSelected: (_) {},
          ),
        ),
      );

      // Seven cards do not fit 600px: forward is live, back is not.
      final back = tester.widget<InkWell>(
        find.ancestor(
          of: find.byIcon(Icons.chevron_left_rounded),
          matching: find.byType(InkWell),
        ),
      );
      expect(back.onTap, isNull);

      final scrollable = find.byType(Scrollable).first;
      expect(tester.widget<Scrollable>(scrollable).controller!.offset, 0);

      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pumpAndSettle();

      final offset = tester.widget<Scrollable>(scrollable).controller!.offset;
      expect(offset, greaterThan(0));

      // Having scrolled, the back arrow is now live.
      final backAfter = tester.widget<InkWell>(
        find.ancestor(
          of: find.byIcon(Icons.chevron_left_rounded),
          matching: find.byType(InkWell),
        ),
      );
      expect(backAfter.onTap, isNotNull);
    });

    testWidgets('renders without overflow on a narrow viewport', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 380,
          child: CategoryCardsRow(
            categories: _categories,
            selected: 'Pizza',
            productCounts: _counts,
            onSelected: (_) {},
          ),
        ),
        size: const Size(400, 600),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
