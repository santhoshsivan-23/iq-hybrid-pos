import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import '../services/floor_table_service.dart';
import '../state/floor_plan_state.dart';

/// Full-screen visual Floor Plan Editor for POS Frontend.
///
/// Replicates the Admin Panel Floor Plan Editor with all features:
/// - Drag-and-drop table repositioning with 20px grid snapping
/// - Bottom-right drag handle for real-time resizing (preserves 1:1 aspect ratio for Circle/Square)
/// - Auto-arrange tables in a clean 5-column grid
/// - Alignment toolbar (Left, Center, Right, Top, Middle, Bottom)
/// - Property inspector (Table name, Shape, Width, Height, X, Y coordinates)
/// - Multi-floor dropdown selector
/// - 💾 Save Floor Plan with immediate persistence and local cache sync
/// - Returns to Settings → Floor Plan Management after saving
class FloorPlanEditorScreen extends StatefulWidget {
  final int? initialFloorId;

  const FloorPlanEditorScreen({
    super.key,
    this.initialFloorId,
  });

  @override
  State<FloorPlanEditorScreen> createState() => _FloorPlanEditorScreenState();
}

class _FloorPlanEditorScreenState extends State<FloorPlanEditorScreen> {
  bool _isLoading = true;
  bool _isSaving = false;

  List<FloorModel> _floors = [];
  int? _currentFloorId;
  FloorModel? _currentFloor;

  // Editable in-memory table instances for the current floor
  List<TableModel> _tables = [];
  int? _selectedTableId;
  int? _movableTableId;
  int? _draggingTableId;
  final Set<int> _expandedTableIds = {};
  Offset _dragStartPointerGlobal = Offset.zero;
  double _dragStartTableX = 0;
  double _dragStartTableY = 0;
  double _dragCurrentTableX = 0;
  double _dragCurrentTableY = 0;
  bool _hasMovedDuringGesture = false;

  // Table Swipe Expansion State (smooth dynamic preview & release commit)
  int? _expansionTableId;
  String? _expansionDirection; // 'right' | 'down'
  Offset _expansionStartGlobal = Offset.zero;
  double _expansionPreviewWidth = 0.0;
  double _expansionPreviewHeight = 0.0;
  int _expansionAvailableBlockCount = 0;
  int _expansionRequestedBlockCount = 0;
  bool _expansionCanFit = false;
  List<Rect> _expansionAvailableBlockRects = [];
  List<Rect> _expansionBlockedBlockRects = [];

  // Toolbar settings
  bool _snapToGrid = true;
  final double _gridSize = 20.0;
  double _canvasWidth = 1200.0;
  double _canvasHeight = 800.0;

  // Inspector text editing controllers
  late final TextEditingController _wController;
  late final TextEditingController _hController;
  late final TextEditingController _xController;
  late final TextEditingController _yController;

  final TransformationController _transController = TransformationController();

  @override
  void initState() {
    super.initState();
    _wController = TextEditingController();
    _hController = TextEditingController();
    _xController = TextEditingController();
    _yController = TextEditingController();
    _loadInitialData();
  }

  @override
  void dispose() {
    _wController.dispose();
    _hController.dispose();
    _xController.dispose();
    _yController.dispose();
    _transController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() => _isLoading = true);

