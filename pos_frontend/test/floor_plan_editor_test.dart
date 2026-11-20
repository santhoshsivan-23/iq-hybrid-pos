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

    testWidgets('long-pressing a table marks it movable and allows dragging to reposition', (tester) async {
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

      // Table T-01 is initially Available, not Movable
      expect(find.text('✋ Movable'), findsNothing);

      final table01Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-01'));

      // Long press table T-01 on canvas
      await tester.longPress(table01Card);
      await tester.pumpAndSettle();

      // T-01 is now marked Movable
      expect(find.text('✋ Movable'), findsOneWidget);

      // Dragging table T-01 repositions it (50 + delta snapped to 20px grid)
      await tester.timedDrag(table01Card, const Offset(60, 60), const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      // Coordinates in inspector are updated with grid snap (80)
      expect(find.text('80'), findsWidgets);
    });

    testWidgets('clicking the green arrow expands the table smoothly showing details and quick actions, and collapses on second click', (tester) async {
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

      // Initially no expanded quick actions
      expect(find.byTooltip('Next shape'), findsNothing);

      // Click green arrow for table T-01
      final greenArrow = find.byTooltip('Expand table').first;
      await tester.tap(greenArrow);
      await tester.pumpAndSettle();

      // Table is now expanded with quick actions and dimensions
      expect(find.byTooltip('Next shape'), findsOneWidget);
      expect(find.byTooltip('Smaller (-20px)'), findsOneWidget);
      expect(find.byTooltip('Larger (+20px)'), findsOneWidget);
      expect(find.byTooltip('Make Movable'), findsOneWidget);
      expect(find.textContaining('Square • 100×100px'), findsOneWidget);

      // Click green arrow again to collapse
      final collapseArrow = find.byTooltip('Collapse table').first;
      await tester.tap(collapseArrow);
      await tester.pumpAndSettle();

      // Quick actions are collapsed
      expect(find.byTooltip('Next shape'), findsNothing);
    });

    testWidgets('swiping a table expands it smoothly, and swiping back collapses it', (tester) async {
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

      expect(find.byTooltip('Next shape'), findsNothing);

      final table02Card = find.descendant(of: find.byType(AnimatedPositioned), matching: find.text('T-02'));

      // Swipe right on table T-02 (Offset(80, 0))
      await tester.drag(table02Card, const Offset(80, 0));
      await tester.pumpAndSettle();

      // Table T-02 is expanded
      expect(find.byTooltip('Next shape'), findsOneWidget);
      expect(find.textContaining('Rectangle • 140×90px'), findsOneWidget);

      // Swipe left on table T-02 (Offset(-80, 0)) to collapse
      await tester.drag(table02Card, const Offset(-80, 0));
      await tester.pumpAndSettle();

      // Table is collapsed
      expect(find.byTooltip('Next shape'), findsNothing);
    });

    testWidgets('toolbar buttons (Zoom, Auto Arrange, Align) respond properly to clicks', (tester) async {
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

      // Tap Zoom buttons
      await tester.tap(find.text('+ Zoom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('- Zoom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset View'));
      await tester.pumpAndSettle();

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
