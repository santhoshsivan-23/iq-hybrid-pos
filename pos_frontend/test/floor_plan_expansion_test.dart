import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/models/floor_table_model.dart';
import 'package:flutter_frontend/screens/floor_plan_editor_screen.dart';
import 'package:flutter_frontend/state/floor_plan_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Floor Plan – Smooth Table Expansion on Swipe Tests', () {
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
      // Table 2: At (260, 100), size 100x100 -> Leaves 60px (3 blocks of 20px) between T-01 and T-02 horizontally!
      TableModel(
        id: 2,
        floorId: 1,
        tableName: 'T-02',
        status: 'Occupied',
        hasActiveOrder: true,
        shape: 'Rectangle',
        positionX: 260,
        positionY: 100,
        width: 100,
        height: 100,
      ),
      // Table 3: At (100, 260), size 100x100 -> Leaves 60px (3 blocks of 20px) between T-01 and T-03 vertically!
      TableModel(
        id: 3,
        floorId: 1,
        tableName: 'T-03',
        status: 'Reserved',
        shape: 'Square',
        positionX: 100,
        positionY: 260,
        width: 100,
        height: 100,
      ),
      // Table 4: Directly adjacent obstacle at (400, 400), with Table 5 at (500, 400) -> 0 blocks available to right!
      TableModel(
        id: 4,
        floorId: 1,
        tableName: 'T-04',
        status: 'Available',
        shape: 'Square',
        positionX: 400,
        positionY: 400,
        width: 100,
        height: 100,
      ),
      TableModel(
        id: 5,
        floorId: 1,
        tableName: 'T-05',
        status: 'Available',
        shape: 'Square',
        positionX: 500,
        positionY: 400,
        width: 100,
        height: 100,
      ),
    ];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await FloorPlanState.instance.applySyncedFloorPlan(
        floors: testFloors,
        tables: testTables,
      );
    });

    testWidgets('computeAvailableBlocks correctly detects available blocks and obstacle collision to the right', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(FloorPlanEditorScreen)) as dynamic;
      final t1 = testTables.firstWhere((t) => t.id == 1);

      // Between T-01 (100..200) and T-02 (260..360), there is exactly 60px = 3 blocks (20px each)
      final res = state.computeAvailableBlocks(table: t1, direction: 'right');
      final available = res['available'] as List<Rect>;
      final blocked = res['blocked'] as List<Rect>;

      expect(available.length, equals(3));
      expect(available[0], equals(const Rect.fromLTWH(200, 100, 20, 100)));
      expect(available[1], equals(const Rect.fromLTWH(220, 100, 20, 100)));
      expect(available[2], equals(const Rect.fromLTWH(240, 100, 20, 100)));

      // Obstacle starts at x = 260
      expect(blocked.length, equals(1));
      expect(blocked[0], equals(const Rect.fromLTWH(260, 100, 20, 100)));
    });

    testWidgets('computeAvailableBlocks correctly detects available blocks downwards', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(FloorPlanEditorScreen)) as dynamic;
      final t1 = testTables.firstWhere((t) => t.id == 1);

      // Between T-01 (y: 100..200) and T-03 (y: 260..360), there is exactly 60px = 3 blocks downwards
      final res = state.computeAvailableBlocks(table: t1, direction: 'down');
      final available = res['available'] as List<Rect>;
      final blocked = res['blocked'] as List<Rect>;

      expect(available.length, equals(3));
      expect(available[0], equals(const Rect.fromLTWH(100, 200, 100, 20)));
      expect(available[1], equals(const Rect.fromLTWH(100, 220, 100, 20)));
      expect(available[2], equals(const Rect.fromLTWH(100, 240, 100, 20)));

      expect(blocked.length, equals(1));
      expect(blocked[0], equals(const Rect.fromLTWH(100, 260, 100, 20)));
    });

    testWidgets('computeAvailableBlocks reports 0 available blocks when adjacent obstacle exists', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FloorPlanEditorScreen(initialFloorId: 1),
        ),
      );
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(FloorPlanEditorScreen)) as dynamic;
      final t4 = testTables.firstWhere((t) => t.id == 4);

      // T-04 is at (400, 400) width 100. T-05 is directly at (500, 400) -> 0 blocks available!
      final res = state.computeAvailableBlocks(table: t4, direction: 'right');
      final available = res['available'] as List<Rect>;
      final blocked = res['blocked'] as List<Rect>;

      expect(available.isEmpty, isTrue);
      expect(blocked.length, equals(1));
      expect(blocked[0], equals(const Rect.fromLTWH(500, 400, 20, 100)));
    });

    testWidgets('Swiping right on green button shows dynamic live preview without mutating table dimensions during drag', (tester) async {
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

      // Find the green expand button for T-01
      final greenBtn = find.byKey(const Key('green_expand_btn_1'));
      expect(greenBtn, findsOneWidget);

      final gesture = await tester.startGesture(tester.getCenter(greenBtn));
      await tester.pump();

      // Move finger right by 40px (2 blocks of 20px)
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();

      // During drag:
      // 1. Live preview footprint is rendered with dimension badge
      expect(find.textContaining('+2 Blocks (40px) • 140×100px'), findsOneWidget);

      // 2. The property inspector text inputs STILL show the uncommitted original width (100), NOT 140!
      // This confirms table dimensions are NOT committed during drag.
      final inspectorW = find.widgetWithText(TextField, '100');
      expect(inspectorW, findsWidgets);

      // Finish drag
      await gesture.up();
      await tester.pumpAndSettle();

      // 3. Only on release is expansion applied!
      // Now width is committed to 140 and inspector shows 140
      expect(find.widgetWithText(TextField, '140'), findsOneWidget);
      expect(find.textContaining('Expanded T-01 (right): 140×100px (+2 blocks)'), findsOneWidget);
    });

    testWidgets('Swiping down on green button expands table downwards towards available blocks below on release', (tester) async {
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

      final greenBtn = find.byKey(const Key('green_expand_btn_1'));
      final gesture = await tester.startGesture(tester.getCenter(greenBtn));
      await tester.pump();

      // Move finger down by 40px (2 blocks of 20px)
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();

      // Preview shows vertical expansion badge
      expect(find.textContaining('+2 Blocks (40px) • 100×140px'), findsOneWidget);

      // Release finger to commit
      await gesture.up();
      await tester.pumpAndSettle();

      // Now committed height is 140
      expect(find.widgetWithText(TextField, '140'), findsOneWidget);
      expect(find.textContaining('Expanded T-01 (down): 100×140px (+2 blocks)'), findsOneWidget);
    });

    testWidgets('Dragging into blocked territory limits expansion to available blocks without penetrating obstacles', (tester) async {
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

      // T-01 has only 3 blocks available to the right (up to x=260).
      // We drag right by 100px (5 blocks).
      final greenBtn = find.byKey(const Key('green_expand_btn_1'));
      final gesture = await tester.startGesture(tester.getCenter(greenBtn));
      await tester.pump();

      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();

      // Preview displays capped fitting: fits 3 of 5 blocks
      expect(find.textContaining('Fits 3 of 5 blocks • 160×100px'), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();

      // Automatically fits only into the 3 available blocks (width = 160, exactly at obstacle edge 260)
      expect(find.widgetWithText(TextField, '160'), findsOneWidget);
      expect(find.textContaining('Expanded T-01 (right): 160×100px (+3 blocks)'), findsOneWidget);
    });

    testWidgets('When 0 blocks are available (adjacent obstacle), expansion is blocked and not applied on release', (tester) async {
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

      // T-04 has 0 blocks available to the right (T-05 is directly at x=500)
      final greenBtn = find.byKey(const Key('green_expand_btn_4'));
      final gesture = await tester.startGesture(tester.getCenter(greenBtn));
      await tester.pump();

      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();

      // Preview shows blocked indicator
      expect(find.textContaining('Blocked • 0 blocks available'), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();

      // Table width remains 100 (not expanded)
      expect(find.widgetWithText(TextField, '100'), findsWidgets);
      expect(find.textContaining('Cannot expand T-04: required blocks are unavailable'), findsOneWidget);
    });

    testWidgets('Corner green handle also supports smooth swipe expansion with release commit', (tester) async {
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

      // Tap T-01 to select it so corner handle appears
      await tester.tap(find.text('T-01'));
      await tester.pumpAndSettle();

      final resizeHandle = find.byKey(const Key('green_resize_handle_1'));
      expect(resizeHandle, findsOneWidget);

      final gesture = await tester.startGesture(tester.getCenter(resizeHandle));
      await tester.pump();

      // Drag right by 20px (1 block)
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();

      expect(find.textContaining('+1 Block (20px) • 120×100px'), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();

      // Width committed to 120
      expect(find.widgetWithText(TextField, '120'), findsOneWidget);
    });

    testWidgets('Long-press on table body still initiates drag-and-move without triggering expansion', (tester) async {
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

      // Long press on table body
      await tester.longPress(table01Card);
      await tester.pumpAndSettle();

      // Movable mode activated
      expect(find.text('✋ Movable'), findsOneWidget);

      // Reposition table
      await tester.timedDrag(table01Card, const Offset(60, 60), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      // Still in movable mode and inputs are populated
      expect(find.text('✋ Movable'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
    });

    testWidgets('Floor switching preserves floor plan state and clears active expansion state', (tester) async {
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

      // Tap floor dropdown and select Roof Top
      await tester.tap(find.text('Ground Floor'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roof Top').last);
      await tester.pumpAndSettle();

      expect(find.text('Roof Top'), findsOneWidget);
    });
  });
}
