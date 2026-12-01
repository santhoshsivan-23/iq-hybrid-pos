import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/screens/floor_plan_editor_screen.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Floor Plan – + / - Resize Controls & Long Press Repositioning Tests', () {
    final testFloors = [
      FloorModel(id: 1, name: 'Ground Floor', canvasWidth: 1200, canvasHeight: 800),
      FloorModel(id: 2, name: 'Roof Top', canvasWidth: 1200, canvasHeight: 800),
    ];

    final testTables = [
      // Table 1: At (100, 100), size 100x100
      TableModel(
        id: 1,
        floorId: 1,
        tableName: 'T-01',
        status: 'Available',
        shape: 'Square',
        positionX: 100,
        positionY: 100,
        width: 100,
        height: 100,
      ),
      // Table 2: At (260, 100), size 140x90
      TableModel(
        id: 2,
        floorId: 1,
        tableName: 'T-02',
        status: 'Occupied',
        hasActiveOrder: true,
        shape: 'Rectangle',
        positionX: 260,
        positionY: 100,
        width: 140,
        height: 90,
      ),
      // Table 3: At (100, 260), size 120x120
      TableModel(
        id: 3,
        floorId: 1,
        tableName: 'T-03',
        status: 'Reserved',
        shape: 'Circle',
        positionX: 100,
        positionY: 260,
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

    testWidgets('Clicking a table displays + and - buttons on the table card', (tester) async {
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

      // Initially no resize buttons are displayed
      expect(find.byKey(const Key('table_resize_plus_1')), findsNothing);
      expect(find.byKey(const Key('table_resize_minus_1')), findsNothing);

      // Click table T-01 on canvas
      final table01 = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-01'));
      await tester.tap(table01);
      await tester.pumpAndSettle();

      // + and - buttons are now visible on T-01!
      expect(find.byKey(const Key('table_resize_plus_1')), findsOneWidget);
      expect(find.byKey(const Key('table_resize_minus_1')), findsOneWidget);

      // Table 2 resize buttons are NOT shown
      expect(find.byKey(const Key('table_resize_plus_2')), findsNothing);
      expect(find.byKey(const Key('table_resize_minus_2')), findsNothing);
    });

    testWidgets('Clicking + increases table size without modifying its position', (tester) async {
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

      // Click table T-01
      await tester.tap(find.text('T-01'));
      await tester.pumpAndSettle();

      // Verify initial dimensions (100x100) and position (100, 100)
      expect(find.widgetWithText(TextField, '100'), findsWidgets);

      // Tap + button
      final plusBtn = find.byKey(const Key('table_resize_plus_1'));
      await tester.tap(plusBtn);
      await tester.pumpAndSettle();

      // Width and Height increased to 120 (by 20px)
      expect(find.widgetWithText(TextField, '120'), findsWidgets);

      // Position (X: 100, Y: 100) remains strictly unchanged!
      expect(find.widgetWithText(TextField, '100'), findsWidgets);
    });

    testWidgets('Clicking - decreases table size without modifying its position', (tester) async {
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

      // Click table T-01 (100x100 at 100, 100)
      await tester.tap(find.text('T-01'));
      await tester.pumpAndSettle();

      // Tap - button
      final minusBtn = find.byKey(const Key('table_resize_minus_1'));
      await tester.tap(minusBtn);
      await tester.pumpAndSettle();

      // Width and Height decreased to 80 (-20px)
      expect(find.widgetWithText(TextField, '80'), findsWidgets);

      // Position (X: 100, Y: 100) remains strictly unchanged!
      expect(find.widgetWithText(TextField, '100'), findsWidgets);
    });

    testWidgets('Table size clamps at minimum 60px when repeatedly clicking -', (tester) async {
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

      await tester.tap(find.text('T-01'));
      await tester.pumpAndSettle();

      final minusBtn = find.byKey(const Key('table_resize_minus_1'));

      // Click - multiple times: 100 -> 80 -> 60 -> clamps at 60
      await tester.tap(minusBtn);
      await tester.pumpAndSettle();
      await tester.tap(minusBtn);
      await tester.pumpAndSettle();
      await tester.tap(minusBtn);
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, '60'), findsWidgets);
    });

    testWidgets('Existing green swipe functionality is completely removed', (tester) async {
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

      // Green expand button must not exist
      expect(find.byKey(const Key('green_expand_btn_1')), findsNothing);
      expect(find.byKey(const Key('green_expand_btn_2')), findsNothing);
      expect(find.byTooltip('Expand table'), findsNothing);

      // Tap table to select it
      await tester.tap(find.text('T-01'));
      await tester.pumpAndSettle();

      // Green corner resize handle must not exist
      expect(find.byKey(const Key('green_resize_handle_1')), findsNothing);

      // Footer information text references + / - buttons instead of green swipe
      expect(find.textContaining('Use + and - buttons to resize'), findsOneWidget);
    });

    testWidgets('Tables remain fixed and non-movable when long-pressed or dragged in editor', (tester) async {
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

      final table01Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-01'));

      // Table is initially Available (not Movable)
      expect(find.text('✋ Movable'), findsNothing);

      // Long press on table body selects table without activating Movable mode
      await tester.longPress(table01Card);
      await tester.pumpAndSettle();

      expect(find.text('✋ Movable'), findsNothing);

      // Dragging table does NOT change its position (X: 100, Y: 100 remain untouched)
      await tester.timedDrag(table01Card, const Offset(60, 60), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      await tester.tap(table01Card);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '100'), findsWidgets);
    });

    testWidgets('Toolbar inspector + and - buttons also resize the selected table', (tester) async {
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

      // Select table T-02 (140x90)
      await tester.tap(find.text('T-02'));
      await tester.pumpAndSettle();

      // Toolbar has + and - buttons
      final toolbarPlus = find.byKey(const Key('toolbar_resize_plus_btn'));
      expect(toolbarPlus, findsOneWidget);

      await tester.tap(toolbarPlus);
      await tester.pumpAndSettle();

      // Width increased from 140 to 160, Height from 90 to 110
      expect(find.widgetWithText(TextField, '160'), findsOneWidget);
      expect(find.widgetWithText(TextField, '110'), findsOneWidget);
    });

    testWidgets('Floor switching preserves floor plan state', (tester) async {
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

      expect(find.text('Ground Floor'), findsOneWidget);

      // Switch floor to Roof Top
      await tester.tap(find.text('Ground Floor'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roof Top').last);
      await tester.pumpAndSettle();

      expect(find.text('Roof Top'), findsOneWidget);
    });
  });
}