    try {
      await FloorPlanState.instance.ensureLoaded();
      var loadedFloors = FloorPlanState.instance.floors;
      if (loadedFloors.isEmpty) {
        final res = await FloorTableService.instance.getFloors(forceApi: true);
        if (res['success'] == true && res['floors'] is List<FloorModel>) {
          loadedFloors = res['floors'] as List<FloorModel>;
        }
      }

      int? targetId = widget.initialFloorId;
      if (targetId == null && loadedFloors.isNotEmpty) {
        targetId = loadedFloors.first.id;
      } else if (targetId != null && !loadedFloors.any((f) => f.id == targetId) && loadedFloors.isNotEmpty) {
        targetId = loadedFloors.first.id;
      }

      _floors = loadedFloors;
      _currentFloorId = targetId;

      if (targetId != null) {
        _switchFloor(targetId, notifyState: false);
      }
    } catch (e) {
      debugPrint('FloorPlanEditorScreen._loadInitialData error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _switchFloor(int floorId, {bool notifyState = true}) {
    _currentFloorId = floorId;
    _selectedTableId = null;

    final floorMatch = _floors.where((f) => f.id == floorId);
    _currentFloor = floorMatch.isNotEmpty ? floorMatch.first : null;
    _canvasWidth = (_currentFloor?.canvasWidth ?? 0) > 0 ? _currentFloor!.canvasWidth.toDouble() : 1200.0;
    _canvasHeight = (_currentFloor?.canvasHeight ?? 0) > 0 ? _currentFloor!.canvasHeight.toDouble() : 800.0;

    // Load tables for this floor from FloorPlanState
    final rawTables = FloorPlanState.instance.tablesForFloor(floorId);

    _tables = rawTables.map((t) {
      final rawShape = t.shape.isNotEmpty ? t.shape : 'Square';
      final defaultW = rawShape == 'Rectangle' ? 140.0 : 100.0;
      final defaultH = rawShape == 'Rectangle' ? 90.0 : 100.0;
      final w = t.width > 0 ? t.width : defaultW;
      final h = t.height > 0 ? t.height : defaultH;
      return t.copyWith(
        shape: rawShape,
        width: w,
        height: h,
        positionX: t.positionX,
        positionY: t.positionY,
      );
    }).toList();

    // If all tables are unpositioned at (0, 0), auto-arrange them neatly (matching Admin Panel)
    final bool allAtZero = _tables.length > 1 &&
        _tables.every((t) => t.positionX == 0.0 && t.positionY == 0.0);
    if (allAtZero) {
      _applyAutoArrange();
    }

    _updateInspectorInputs();

    if (notifyState && mounted) {
      setState(() {});
    }
  }

  TableModel? get _selectedTable {
    if (_selectedTableId == null) return null;
    final match = _tables.where((t) => t.id == _selectedTableId);
    return match.isNotEmpty ? match.first : null;
  }

  void _selectFpTable(int? id) {
    if (_selectedTableId == id) return;
    setState(() {
      _selectedTableId = id;
      _updateInspectorInputs();
    });
  }

  void _updateInspectorInputs() {
    final t = _selectedTable;
    if (t == null) {
      _wController.text = '';
      _hController.text = '';
      _xController.text = '';
      _yController.text = '';
    } else {
      _wController.text = t.width.round().toString();
      _hController.text = t.height.round().toString();
      _xController.text = t.positionX.round().toString();
      _yController.text = t.positionY.round().toString();
    }
  }

  // ── Auto Arrange ───────────────────────────────────────────
  void _applyAutoArrange() {
    const int cols = 5;
    const double startX = 40.0;
    const double startY = 40.0;
    const double gapX = 30.0;
    const double gapY = 30.0;

    final updated = <TableModel>[];
    for (int i = 0; i < _tables.length; i++) {
      final t = _tables[i];
      final int col = i % cols;
      final int row = i ~/ cols;

      final double defaultW = t.shape == 'Rectangle' ? 140.0 : 100.0;
      final double defaultH = t.shape == 'Rectangle' ? 90.0 : 100.0;
      final double w = t.width > 0 ? t.width : defaultW;
      final double h = t.height > 0 ? t.height : defaultH;

      final double x = startX + col * (defaultW + gapX);
      final double y = startY + row * (defaultH + gapY);

      updated.add(t.copyWith(
        width: w,
        height: h,
        positionX: x,
        positionY: y,
      ));
    }

    _tables = updated;
    _updateInspectorInputs();
  }

  // ── Table Alignment Actions ────────────────────────────────
  void _alignSelected(String type) {
    final t = _selectedTable;
    if (t == null) {
      _showToast('Select a table to align.', isError: true);
      return;
    }

    double newX = t.positionX;
    double newY = t.positionY;

    switch (type) {
      case 'left':
        newX = 20.0;
      case 'center':
        newX = (_canvasWidth - t.width) / 2;
      case 'right':
        newX = _canvasWidth - t.width - 20.0;
      case 'top':
        newY = 20.0;
      case 'middle':
        newY = (_canvasHeight - t.height) / 2;
      case 'bottom':
        newY = _canvasHeight - t.height - 20.0;
    }

    if (_snapToGrid) {
      newX = (newX / _gridSize).round() * _gridSize;
      newY = (newY / _gridSize).round() * _gridSize;
    }

    // Clamp inside canvas bounds
    newX = newX.clamp(0.0, _canvasWidth - t.width);
    newY = newY.clamp(0.0, _canvasHeight - t.height);

    _updateTable(t.copyWith(positionX: newX, positionY: newY));
  }

  void _updateTable(TableModel updated) {
    setState(() {
      final idx = _tables.indexWhere((t) => t.id == updated.id);
      if (idx != -1) {
        _tables[idx] = updated;
      }
      _updateInspectorInputs();
    });
  }

  // ── Table Expansion & Movable Toggles ───────────────────────
  void _toggleTableExpand(int tableId) {
    setState(() {
      if (_expandedTableIds.contains(tableId)) {
        _expandedTableIds.remove(tableId);
      } else {
        _expandedTableIds.add(tableId);
      }
    });
  }

  void _expandTable(int tableId) {
    if (!_expandedTableIds.contains(tableId)) {
      setState(() => _expandedTableIds.add(tableId));
    }
  }

  void _collapseTable(int tableId) {
    if (_expandedTableIds.contains(tableId)) {
      setState(() => _expandedTableIds.remove(tableId));
    }
  }

  void _toggleTableMovable(int tableId) {
    setState(() {
      if (_movableTableId == tableId) {
        _movableTableId = null;
      } else {
        _movableTableId = tableId;
        _selectFpTable(tableId);
      }
    });
  }

  void _cycleTableShape(TableModel table) {
    const shapes = ['Square', 'Rectangle', 'Circle'];
    final currentIdx = shapes.indexOf(table.shape);
    final nextShape = shapes[(currentIdx + 1) % shapes.length];
    _handleInspectorShapeChange(nextShape);
  }

  void _nudgeTableSize(TableModel table, double delta) {
    double newW = (table.width + delta).clamp(60.0, 400.0);
    double newH = (table.height + delta).clamp(50.0, 300.0);
    if (_snapToGrid) {
      newW = (newW / _gridSize).round() * _gridSize;
      newH = (newH / _gridSize).round() * _gridSize;
    }
    _updateTable(table.copyWith(width: newW, height: newH));
  }

  // ── Long-Press Drag & Drop (Movable Table Repositioning) ─────
  void _startLongPressDrag(TableModel table, LongPressStartDetails details) {
    _selectFpTable(table.id);
    _hasMovedDuringGesture = false;
    setState(() {
      _movableTableId = table.id;
      _draggingTableId = table.id;
      _dragStartPointerGlobal = details.globalPosition;
      _dragStartTableX = table.positionX;
      _dragStartTableY = table.positionY;
      _dragCurrentTableX = table.positionX;
      _dragCurrentTableY = table.positionY;
    });
  }

  void _updateLongPressDrag(TableModel table, LongPressMoveUpdateDetails details) {
    if (_draggingTableId != table.id) return;
    _hasMovedDuringGesture = true;

    final double scale = _transController.value.getMaxScaleOnAxis();
    final double safeScale = scale > 0.05 ? scale : 1.0;

    final double deltaX = (details.globalPosition.dx - _dragStartPointerGlobal.dx) / safeScale;
    final double deltaY = (details.globalPosition.dy - _dragStartPointerGlobal.dy) / safeScale;

    double newX = _dragStartTableX + deltaX;
    double newY = _dragStartTableY + deltaY;

    if (_snapToGrid) {
      newX = (newX / _gridSize).round() * _gridSize;
      newY = (newY / _gridSize).round() * _gridSize;
    }

    newX = newX.clamp(0.0, math.max(0.0, _canvasWidth - table.width));
    newY = newY.clamp(0.0, math.max(0.0, _canvasHeight - table.height));

    if (newX != table.positionX || newY != table.positionY) {
      _updateTable(table.copyWith(positionX: newX, positionY: newY));
    }
  }

  void _endLongPressDrag(TableModel table, LongPressEndDetails details) {
    setState(() {
      _draggingTableId = null;
    });
  }

  // ── Movable Pan Drag Handlers ────────────────────────────────
  void _handleMovablePanStart(TableModel table, DragStartDetails details) {
    if (_movableTableId != table.id) return;
    _selectFpTable(table.id);
    _hasMovedDuringGesture = false;
    setState(() {
      _draggingTableId = table.id;
      _dragStartPointerGlobal = details.globalPosition;
      _dragStartTableX = table.positionX;
      _dragStartTableY = table.positionY;
      _dragCurrentTableX = table.positionX;
      _dragCurrentTableY = table.positionY;
    });
  }

  void _handleMovablePanUpdate(TableModel table, DragUpdateDetails details) {
    if (_movableTableId != table.id || _draggingTableId != table.id) return;
    _hasMovedDuringGesture = true;

    final double scale = _transController.value.getMaxScaleOnAxis();
    final double safeScale = scale > 0.05 ? scale : 1.0;

    _dragCurrentTableX += details.delta.dx / safeScale;
    _dragCurrentTableY += details.delta.dy / safeScale;

    double newX = _dragCurrentTableX;
    double newY = _dragCurrentTableY;

    if (_snapToGrid) {
      newX = (newX / _gridSize).round() * _gridSize;
      newY = (newY / _gridSize).round() * _gridSize;
    }

    newX = newX.clamp(0.0, math.max(0.0, _canvasWidth - table.width));
    newY = newY.clamp(0.0, math.max(0.0, _canvasHeight - table.height));

    if (newX != table.positionX || newY != table.positionY) {
      _updateTable(table.copyWith(positionX: newX, positionY: newY));
    }
  }

  void _handleMovablePanEnd(TableModel table, DragEndDetails details) {
    setState(() {
      _draggingTableId = null;
    });
  }

  // ── Canvas Zoom Controls ────────────────────────────────────
  void _zoomCanvas(double factor) {
    final matrix = _transController.value.clone();
    matrix.scaleByDouble(factor, factor, 1.0, 1.0);
    _transController.value = matrix;
  }

  void _resetCanvasView() {
    _transController.value = Matrix4.identity();
  }

  // ── Smooth Table Expansion on Swipe ─────────────────────────

  /// Computes contiguous available grid blocks (20px) in the given direction until an obstacle (another table or canvas edge).
  Map<String, dynamic> computeAvailableBlocks({
    required TableModel table,
    required String direction,
  }) {
    final List<Rect> availableRects = [];
    final List<Rect> blockedRects = [];
    final otherTables = _tables.where((t) => t.id != table.id).toList();

    if (direction == 'right') {
      final double startX = table.positionX + table.width;
      final double y = table.positionY;
      final double h = table.height;

      double currentX = startX;
      while (availableRects.length < 30) {
        if (currentX + _gridSize > _canvasWidth + 0.01) {
          blockedRects.add(Rect.fromLTWH(currentX, y, _gridSize, h));
          break;
        }

        final testRect = Rect.fromLTWH(currentX, y, _gridSize, h);
        final testDeflated = testRect.deflate(0.5);

        bool collides = false;
        for (final other in otherTables) {
          final otherRect = Rect.fromLTWH(
            other.positionX,
            other.positionY,
            other.width,
            other.height,
          );
          if (testDeflated.overlaps(otherRect)) {
            collides = true;
            break;
          }
        }

        if (collides) {
          blockedRects.add(testRect);
          break;
        } else {
          availableRects.add(testRect);
          currentX += _gridSize;
        }
      }
    } else if (direction == 'down') {
      final double x = table.positionX;
      final double startY = table.positionY + table.height;
      final double w = table.width;

      double currentY = startY;
      while (availableRects.length < 30) {
        if (currentY + _gridSize > _canvasHeight + 0.01) {
          blockedRects.add(Rect.fromLTWH(x, currentY, w, _gridSize));
          break;
        }

        final testRect = Rect.fromLTWH(x, currentY, w, _gridSize);
        final testDeflated = testRect.deflate(0.5);

        bool collides = false;
        for (final other in otherTables) {
          final otherRect = Rect.fromLTWH(
            other.positionX,
            other.positionY,
            other.width,
            other.height,
          );
          if (testDeflated.overlaps(otherRect)) {
            collides = true;
            break;
          }
        }

        if (collides) {
          blockedRects.add(testRect);
          break;
        } else {
          availableRects.add(testRect);
          currentY += _gridSize;
        }
      }
    }

    return {
      'available': availableRects,
      'blocked': blockedRects,
    };
  }

  void _startExpansionSwipe(TableModel table, Offset globalPosition) {
    _selectFpTable(table.id);
    setState(() {
      _expansionTableId = table.id;
      _expansionStartGlobal = globalPosition;
      _expansionDirection = null;
      _expansionPreviewWidth = table.width;
      _expansionPreviewHeight = table.height;
      _expansionAvailableBlockCount = 0;
      _expansionRequestedBlockCount = 0;
      _expansionCanFit = false;
      _expansionAvailableBlockRects = [];
      _expansionBlockedBlockRects = [];
    });
  }

  void _updateExpansionSwipe(TableModel table, Offset globalPosition) {
    if (_expansionTableId != table.id) return;

    final double scale = _transController.value.getMaxScaleOnAxis();
    final double safeScale = scale > 0.05 ? scale : 1.0;
    final double deltaX = (globalPosition.dx - _expansionStartGlobal.dx) / safeScale;
    final double deltaY = (globalPosition.dy - _expansionStartGlobal.dy) / safeScale;

    // Detect direction once user has moved slightly (> 6px)
    String? dir = _expansionDirection;
    if (dir == null) {
      if (deltaX.abs() > 6 || deltaY.abs() > 6) {
        if (deltaX > 0 && deltaX >= deltaY) {
          dir = 'right';
        } else if (deltaY > 0 && deltaY > deltaX) {
          dir = 'down';
        }
      }
    } else {
      // Dynamic switching if dominant axis shifts significantly
      if (dir == 'right' && deltaY > deltaX + 25 && deltaY > 20) {
        dir = 'down';
      } else if (dir == 'down' && deltaX > deltaY + 25 && deltaX > 20) {
        dir = 'right';
      }
    }

    if (dir == null) {
      // Not yet a valid expansion gesture
      setState(() {
        _expansionPreviewWidth = table.width;
        _expansionPreviewHeight = table.height;
        _expansionAvailableBlockCount = 0;
        _expansionRequestedBlockCount = 0;
        _expansionCanFit = false;
        _expansionAvailableBlockRects = [];
        _expansionBlockedBlockRects = [];
      });
      return;
    }

    final blockAnalysis = computeAvailableBlocks(table: table, direction: dir);
    final List<Rect> avail = blockAnalysis['available'] as List<Rect>;
    final List<Rect> blocked = blockAnalysis['blocked'] as List<Rect>;
    final int maxAvail = avail.length;

    double previewW = table.width;
    double previewH = table.height;
    int reqBlocks = 0;
    bool canFit = false;

    if (dir == 'right') {
      final double extra = math.max(0.0, deltaX);
      reqBlocks = (extra / _gridSize).round();
      if (reqBlocks > 0) {
        final double targetW = table.width + reqBlocks * _gridSize;
        if (reqBlocks <= maxAvail) {
          previewW = targetW;
          canFit = true;
        } else {
          previewW = table.width + maxAvail * _gridSize;
          canFit = false;
        }
      } else {
        previewW = table.width;
        canFit = maxAvail > 0;
      }
      previewH = table.height;
    } else if (dir == 'down') {
      final double extra = math.max(0.0, deltaY);
      reqBlocks = (extra / _gridSize).round();
      if (reqBlocks > 0) {
        final double targetH = table.height + reqBlocks * _gridSize;
        if (reqBlocks <= maxAvail) {
          previewH = targetH;
          canFit = true;
        } else {
          previewH = table.height + maxAvail * _gridSize;
          canFit = false;
        }
      } else {
        previewH = table.height;
        canFit = maxAvail > 0;
      }
      previewW = table.width;
    }

    setState(() {
      _expansionDirection = dir;
      _expansionAvailableBlockCount = maxAvail;
      _expansionRequestedBlockCount = reqBlocks;
      _expansionCanFit = canFit;
      _expansionPreviewWidth = previewW;
      _expansionPreviewHeight = previewH;
      _expansionAvailableBlockRects = avail;
      _expansionBlockedBlockRects = blocked;
    });
  }

  void _endExpansionSwipe(TableModel table) {
    if (_expansionTableId != table.id) return;

    final dir = _expansionDirection;
    final reqBlocks = _expansionRequestedBlockCount;
    final availBlocks = _expansionAvailableBlockCount;

    // Apply expansion only if blocks are requested and at least one block can be accommodated
    if (dir != null && reqBlocks > 0 && availBlocks > 0) {
      final int blocksToApply = math.min(reqBlocks, availBlocks);
      double finalW = table.width;
      double finalH = table.height;

      if (dir == 'right') {
        finalW = table.width + blocksToApply * _gridSize;
      } else if (dir == 'down') {
        finalH = table.height + blocksToApply * _gridSize;
      }

      final String finalShape = (finalW != finalH) ? 'Rectangle' : table.shape;

      _updateTable(table.copyWith(
        width: finalW,
        height: finalH,
        shape: finalShape,
      ));

      _showToast(
        'Expanded ${table.tableName} ($dir): ${finalW.round()}×${finalH.round()}px (+$blocksToApply blocks)',
      );
    } else if (dir != null && reqBlocks > 0 && availBlocks == 0) {
      _showToast(
        'Cannot expand ${table.tableName}: required blocks are unavailable',
        isError: true,
      );
    }

    _cancelExpansionSwipe();
  }

  void _cancelExpansionSwipe() {
    setState(() {
      _expansionTableId = null;
      _expansionDirection = null;
      _expansionStartGlobal = Offset.zero;
      _expansionPreviewWidth = 0.0;
      _expansionPreviewHeight = 0.0;
      _expansionAvailableBlockCount = 0;
      _expansionRequestedBlockCount = 0;
      _expansionCanFit = false;
      _expansionAvailableBlockRects = [];
      _expansionBlockedBlockRects = [];
    });
  }

  // ── Inspector Input Handlers ────────────────────────────────
  void _handleInspectorShapeChange(String newShape) {
    final t = _selectedTable;
    if (t == null) return;

    double w = t.width;
    double h = t.height;

    if (newShape == 'Rectangle' && w == h) {
      w = 140.0;
      h = 90.0;
    } else if (newShape != 'Rectangle' && w != h) {
      final double size = math.max(w, h);
      w = size;
      h = size;
    }

    _updateTable(t.copyWith(shape: newShape, width: w, height: h));
  }

  void _handleInspectorDimensionChange() {
    final t = _selectedTable;
    if (t == null) return;

    final double? parsedW = double.tryParse(_wController.text);
    final double? parsedH = double.tryParse(_hController.text);
    final double? parsedX = double.tryParse(_xController.text);
    final double? parsedY = double.tryParse(_yController.text);

    double w = parsedW ?? t.width;
    double h = parsedH ?? t.height;
    double x = parsedX ?? t.positionX;
    double y = parsedY ?? t.positionY;

    w = w.clamp(50.0, _canvasWidth);
    h = h.clamp(50.0, _canvasHeight);
    x = x.clamp(0.0, math.max(0.0, _canvasWidth - w));
    y = y.clamp(0.0, math.max(0.0, _canvasHeight - h));

    _updateTable(t.copyWith(
      width: w,
      height: h,
      positionX: x,
      positionY: y,
    ));
  }

  // ── Save Floor Plan Layout ──────────────────────────────────
  Future<void> _saveFloorPlan() async {
    if (_currentFloorId == null) return;

    setState(() => _isSaving = true);

    try {
      final tablesPayload = _tables.map((t) => {
        'id': t.id,
        'shape': t.shape,
        'position_x': t.positionX,
        'position_y': t.positionY,
        'width': t.width,
        'height': t.height,
      }).toList();

      final res = await FloorTableService.instance.saveFloorPlanLayout(
        floorId: _currentFloorId!,
        canvasWidth: _canvasWidth,
        canvasHeight: _canvasHeight,
        tables: tablesPayload,
      );

      if (!mounted) return;

      if (res['success'] == true) {
        _showToast('Floor plan layout saved successfully.');
        // Pop back to Settings → Floor Plan Management Screen Section
        Navigator.of(context).pop(true);
      } else {
        _showToast(res['message']?.toString() ?? 'Failed to save floor plan.', isError: true);
        setState(() => _isSaving = false);
      }
    } catch (e) {
      if (mounted) {
        _showToast('Error saving floor plan: $e', isError: true);
        setState(() => _isSaving = false);
      }
    }
  }

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.inter(fontWeight: FontWeight.w600, color: Colors.white),
        ),
        backgroundColor: isError ? AppConstants.posRed : AppConstants.posGreenDark,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════
  //  BUILD UI
  // ════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      body: SafeArea(
        child: Column(
          children: [
            // ── Top Navigation / Action Bar ─────────────────────
            _buildTopAppBar(),

            // ── Top Editing Toolbar ─────────────────────────────
            _buildEditingToolbar(),

            // ── Canvas Viewport ─────────────────────────────────
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(AppConstants.posGreen),
                      ),
                    )
                  : _buildCanvasArea(),
            ),

            // ── Bottom Information Footer ───────────────────────
            _buildBottomFooter(),
          ],
        ),
      ),
    );
  }

  // ── Top Bar ─────────────────────────────────────────────────
  Widget _buildTopAppBar() {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: MediaQuery.of(context).size.width - 32),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Back button
                  InkWell(
                    onTap: () => Navigator.of(context).pop(false),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.arrow_back_rounded, size: 16, color: Color(0xFF334155)),
                          const SizedBox(width: 6),
                          Text(
                            'Back to Settings',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Title
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('📐', style: TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Text(
                        'Floor Plan Editor',
                        style: GoogleFonts.inter(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(width: 24),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Floor Selector Dropdown
                  if (_floors.isNotEmpty) ...[
                    Text(
                      'Floor:',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: _currentFloorId,
                          icon: const Icon(Icons.arrow_drop_down_rounded, color: Color(0xFF64748B)),
                          items: _floors.map((f) {
                            return DropdownMenuItem<int>(
                              value: f.id,
                              child: Text(
                                f.name,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppConstants.posTextDark,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (id) {
                            if (id != null && id != _currentFloorId) {
                              _switchFloor(id);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],

                  // Save Button
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveFloorPlan,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Icon(Icons.save_rounded, size: 16, color: Colors.white),
                    label: Text(
                      _isSaving ? 'Saving…' : 'Save Floor Plan',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.posGreen,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Top Toolbar ─────────────────────────────────────────────
  Widget _buildEditingToolbar() {
    final t = _selectedTable;
    final bool hasSelection = t != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // ── Group 1: Layout ──
            Text(
              'Layout:',
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF64748B)),
            ),
            const SizedBox(width: 8),
            _toolButton(
              label: 'Auto Arrange',
              icon: Icons.grid_view_rounded,
              tooltip: 'Auto-arrange all tables neatly in a grid',
              onTap: () {
                setState(() => _applyAutoArrange());
                _showToast('Tables auto-arranged in a neat grid.');
              },
            ),
            const SizedBox(width: 8),
            _toolButton(
              label: 'Grid Snap: ${_snapToGrid ? "ON" : "OFF"}',
              icon: _snapToGrid ? Icons.grid_on_rounded : Icons.grid_off_rounded,
              tooltip: 'Toggle snap to 20px grid',
              isActive: _snapToGrid,
              onTap: () {
                setState(() => _snapToGrid = !_snapToGrid);
              },
            ),

            _verticalDivider(),

            // ── Group 2: Zoom Viewport ──
            Text(
              'Zoom:',
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF64748B)),
            ),
            const SizedBox(width: 8),
            _toolButton(
              label: '+ Zoom',
              icon: Icons.zoom_in_rounded,
              tooltip: 'Zoom in canvas',
              onTap: () => _zoomCanvas(1.2),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: '- Zoom',
              icon: Icons.zoom_out_rounded,
              tooltip: 'Zoom out canvas',
              onTap: () => _zoomCanvas(0.8),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: 'Reset View',
              icon: Icons.fit_screen_rounded,
              tooltip: 'Reset canvas zoom to 100%',
              onTap: _resetCanvasView,
            ),

            _verticalDivider(),

            // ── Group 3: Align ──
            Text(
              'Align:',
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF64748B)),
            ),
            const SizedBox(width: 8),
            _toolButton(
              label: '⫷ Left',
              tooltip: 'Align table to left edge',
              enabled: true,
              onTap: () => hasSelection ? _alignSelected('left') : _showToast('Select a table to align.', isError: true),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: '⫸⫷ Center',
              tooltip: 'Align table horizontally center',
              enabled: true,
              onTap: () => hasSelection ? _alignSelected('center') : _showToast('Select a table to align.', isError: true),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: 'Right ⫸',
              tooltip: 'Align table to right edge',
              enabled: true,
              onTap: () => hasSelection ? _alignSelected('right') : _showToast('Select a table to align.', isError: true),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: '⤒ Top',
              tooltip: 'Align table to top edge',
              enabled: true,
              onTap: () => hasSelection ? _alignSelected('top') : _showToast('Select a table to align.', isError: true),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: '⤓ Middle',
              tooltip: 'Align table vertically middle',
              enabled: true,
              onTap: () => hasSelection ? _alignSelected('middle') : _showToast('Select a table to align.', isError: true),
            ),
            const SizedBox(width: 6),
            _toolButton(
              label: '⤓ Bottom',
              tooltip: 'Align table to bottom edge',
              enabled: true,
              onTap: () => hasSelection ? _alignSelected('bottom') : _showToast('Select a table to align.', isError: true),
            ),

            _verticalDivider(),

            // ── Group 4: Table Inspector ──
            Opacity(
              opacity: hasSelection ? 1.0 : 0.45,
              child: IgnorePointer(
                ignoring: !hasSelection,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Table: ',
                      style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF64748B)),
                    ),
                    Text(
                      t != null ? t.tableName : '—',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: hasSelection ? AppConstants.posGreenDark : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 12),

                    Text(
                      'Shape:',
                      style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: t?.shape ?? 'Square',
                          icon: const Icon(Icons.arrow_drop_down_rounded, size: 18),
                          items: const [
                            DropdownMenuItem(value: 'Square', child: Text('Square', style: TextStyle(fontSize: 12))),
                            DropdownMenuItem(value: 'Rectangle', child: Text('Rectangle', style: TextStyle(fontSize: 12))),
                            DropdownMenuItem(value: 'Circle', child: Text('Circle', style: TextStyle(fontSize: 12))),
                          ],
                          onChanged: (val) {
                            if (val != null) _handleInspectorShapeChange(val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    _dimensionInput(label: 'W:', controller: _wController, tooltip: 'Width (px)'),
                    const SizedBox(width: 8),
                    _dimensionInput(label: 'H:', controller: _hController, tooltip: 'Height (px)'),
                    const SizedBox(width: 8),
                    _dimensionInput(label: 'X:', controller: _xController, tooltip: 'Position X (px)'),
                    const SizedBox(width: 8),
                    _dimensionInput(label: 'Y:', controller: _yController, tooltip: 'Position Y (px)'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _verticalDivider() {
    return Container(
      height: 24,
      width: 1,
      color: const Color(0xFFCBD5E1),
      margin: const EdgeInsets.symmetric(horizontal: 14),
    );
  }

  Widget _toolButton({
    required String label,
    IconData? icon,
    required String tooltip,
    required VoidCallback onTap,
    bool enabled = true,
    bool isActive = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isActive ? const Color(0xFFDCFCE7) : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isActive ? AppConstants.posGreen : const Color(0xFFCBD5E1),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 14,
                    color: !enabled
                        ? const Color(0xFF94A3B8)
                        : (isActive ? AppConstants.posGreenDark : const Color(0xFF334155)),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: !enabled
                        ? const Color(0xFF94A3B8)
                        : (isActive ? AppConstants.posGreenDark : const Color(0xFF334155)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dimensionInput({
    required String label,
    required TextEditingController controller,
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 56,
            height: 32,
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: GoogleFonts.robotoMono(fontSize: 12, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
                ),
              ),
              onChanged: (_) => _handleInspectorDimensionChange(),
              onSubmitted: (_) => _handleInspectorDimensionChange(),
            ),
          ),
        ],
      ),
    );
  }

  // ── Canvas Area ─────────────────────────────────────────────
  Widget _buildCanvasArea() {
    return Container(
      color: const Color(0xFFE2E8F0),
      child: InteractiveViewer(
        transformationController: _transController,
        boundaryMargin: const EdgeInsets.all(300),
        minScale: 0.35,
        maxScale: 2.5,
        constrained: false,
        panEnabled: _draggingTableId == null && _movableTableId == null && _expansionTableId == null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _selectFpTable(null);
            setState(() => _movableTableId = null);
          },
          child: Container(
            width: _canvasWidth,
            height: _canvasHeight,
            margin: const EdgeInsets.all(40),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF94A3B8), width: 1.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1F000000),
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Stack(
              children: [
                // 20px Grid background painter
                Positioned.fill(
                  child: CustomPaint(
                    painter: _FloorPlanEditorGridPainter(gridSize: _gridSize),
                  ),
                ),

                // Available & Blocked Grid Blocks Preview (rendered behind/around tables)
                if (_expansionTableId != null && _expansionDirection != null)
                  _buildExpansionBlocksOverlay(),

                // Empty state guidance
                if (_tables.isEmpty)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.table_restaurant_outlined, size: 48, color: Color(0xFF94A3B8)),
                        const SizedBox(height: 12),
                        Text(
                          'No tables found on ${_currentFloor?.name ?? "this floor"}',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Create tables in Settings → Floor & Table Management.',
                          style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),

                // Table items rendered dynamically
                for (final table in _tables)
                  _buildCanvasTableItem(table),

                // Expansion Footprint Preview Box with Live Badge (rendered on top of tables)
                if (_expansionTableId != null && _expansionDirection != null)
                  _buildExpansionFootprintOverlay(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Renders available and blocked grid blocks behind the expanding table
  Widget _buildExpansionBlocksOverlay() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            // Available blocks (soft green tint with border)
            for (final rect in _expansionAvailableBlockRects)
              Positioned(
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0x3310B981), // 20% emerald
                    border: Border.all(color: const Color(0x9910B981), width: 1.2),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Center(
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),

            // Blocked obstacle blocks (soft red tint with border)
            for (final rect in _expansionBlockedBlockRects)
              Positioned(
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0x33EF4444), // 20% red
                    border: Border.all(color: const Color(0x99EF4444), width: 1.2),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const Center(
                    child: Icon(Icons.block_rounded, size: 13, color: Color(0xFFEF4444)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Renders dynamic live expansion bounding box and floating badge over the table
  Widget _buildExpansionFootprintOverlay() {
    final table = _tables.where((t) => t.id == _expansionTableId).firstOrNull;
    if (table == null || _expansionDirection == null) return const SizedBox.shrink();

    final bool isRight = _expansionDirection == 'right';
    final bool canFit = _expansionCanFit;
    final int req = _expansionRequestedBlockCount;
    final int avail = _expansionAvailableBlockCount;

    String badgeText;
    if (req == 0) {
      badgeText = 'Swipe ${isRight ? "right" : "down"} to expand (20px blocks)';
    } else if (canFit) {
      final double deltaPx = isRight
          ? (_expansionPreviewWidth - table.width)
          : (_expansionPreviewHeight - table.height);
      badgeText = '+$req Block${req > 1 ? "s" : ""} (${deltaPx.round()}px) • ${_expansionPreviewWidth.round()}×${_expansionPreviewHeight.round()}px';
    } else {
      badgeText = avail > 0
          ? 'Fits $avail of $req blocks • ${_expansionPreviewWidth.round()}×${_expansionPreviewHeight.round()}px'
          : 'Blocked • 0 blocks available';
    }

    return Positioned(
      left: table.positionX,
      top: table.positionY,
      width: _expansionPreviewWidth,
      height: _expansionPreviewHeight,
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Expansion footprint bounding box
            Container(
              decoration: BoxDecoration(
                color: canFit ? const Color(0x1810B981) : const Color(0x18EF4444),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: canFit ? AppConstants.posGreen : const Color(0xFFEF4444),
                  width: 2.2,
                ),
              ),
            ),

            // Live Floating Badge
            Positioned(
              right: isRight ? 6 : null,
              bottom: 6,
              left: isRight ? null : 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                decoration: BoxDecoration(
                  color: canFit ? const Color(0xFF065F46) : const Color(0xFF991B1B),
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      canFit ? Icons.open_in_full_rounded : Icons.warning_amber_rounded,
                      size: 11,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      badgeText,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvasTableItem(TableModel table) {
    final bool isSelected = _selectedTableId == table.id;
    final bool isMovable = _movableTableId == table.id;
    final bool isDragging = _draggingTableId == table.id;
    final bool isExpanded = _expandedTableIds.contains(table.id);
    final bool isCircle = table.shape.toLowerCase() == 'circle';

    // Status pill text and colors
    final bool isOccupied = table.hasActiveOrder;
    final bool isReserved = table.status == 'Reserved' && !isOccupied;
    final String statusLabel = isOccupied ? 'Occupied' : (isReserved ? 'Reserved' : 'Available');

    final Color statusBg = isOccupied
        ? const Color(0xFFFFEDD5)
        : (isReserved ? const Color(0xFFF1F5F9) : const Color(0xFFDCFCE7));

    final Color statusColor = isOccupied
        ? const Color(0xFFC2410C)
        : (isReserved ? const Color(0xFF475569) : const Color(0xFF15803D));

    // When expanded, the card smoothly enlarges to show details and controls
    final double cardWidth = isExpanded ? math.max(table.width, 170.0) : table.width;
    final double cardHeight = isExpanded ? math.max(table.height, 145.0) : table.height;

    double swipeStartX = 0;
    double swipeStartY = 0;

    return AnimatedPositioned(
      duration: isDragging ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeInOutCubic,
      left: table.positionX,
      top: table.positionY,
      width: cardWidth,
      height: cardHeight,
      child: Listener(
        onPointerDown: (e) {
          swipeStartX = e.position.dx;
          swipeStartY = e.position.dy;
        },
        onPointerUp: (e) {
          final dx = e.position.dx - swipeStartX;
          final dy = e.position.dy - swipeStartY;
          // Only process as swipe if user wasn't dragging or moving the table or expanding dimensions
          if (_draggingTableId == null && _expansionTableId == null && !_hasMovedDuringGesture) {
            if (dx > 40 || dy > 40) {
              // Swipe right or down -> Expand table smoothly
              _expandTable(table.id);
            } else if (dx < -40 || dy < -40) {
              // Swipe left or up -> Collapse table smoothly
              _collapseTable(table.id);
            }
          }
          _hasMovedDuringGesture = false;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _selectFpTable(table.id),
          // Long-press activates movable state and initiates smooth drag
          onLongPressStart: (details) => _startLongPressDrag(table, details),
          onLongPressMoveUpdate: (details) => _updateLongPressDrag(table, details),
          onLongPressEnd: (details) => _endLongPressDrag(table, details),
          // If already movable, normal drag also repositions the table
          onPanStart: isMovable ? (details) => _handleMovablePanStart(table, details) : null,
          onPanUpdate: isMovable ? (details) => _handleMovablePanUpdate(table, details) : null,
          onPanEnd: isMovable ? (details) => _handleMovablePanEnd(table, details) : null,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Table Card Body with smooth animated properties
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOutCubic,
                width: cardWidth,
                height: cardHeight,
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: isExpanded ? 8 : 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: (isCircle && !isExpanded) ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: (isCircle && !isExpanded) ? null : BorderRadius.circular(12),
                  border: Border.all(
                    color: isMovable
                        ? const Color(0xFFF59E0B) // Amber for movable state
                        : (isSelected ? AppConstants.posGreen : const Color(0xFFE2E8F0)),
                    width: (isMovable || isSelected) ? 2.5 : 1.5,
                  ),
                  boxShadow: [
                    if (isDragging) ...[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 18,
                        spreadRadius: 3,
                        offset: const Offset(0, 8),
                      ),
                    ] else if (isMovable) ...[
                      BoxShadow(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        blurRadius: 12,
                        spreadRadius: 2,
                      ),
                    ] else if (isSelected) ...[
                      BoxShadow(
                        color: AppConstants.posGreen.withValues(alpha: 0.3),
                        blurRadius: 10,
                        spreadRadius: 2,
                      ),
                    ] else ...[
                      const BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ],
                ),
                child: Center(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                        // Header row: Table Name & Green Arrow button
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (isMovable) ...[
                              const Icon(Icons.pan_tool_rounded, size: 12, color: Color(0xFFF59E0B)),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                table.tableName,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1E293B),
                                  height: 1.15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            // Green Arrow Expand/Collapse Button & Touch Area
                            Listener(
                              onPointerDown: (e) => _startExpansionSwipe(table, e.position),
                              onPointerMove: (e) => _updateExpansionSwipe(table, e.position),
                              onPointerUp: (e) => _endExpansionSwipe(table),
                              onPointerCancel: (e) => _cancelExpansionSwipe(),
                              child: GestureDetector(
                                key: Key('green_expand_btn_${table.id}'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _toggleTableExpand(table.id),
                                child: Tooltip(
                                  message: isExpanded ? 'Collapse table' : 'Expand table',
                                  child: Container(
                                    padding: const EdgeInsets.all(2.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDCFCE7),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: AppConstants.posGreen, width: 1.2),
                                    ),
                                    child: AnimatedRotation(
                                      turns: isExpanded ? 0.5 : 0.0,
                                      duration: const Duration(milliseconds: 250),
                                      curve: Curves.easeInOut,
                                      child: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 14,
                                        color: AppConstants.posGreenDark,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        // Status pill / Movable indicator
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: isMovable ? const Color(0xFFFEF3C7) : statusBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            isMovable ? '✋ Movable' : statusLabel,
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: isMovable ? const Color(0xFFB45309) : statusColor,
                            ),
                          ),
                        ),

                        // Expanded section: Smooth animated appearance without layout jumps
                        if (isExpanded) ...[
                          const SizedBox(height: 6),
                          const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          const SizedBox(height: 4),
                          Text(
                            '${table.shape} • ${table.width.round()}×${table.height.round()}px',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Quick actions row
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _tableMiniAction(
                                  icon: Icons.category_rounded,
                                  tooltip: 'Next shape',
                                  onTap: () => _cycleTableShape(table),
                                ),
                                const SizedBox(width: 5),
                                _tableMiniAction(
                                  icon: Icons.remove_rounded,
                                  tooltip: 'Smaller (-20px)',
                                  onTap: () => _nudgeTableSize(table, -20),
                                ),
                                const SizedBox(width: 5),
                                _tableMiniAction(
                                  icon: Icons.add_rounded,
                                  tooltip: 'Larger (+20px)',
                                  onTap: () => _nudgeTableSize(table, 20),
                                ),
                                const SizedBox(width: 5),
                                _tableMiniAction(
                                  icon: isMovable ? Icons.lock_outline_rounded : Icons.pan_tool_rounded,
                                  tooltip: isMovable ? 'Lock Position' : 'Make Movable',
                                  isActive: isMovable,
                                  onTap: () => _toggleTableMovable(table.id),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // Resize / Expansion Handle (active when selected)
              if (isSelected)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Listener(
                    onPointerDown: (e) => _startExpansionSwipe(table, e.position),
                    onPointerMove: (e) => _updateExpansionSwipe(table, e.position),
                    onPointerUp: (e) => _endExpansionSwipe(table),
                    onPointerCancel: (e) => _cancelExpansionSwipe(),
                    child: GestureDetector(
                      key: Key('green_resize_handle_${table.id}'),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: const BoxDecoration(
                          color: AppConstants.posGreen,
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(6),
                            bottomRight: Radius.circular(8),
                          ),
                        ),
                        child: const Icon(
                          Icons.south_east_rounded,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tableMiniAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool isActive = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive ? const Color(0xFFF59E0B) : const Color(0xFFCBD5E1),
              width: 1,
            ),
          ),
          child: Icon(
            icon,
            size: 12,
            color: isActive ? const Color(0xFFB45309) : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  // ── Bottom Information Footer ───────────────────────────────
  Widget _buildBottomFooter() {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          const Icon(Icons.lightbulb_outline_rounded, size: 15, color: Color(0xFF64748B)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Click a table to select · Long-press to move · Click green arrow or swipe table to expand/collapse · Drag bottom-right handle to resize',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w500, color: const Color(0xFF64748B)),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${_tables.length} table${_tables.length == 1 ? "" : "s"}',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF334155),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lightweight grid background painter rendering a clean 20px grid
/// exactly matching the Admin Panel Floor Plan Editor canvas.
class _FloorPlanEditorGridPainter extends CustomPainter {
  final double gridSize;

  const _FloorPlanEditorGridPainter({this.gridSize = 20.0});

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = const Color(0xFFF1F5F9)
      ..strokeWidth = 1.0;

    for (double x = 0; x <= size.width; x += gridSize) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }

    for (double y = 0; y <= size.height; y += gridSize) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _FloorPlanEditorGridPainter oldDelegate) =>
      oldDelegate.gridSize != gridSize;
}
