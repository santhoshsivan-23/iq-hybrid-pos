import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/screens/floor_plan_editor_screen.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FloorPlanEditorScreen Tests', () {
    final testFloors = [
      FloorModel(id: 1, name: 'Ground Floor', canvasWidth: 1200, canvasHeight: 800),
      FloorModel(id: 2, name: 'First Floor', canvasWidth: 1200, canvasHeight: 800),
    ];

    final testTables = [
      TableModel(
        id: 101,
        floorId: 1,
        tableName: 'T-01',
        status: 'Available',
        shape: 'Square',
        positionX: 50,
        positionY: 50,
        width: 100,
        height: 100,
      ),
      TableModel(
        id: 102,
        floorId: 1,
        tableName: 'T-02',
        status: 'Occupied',
        hasActiveOrder: true,
        shape: 'Rectangle',
        positionX: 200,
        positionY: 100,
        width: 140,
        height: 90,
      ),
      TableModel(
        id: 103,
        floorId: 1,
        tableName: 'T-03',
        status: 'Reserved',
        shape: 'Circle',
        positionX: 400,
        positionY: 200,
        width: 120,
        height: 120,
      ),
    ];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await FloorPlanState.instance.applySyncedFloorPlan(
        floors: testFloors,
        tables: testTables,
      );
    });

    testWidgets('renders full-screen Floor Plan Editor layout with top bar, toolbar, canvas, and footer', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      // Top bar title and buttons
      expect(find.text('Floor Plan Editor'), findsOneWidget);
      expect(find.text('Back to Settings'), findsOneWidget);
      expect(find.text('Save Floor Plan'), findsOneWidget);

      // Floor dropdown
      expect(find.text('Ground Floor'), findsOneWidget);

      // Toolbar groups
      expect(find.text('Layout:'), findsOneWidget);
      expect(find.text('Auto Arrange'), findsOneWidget);
      expect(find.text('Grid Snap: ON'), findsOneWidget);
      expect(find.text('Align:'), findsOneWidget);
      expect(find.text('⫷ Left'), findsOneWidget);
      expect(find.text('⫸⫷ Center'), findsOneWidget);
      expect(find.text('Right ⫸'), findsOneWidget);
      expect(find.text('Table: '), findsOneWidget);

      // Canvas tables
      expect(find.text('T-01'), findsOneWidget);
      expect(find.text('T-02'), findsOneWidget);
      expect(find.text('T-03'), findsOneWidget);

      // Bottom footer
      expect(find.textContaining('Click a table to select'), findsOneWidget);
      expect(find.text('3 tables'), findsOneWidget);
    });

    testWidgets('tapping table selects it and populates property inspector', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      // Initially no table selected
      expect(find.text('—'), findsOneWidget);

      // Tap table T-01
      await tester.tap(find.text('T-01'));
      await tester.pumpAndSettle();

      // Inspector now displays T-01 properties
      expect(find.text('T-01'), findsNWidgets(2)); // On table card and in inspector
      expect(find.text('100'), findsWidgets); // W and H
      expect(find.text('50'), findsWidgets); // X and Y
    });

    testWidgets('Grid Snap toggle switches between ON and OFF', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Grid Snap: ON'), findsOneWidget);

      // Tap Grid Snap toggle
      await tester.tap(find.text('Grid Snap: ON'));
      await tester.pumpAndSettle();

      expect(find.text('Grid Snap: OFF'), findsOneWidget);

      // Tap again to turn back ON
      await tester.tap(find.text('Grid Snap: OFF'));
      await tester.pumpAndSettle();

      expect(find.text('Grid Snap: ON'), findsOneWidget);
    });

    testWidgets('Back button pops the screen', (tester) async {
      bool popped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  final res = await Navigator.of(ctx).push(
                    MaterialPageRoute(builder: (_) => const FloorPlanEditorScreen(initialFloorId: 1)),
                  );
                  if (res == false || res == null) popped = true;
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      // Open editor
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Floor Plan Editor'), findsOneWidget);

      // Click Back to Settings
      await tester.tap(find.text('Back to Settings'));
      await tester.pumpAndSettle();

      expect(popped, isTrue);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('tables are fixed and non-movable on long-press and drag', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1600, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      // Table T-01 is initially Available and non-movable
      expect(find.text('✋ Movable'), findsNothing);

      final table01Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-01'));

      // Long press table T-01 does NOT activate Movable mode
      await tester.longPress(table01Card);
      await tester.pumpAndSettle();
      expect(find.text('✋ Movable'), findsNothing);

      // Dragging table T-01 does NOT reposition it (X and Y remain 50)
      await tester.timedDrag(table01Card, const Offset(80, 80), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, '50'), findsWidgets);
    });

    testWidgets('tapping table displays + and - buttons; clicking + increases size, clicking - decreases size without altering position', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1600, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      // Initially no resize buttons visible
      expect(find.byKey(const Key('table_resize_plus_101')), findsNothing);
      expect(find.byKey(const Key('table_resize_minus_101')), findsNothing);

      // Tap table T-01 on canvas
      final table01Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-01'));
      await tester.tap(table01Card);
      await tester.pumpAndSettle();

      // + and - buttons are displayed!
      final plusBtn = find.byKey(const Key('table_resize_plus_101'));
      final minusBtn = find.byKey(const Key('table_resize_minus_101'));
      expect(plusBtn, findsOneWidget);
      expect(minusBtn, findsOneWidget);

      // Initial dimensions in inspector are 100x100 at position (50, 50)
      expect(find.widgetWithText(TextField, '100'), findsWidgets);
      expect(find.widgetWithText(TextField, '50'), findsWidgets);

      // Click + button to increase size (+20px)
      await tester.tap(plusBtn);
      await tester.pumpAndSettle();

      // Size increased to 120x120! Position remains strictly 50, 50!
      expect(find.widgetWithText(TextField, '120'), findsWidgets);
      expect(find.widgetWithText(TextField, '50'), findsWidgets);

      // Click - button twice to decrease size (-20px each -> 120 -> 100 -> 80)
      await tester.tap(minusBtn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '100'), findsWidgets);

      await tester.tap(minusBtn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '80'), findsWidgets);
      expect(find.widgetWithText(TextField, '50'), findsWidgets); // Position untouched!
    });

    testWidgets('green swipe controls are completely removed and swiping does not trigger expand', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1600, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      // No green arrow button or green resize handle exists
      expect(find.byKey(const Key('green_expand_btn_101')), findsNothing);
      expect(find.byKey(const Key('green_resize_handle_101')), findsNothing);
      expect(find.byTooltip('Expand table'), findsNothing);

      final table02Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-02'));

      // Swiping table does not expand or mutate table
      await tester.drag(table02Card, const Offset(80, 0));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('green_expand_btn_102')), findsNothing);
    });

    testWidgets('toolbar Auto Arrange and Align respond properly and canvas fits full screen width with vertical-only scroll', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1024, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      // No InteractiveViewer and no horizontal Zoom buttons on canvas
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.text('+ Zoom'), findsNothing);
      expect(find.text('- Zoom'), findsNothing);
      expect(find.text('Reset View'), findsNothing);

      // Canvas uses vertical-only SingleChildScrollView matching full available width
      final scrollFinder = find.byKey(const Key('floor_plan_editor_vertical_scroll'));
      expect(scrollFinder, findsOneWidget);
      final scrollWidget = tester.widget<SingleChildScrollView>(scrollFinder);
      expect(scrollWidget.scrollDirection, Axis.vertical);
      final scrollBox = tester.getSize(scrollFinder);
      expect(scrollBox.width, closeTo(1024.0, 1.0));

      // All tables remain within viewport width (zero horizontal overflow)
      for (final name in ['T-01', 'T-02', 'T-03']) {
        final rect = tester.getRect(find.descendant(of: find.byType(AnimatedPositioned), matching: find.text(name)));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(1024.0));
      }

      // Select table T-01 on canvas
      final table01Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-01'));
      await tester.tap(table01Card);
      await tester.pumpAndSettle();

      // Tap alignment buttons
      await tester.tap(find.text('⫷ Left'));
      await tester.pumpAndSettle();
      expect(find.text('20'), findsWidgets); // Left aligned to 20px

      await tester.tap(find.text('⤒ Top'));
      await tester.pumpAndSettle();
      expect(find.text('20'), findsWidgets); // Top aligned to 20px

      // Tap Auto Arrange
      await tester.tap(find.text('Auto Arrange'));
      await tester.pumpAndSettle();
      expect(find.text('Tables auto-arranged in a neat grid.'), findsOneWidget);
    });
  });
}
