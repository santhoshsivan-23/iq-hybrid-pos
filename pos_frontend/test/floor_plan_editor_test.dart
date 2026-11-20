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
  });
}
