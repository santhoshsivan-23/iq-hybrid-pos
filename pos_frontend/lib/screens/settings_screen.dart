import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import '../services/auth_service.dart';
import '../services/floor_table_service.dart';
import '../services/settings_service.dart';
import '../services/sync/local_sync_server.dart';
import '../services/sync/peer_sync_service.dart';
import '../services/table_qr_pdf_service.dart';

// ══════════════════════════════════════════════════════
//  SETTINGS & POS CONFIGURATION
//  Every card owns its own state: it loads only its own
//  data, saves only its own data, and reports its own
//  result — nothing here triggers a page-wide reload.
// ══════════════════════════════════════════════════════

/// Inline success/error message shown in a card's footer.
class _CardFeedback {
  final String message;
  final bool isError;
  const _CardFeedback(this.message, {this.isError = false});
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // ── Card 0: Sync Settings ────────────────────────────────
  bool _isSyncingSettings = false;
  DateTime? _lastSyncedSettingsAt;
  double? _syncedTax;
  int? _syncedFloorCount;
  _CardFeedback? _syncSettingsFeedback;

  // ── Card 1: Product, ODS & KDS grid layout ─────────────────
  bool _isLoadingGrid = true;
  bool _isSavingGrid = false;
  int _savedGridColumns = 4;
  int _draftGridColumns = 4;
  bool _savedShowProductImages = true;
  bool _draftShowProductImages = true;
  int _savedOdsGridColumns = 4;
  int _draftOdsGridColumns = 4;
  int _savedKdsGridColumns = 1;
  int _draftKdsGridColumns = 1;
  String _savedKdsOrientation = 'Vertical';
  String _draftKdsOrientation = 'Vertical';
  _CardFeedback? _gridFeedback;

  // ── Card 2: Floor & table management ────────────────────
  bool _isLoadingFloors = true;
  List<FloorModel> _floors = [];
  FloorModel? _selectedFloor;
  bool _isLoadingTables = false;
  List<TableModel> _tables = [];
  _CardFeedback? _floorFeedback;

  // ── Card 3: Tax percentage ──────────────────────────────
  bool _isLoadingTax = true;
  bool _isSavingTax = false;
  double _savedTaxPercentage = 5.0;
  final TextEditingController _taxCtrl = TextEditingController();
  _CardFeedback? _taxFeedback;

  // ── Card 4: Smart Ordering & Customer Settings ──────────
  bool _isLoadingSmartOrdering = true;
  bool _isSavingSmartOrdering = false;
  bool _savedRegisterWithPassword = false;
  bool _draftRegisterWithPassword = false;
  String _savedSmartOrderingUrl = 'http://localhost:5173';
  final TextEditingController _smartOrderingUrlCtrl = TextEditingController();
  _CardFeedback? _smartOrderingFeedback;

  @override
  void initState() {
    super.initState();
    // Five independent fetches — a card never waits on, or refetches for,
    // another card's data.
    _loadSyncSettingsStatus();
    _loadGridSettings();
    _loadFloors();
    _loadTaxSettings();
    _loadSmartOrderingSettings();
  }

  @override
  void dispose() {
    _taxCtrl.dispose();
    _smartOrderingUrlCtrl.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════
  //  CARD 0 — SYNC SETTINGS
  // ══════════════════════════════════════════════════

  /// Reads the last-sync metadata from SharedPreferences so the card can
  /// show "Last synced: ..." without making a network request.
  Future<void> _loadSyncSettingsStatus() async {
    final lastAt = await SettingsService.instance.getLastSyncedSettingsAt();
    final tax = await SettingsService.instance.getLocalTax();
    final floors = await SettingsService.instance.getLocalFloors();
    if (!mounted) return;
    setState(() {
      _lastSyncedSettingsAt = lastAt;
      _syncedTax = lastAt != null ? tax : null;
      _syncedFloorCount = lastAt != null ? floors.length : null;
    });
  }

  Future<void> _syncSettingsNow() async {
    setState(() {
      _isSyncingSettings = true;
      _syncSettingsFeedback = null;
    });

    final res = await SettingsService.instance.syncSettings();
    if (!mounted) return;

    setState(() {
      _isSyncingSettings = false;
      if (res['success'] == true) {
        _lastSyncedSettingsAt = DateTime.now();
        _syncedTax = res['tax'] as double?;
        _syncedFloorCount = res['floorCount'] as int?;
        _syncSettingsFeedback = const _CardFeedback(
          'Settings synced successfully.',
        );
        // Refresh the Tax card and Floors card displayed values to match synced data.
        _loadTaxSettings();
        _loadFloors();
      } else {
        _syncSettingsFeedback = _CardFeedback(
          res['message']?.toString() ?? 'Sync failed. Please try again.',
          isError: true,
        );
      }
    });
  }

  // ══════════════════════════════════════════════════
  //  CARD 1 — PRODUCT & ODS GRID LAYOUT
  // ══════════════════════════════════════════════════

  Future<void> _loadGridSettings() async {
    setState(() => _isLoadingGrid = true);
    final cols = await SettingsService.instance.getProductGridColumns();
    final showImages = await SettingsService.instance.getShowProductImages();
    final odsCols = await SettingsService.instance.getOdsCardGridColumns();
    final kdsCols = await SettingsService.instance.getKdsCardGridColumns();
    final kdsOri = await SettingsService.instance.getKdsOrientation();
    if (!mounted) return;
    setState(() {
      _savedGridColumns = cols;
      _draftGridColumns = cols;
      _savedShowProductImages = showImages;
      _draftShowProductImages = showImages;
      _savedOdsGridColumns = odsCols;
      _draftOdsGridColumns = odsCols;
      _savedKdsGridColumns = kdsCols;
      _draftKdsGridColumns = kdsCols;
      _savedKdsOrientation = kdsOri;
      _draftKdsOrientation = kdsOri;
      _isLoadingGrid = false;
    });
  }

  bool get _isGridDirty =>
      _draftGridColumns != _savedGridColumns ||
      _draftShowProductImages != _savedShowProductImages ||
      _draftOdsGridColumns != _savedOdsGridColumns ||
      _draftKdsGridColumns != _savedKdsGridColumns ||
      _draftKdsOrientation != _savedKdsOrientation;

  Future<void> _saveGridSettings() async {
    setState(() {
      _isSavingGrid = true;
      _gridFeedback = null;
    });

    final okCols = await SettingsService.instance.setProductGridColumns(_draftGridColumns);
    final okImages = await SettingsService.instance.setShowProductImages(_draftShowProductImages);
    final okOdsCols = await SettingsService.instance.setOdsCardGridColumns(_draftOdsGridColumns);
    final okKdsCols = await SettingsService.instance.setKdsCardGridColumns(_draftKdsGridColumns);
    final okKdsOri = await SettingsService.instance.setKdsOrientation(_draftKdsOrientation);
    if (!mounted) return;

    setState(() {
      _isSavingGrid = false;
      if (okCols && okImages && okOdsCols && okKdsCols && okKdsOri) {
        _savedGridColumns = _draftGridColumns;
        _savedShowProductImages = _draftShowProductImages;
        _savedOdsGridColumns = _draftOdsGridColumns;
        _savedKdsGridColumns = _draftKdsGridColumns;
        _savedKdsOrientation = _draftKdsOrientation;
        _gridFeedback = _CardFeedback(
          'Grid settings saved — $_draftGridColumns products/row, images ${_draftShowProductImages ? "enabled" : "hidden"}, ODS $_draftOdsGridColumns/row, KDS $_draftKdsGridColumns/row ($_draftKdsOrientation) (saved to SQLite).',
        );
      } else {
        _gridFeedback = const _CardFeedback(
          'Could not save grid settings. Please try again.',
          isError: true,
        );
      }
    });
  }

  // ══════════════════════════════════════════════════
  //  CARD 2 — FLOOR & TABLE MANAGEMENT
  // ══════════════════════════════════════════════════

  Future<void> _loadFloors() async {
    setState(() => _isLoadingFloors = true);
    final res = await FloorTableService.instance.getFloors();
    if (!mounted) return;

    final loaded = res['success'] == true ? res['floors'] as List<FloorModel> : <FloorModel>[];

    // Keep the current floor selected across a refresh when it still exists.
    FloorModel? nextSelection;
    if (loaded.isNotEmpty) {
      nextSelection = loaded.firstWhere(
        (f) => f.id == _selectedFloor?.id,
        orElse: () => loaded.first,
      );
    }

    setState(() {
      _floors = loaded;
      _selectedFloor = nextSelection;
      _isLoadingFloors = false;
      if (res['success'] != true) {
        _floorFeedback = const _CardFeedback('Could not load floors.', isError: true);
      }
    });

    if (nextSelection != null) {
      _loadTablesForFloor(nextSelection.id);
    } else {
      setState(() => _tables = []);
    }
  }

  Future<void> _loadTablesForFloor(int floorId) async {
    setState(() => _isLoadingTables = true);
    final res = await FloorTableService.instance.getTables(floorId: floorId);
    if (!mounted) return;

    setState(() {
      _isLoadingTables = false;
      if (res['success'] == true) {
        _tables = res['tables'] as List<TableModel>;
      } else {
        _floorFeedback = const _CardFeedback('Could not load tables.', isError: true);
      }
    });
  }

  void _setFloorFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() => _floorFeedback = _CardFeedback(message, isError: isError));
  }

  // ── Floor dialogs ──

  void _openAddFloorDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.domain_add_rounded, color: AppConstants.posGreen, size: 22),
            const SizedBox(width: 10),
            Text(
              'Create New Floor',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: AppConstants.posTextDark,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter floor name (e.g. Ground Floor, VIP Area, Outdoor):',
              style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: ctrl,
              autofocus: true,
              style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'Floor name',
                hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
                filled: true,
                fillColor: const Color(0xFFF9FAFB),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx);

              final res = await FloorTableService.instance.addFloor(name);
              if (res['success'] == true) {
                _setFloorFeedback('Floor "$name" created successfully.');
                _loadFloors();
              } else {
                _setFloorFeedback(res['message'] ?? 'Failed to create floor', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posGreen),
            child: Text('Create Floor', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _openEditFloorDialog(FloorModel floor) {
    final ctrl = TextEditingController(text: floor.name);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Edit Floor Name',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: AppConstants.posTextDark,
          ),
        ),
        content: TextFormField(
          controller: ctrl,
          style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: 'Floor name',
            hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
            filled: true,
            fillColor: const Color(0xFFF9FAFB),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.posBorderMedium),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.posBorderMedium),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx);

              final res = await FloorTableService.instance.updateFloor(floor.id, name);
              if (res['success'] == true) {
                _setFloorFeedback('Floor updated successfully.');
                _loadFloors();
              } else {
                _setFloorFeedback(res['message'] ?? 'Failed to update floor', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posGreen),
            child: Text('Save Changes', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteFloor(FloorModel floor) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Floor',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: AppConstants.posTextDark,
          ),
        ),
        content: Text(
          'Are you sure you want to delete floor "${floor.name}"? All tables under this floor will also be deleted.',
          style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final res = await FloorTableService.instance.deleteFloor(floor.id);
              if (res['success'] == true) {
                _setFloorFeedback('Floor deleted successfully.');
                if (_selectedFloor?.id == floor.id) {
                  setState(() => _selectedFloor = null);
                }
                _loadFloors();
              } else {
                _setFloorFeedback(res['message'] ?? 'Failed to delete floor', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posRed),
            child: Text('Delete', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ── Table dialogs ──

  void _openAddTableDialog() {
    if (_selectedFloor == null) return;
    final ctrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.table_restaurant_rounded, color: AppConstants.posGreen, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Add Table to ${_selectedFloor!.name}',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: AppConstants.posTextDark,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter Table Name / Number (e.g. Table 5, VIP 2):',
              style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: ctrl,
              autofocus: true,
              style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'e.g. Table 5',
                hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
                filled: true,
                fillColor: const Color(0xFFF9FAFB),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              final tableName = ctrl.text.trim();
              if (tableName.isEmpty) return;
              Navigator.pop(ctx);

              final res = await FloorTableService.instance.addTable(
                floorId: _selectedFloor!.id,
                tableName: tableName,
              );
              if (res['success'] == true) {
                _setFloorFeedback('Table "$tableName" added successfully.');
                if (_selectedFloor != null) _loadTablesForFloor(_selectedFloor!.id);
              } else {
                _setFloorFeedback(res['message'] ?? 'Failed to add table', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posGreen),
            child: Text('Add Table', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _openEditTableDialog(TableModel table) {
    final ctrl = TextEditingController(text: table.tableName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Edit Table Details',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: AppConstants.posTextDark,
          ),
        ),
        content: TextFormField(
          controller: ctrl,
          style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: 'Table name',
            hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
            filled: true,
            fillColor: const Color(0xFFF9FAFB),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.posBorderMedium),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.posBorderMedium),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx);

              final res = await FloorTableService.instance.updateTable(
                id: table.id,
                tableName: name,
              );
              if (res['success'] == true) {
                _setFloorFeedback('Table details updated successfully.');
                if (_selectedFloor != null) _loadTablesForFloor(_selectedFloor!.id);
              } else {
                _setFloorFeedback(res['message'] ?? 'Failed to update table', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posGreen),
            child: Text('Save Changes', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteTable(TableModel table) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Table',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: AppConstants.posTextDark,
          ),
        ),
        content: Text(
          'Are you sure you want to delete table "${table.tableName}"?',
          style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final res = await FloorTableService.instance.deleteTable(table.id);
              if (res['success'] == true) {
                _setFloorFeedback('Table deleted successfully.');
                if (_selectedFloor != null) _loadTablesForFloor(_selectedFloor!.id);
              } else {
                _setFloorFeedback(res['message'] ?? 'Failed to delete table', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posRed),
            child: Text('Delete', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Future<void> _openTableQRDialog(TableModel table) async {
    showDialog(
      context: context,
      builder: (ctx) => FutureBuilder<Map<String, dynamic>?>(
        future: SettingsService.instance.getTableQR(table.id),
        builder: (context, snapshot) {
          final data = snapshot.data;
          final qrUrl = data?['qr_url'] ?? '${AppConstants.baseUrl}/?tableId=${table.id}';
          final qrDataUrl = data?['qr_data_url'] as String?;

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.qr_code_2_rounded, color: AppConstants.posGreen, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${table.tableName} — Smart Ordering QR',
                        style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                      ),
                      Text(
                        'Floor: ${_selectedFloor?.name ?? "Floor"} · Unique ID: #${table.id}',
                        style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextMedium),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: snapshot.connectionState == ConnectionState.waiting
                      ? const SizedBox(
                          width: 180,
                          height: 180,
                          child: Center(child: CircularProgressIndicator(color: AppConstants.posGreen)),
                        )
                      : qrDataUrl != null && qrDataUrl.contains(',')
                          ? Image.memory(
                              base64Decode(qrDataUrl.split(',').last),
                              width: 180,
                              height: 180,
                              fit: BoxFit.contain,
                            )
                          : Container(
                              width: 180,
                              height: 180,
                              color: const Color(0xFFF3F4F6),
                              child: const Center(child: Icon(Icons.qr_code_rounded, size: 90, color: AppConstants.posGreenDark)),
                            ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          qrUrl,
                          style: GoogleFonts.robotoMono(fontSize: 11, color: AppConstants.posTextMedium),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 16, color: AppConstants.posGreen),
                        tooltip: 'Copy Table Link',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: qrUrl));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Table link copied successfully'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Close', style: GoogleFonts.inter(color: AppConstants.posTextMedium, fontWeight: FontWeight.w600)),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  final res = await TableQrPdfService.instance.exportToFile(
                    tables: [table],
                    baseUrl: qrUrl.split('?').first,
                  );
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(res.success
                            ? 'Table QR PDF exported to: ${res.path}'
                            : (res.error ?? 'Export failed')),
                        backgroundColor: res.success ? AppConstants.posGreenDark : AppConstants.posRed,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16, color: Colors.white),
                label: Text('Export Table', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportTablesQrPdf() async {
    if (_tables.isEmpty) {
      _setFloorFeedback('No tables available to export.', isError: true);
      return;
    }

    final res = await TableQrPdfService.instance.exportToFile(
      tables: _tables,
    );

    if (res.success) {
      _setFloorFeedback('Exported ${res.tablesCount} Table QR Codes to: ${res.path}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Table QR Code PDF saved inside Downloads/IQ POS/Table QR Codes/'),
            backgroundColor: AppConstants.posGreenDark,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } else {
      _setFloorFeedback(res.error ?? 'Export failed', isError: true);
    }
  }

  // ══════════════════════════════════════════════════
  //  CARD 3 — TAX PERCENTAGE
  // ══════════════════════════════════════════════════

  Future<void> _loadTaxSettings() async {
    setState(() => _isLoadingTax = true);
    final tax = await SettingsService.instance.getTaxPercentage();
    if (!mounted) return;
    setState(() {
      _savedTaxPercentage = tax;
      _taxCtrl.text = tax.toStringAsFixed(1);
      _isLoadingTax = false;
    });
  }

  double? get _draftTax => double.tryParse(_taxCtrl.text.trim());

  bool get _isTaxDirty {
    final draft = _draftTax;
    if (draft == null) return false;
    return (draft - _savedTaxPercentage).abs() > 0.001;
  }

  Future<void> _saveTaxSettings() async {
    final draft = _draftTax;
    if (draft == null || draft < 0 || draft > 100) {
      setState(() => _taxFeedback = const _CardFeedback(
            'Enter a tax percentage between 0 and 100.',
            isError: true,
          ));
      return;
    }

    setState(() {
      _isSavingTax = true;
      _taxFeedback = null;
    });

    final res = await SettingsService.instance.saveTaxPercentage(draft);
    if (!mounted) return;

    setState(() {
      _isSavingTax = false;
      if (res['success'] == true) {
        _savedTaxPercentage = draft;
        _taxCtrl.text = draft.toStringAsFixed(1);
        _taxFeedback = _CardFeedback('Tax rate saved — ${draft.toStringAsFixed(1)}%.');
      } else {
        _taxFeedback = _CardFeedback(
          res['message'] as String? ?? 'Failed to update tax rate.',
          isError: true,
        );
      }
    });
  }

  // ══════════════════════════════════════════════════
  //  CARD 4 — SMART ORDERING & CUSTOMER SETTINGS
  // ══════════════════════════════════════════════════

  Future<void> _loadSmartOrderingSettings() async {
    setState(() => _isLoadingSmartOrdering = true);
    try {
      // Single round-trip: both values come from the same /api/settings
      // response. Calling them separately meant two sequential 10-second
      // timeouts — up to 20 s of spinner before Card 4 would ever appear.
      final result = await SettingsService.instance.getSmartOrderingSettings();
      if (!mounted) return;
      setState(() {
        _savedRegisterWithPassword = result.registerWithPassword;
        _draftRegisterWithPassword = result.registerWithPassword;
        _savedSmartOrderingUrl = result.smartOrderingUrl;
        _smartOrderingUrlCtrl.text = result.smartOrderingUrl;
        _isLoadingSmartOrdering = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingSmartOrdering = false;
        _smartOrderingFeedback = const _CardFeedback(
          'Could not load Smart Ordering settings.',
          isError: true,
        );
      });
    }
  }


  bool get _isSmartOrderingDirty {
    return _draftRegisterWithPassword != _savedRegisterWithPassword ||
        _smartOrderingUrlCtrl.text.trim() != _savedSmartOrderingUrl;
  }

  Future<void> _saveSmartOrderingSettings() async {
    setState(() {
      _isSavingSmartOrdering = true;
      _smartOrderingFeedback = null;
    });

    final okPass = await SettingsService.instance.setRegisterWithPassword(_draftRegisterWithPassword);
    final okUrl = await SettingsService.instance.setSmartOrderingBaseUrl(_smartOrderingUrlCtrl.text.trim());

    if (!mounted) return;
    setState(() {
      _isSavingSmartOrdering = false;
      if (okPass && okUrl) {
        _savedRegisterWithPassword = _draftRegisterWithPassword;
        _savedSmartOrderingUrl = _smartOrderingUrlCtrl.text.trim();
        _smartOrderingFeedback = const _CardFeedback('Smart Ordering settings saved successfully.');
      } else {
        _smartOrderingFeedback = const _CardFeedback('Could not save Smart Ordering settings.', isError: true);
      }
    });
  }

  // ══════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppConstants.posBackground,
      child: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSyncSettingsCard(),
                  const SizedBox(height: 24),
                  _buildProductGridSettingsCard(),
                  const SizedBox(height: 24),
                  _buildFloorAndTableManagementCard(),
                  const SizedBox(height: 24),
                  _buildSmartOrderingCard(),
                  const SizedBox(height: 24),
                  _buildTaxSettingsCard(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── HEADER ──
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFF0F0F0))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Settings & POS Configuration',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Each section below saves on its own — changing one never touches the others.',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: AppConstants.posTextMedium,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              _loadGridSettings();
              _loadFloors();
              _loadTaxSettings();
              _loadSmartOrderingSettings();
            },
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF6B7280)),
            tooltip: 'Reload all sections',
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════
  //  SHARED CARD CHROME
  // ══════════════════════════════════════════════════

  Widget _configCard({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? headerAction,
    required Widget child,
    Widget? footer,
  }) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppConstants.posGreen, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                    ),
                  ],
                ),
              ),
              if (headerAction != null) ...[const SizedBox(width: 12), headerAction],
            ],
          ),
          const SizedBox(height: 20),
          child,
          if (footer != null) ...[
            const SizedBox(height: 20),
            const Divider(height: 1, color: Color(0xFFF0F0F0)),
            const SizedBox(height: 16),
            footer,
          ],
        ],
      ),
    );
  }

  /// Footer with this card's own Save button and result message.
  Widget _cardFooter({
    required bool isDirty,
    required bool isSaving,
    required VoidCallback onSave,
    required _CardFeedback? feedback,
    String label = 'Save Changes',
  }) {
    return Row(
      children: [
        Expanded(
          child: feedback == null
              ? Text(
                  isDirty ? 'You have unsaved changes.' : 'All changes saved.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: isDirty ? AppConstants.posOrange : AppConstants.posTextLight,
                  ),
                )
              : _feedbackMessage(feedback),
        ),
        const SizedBox(width: 16),
        ElevatedButton(
          onPressed: (!isDirty || isSaving) ? null : onSave,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.posGreen,
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFFE5E7EB),
            disabledForegroundColor: AppConstants.posTextLight,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(label, style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }

  Widget _feedbackMessage(_CardFeedback feedback) {
    final color = feedback.isError ? AppConstants.posRed : AppConstants.posGreenDark;
    return Row(
      children: [
        Icon(
          feedback.isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            feedback.message,
            style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }

  Widget _cardLoader() {
    return const SizedBox(
      height: 90,
      child: Center(child: CircularProgressIndicator(color: AppConstants.posGreen)),
    );
  }

  // ══════════════════════════════════════════════════
  //  CARD 0 — SYNC SETTINGS
  // ══════════════════════════════════════════════════

  // ══════════════════════════════════════════════════
  //  CARD 0 — SYNC SETTINGS & MULTI-DEVICE DATA SYNC
  // ══════════════════════════════════════════════════

  Widget _buildSyncSettingsCard() {
    // Format the last-synced timestamp for display.
    String syncedAtLabel() {
      final dt = _lastSyncedSettingsAt ?? PeerSyncService.instance.lastSyncedAt;
      if (dt == null) return 'Never synced';
      final local = dt.toLocal();
      final h = local.hour.toString().padLeft(2, '0');
      final m = local.minute.toString().padLeft(2, '0');
      final d = local.day.toString().padLeft(2, '0');
      final mo = local.month.toString().padLeft(2, '0');
      return 'Last synced: $d/$mo/${local.year} $h:$m';
    }

    final localIp = LocalSyncServer.instance.localIp;
    final port = LocalSyncServer.instance.port;
    final serverRunning = LocalSyncServer.instance.isRunning;
    final connectedClients = LocalSyncServer.instance.clientCount;
    final lastPeerIp = PeerSyncService.instance.lastSyncedPeerIp;

    return _configCard(
      icon: Icons.sync_rounded,
      title: 'Device & Data Synchronization',
      subtitle: 'Synchronize local SQLite database across POS devices over local Wi-Fi / LAN network.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Network Device Status Strip ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              children: [
                Icon(
                  serverRunning ? Icons.wifi_tethering_rounded : Icons.portable_wifi_off_rounded,
                  color: serverRunning ? AppConstants.posGreen : AppConstants.posOrange,
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'This Device Local IP: $localIp:$port',
                        style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                      ),
                      Text(
                        serverRunning
                            ? 'Sync Server Active • UDP Discovery (8888) • $connectedClients active client(s)'
                            : 'Sync Server Inactive',
                        style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextMedium),
                      ),
                    ],
                  ),
                ),
                if (lastPeerIp != null && lastPeerIp.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppConstants.posGreenLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Peer: $lastPeerIp',
                      style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppConstants.posGreenDark),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // ── Status chips ──
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _syncChip(
                icon: Icons.storage_rounded,
                label: 'SQLite Database',
                value: lastPeerIp != null ? 'Synced with $lastPeerIp' : 'Local Standalone',
                synced: true,
              ),
              _syncChip(
                icon: Icons.receipt_long_rounded,
                label: 'Tax',
                value: _syncedTax != null
                    ? '${_syncedTax!.toStringAsFixed(1)}%'
                    : '\u2014',
                synced: _syncedTax != null,
              ),
              _syncChip(
                icon: Icons.domain_rounded,
                label: 'Floors',
                value: _syncedFloorCount != null
                    ? '$_syncedFloorCount floor${_syncedFloorCount == 1 ? '' : 's'}'
                    : '\u2014',
                synced: _syncedFloorCount != null,
              ),
              _syncChip(
                icon: Icons.table_bar_rounded,
                label: 'Tables',
                value: 'Live (real-time)',
                synced: true,
                liveData: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // ── Timestamp ──
          Row(
            children: [
              Icon(
                _lastSyncedSettingsAt != null || PeerSyncService.instance.lastSyncedAt != null
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                size: 15,
                color: _lastSyncedSettingsAt != null || PeerSyncService.instance.lastSyncedAt != null
                    ? AppConstants.posGreenDark
                    : AppConstants.posTextLight,
              ),
              const SizedBox(width: 7),
              Text(
                syncedAtLabel(),
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: _lastSyncedSettingsAt != null || PeerSyncService.instance.lastSyncedAt != null
                      ? AppConstants.posGreenDark
                      : AppConstants.posTextLight,
                ),
              ),
            ],
          ),
        ],
      ),
      footer: Row(
        children: [
          Expanded(
            child: _syncSettingsFeedback == null
                ? Text(
                    'SQLite data (products, orders, tables, settings) will be replicated from peer till without data loss.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: AppConstants.posTextLight,
                    ),
                  )
                : _feedbackMessage(_syncSettingsFeedback!),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: _isSyncingSettings ? null : _syncSettingsNow,
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppConstants.posGreen),
              foregroundColor: AppConstants.posGreenDark,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: _isSyncingSettings
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppConstants.posGreen,
                    ),
                  )
                : const Icon(Icons.refresh_rounded, size: 16, color: AppConstants.posGreen),
            label: Text(
              _isSyncingSettings ? 'Syncing...' : 'Sync Settings',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton.icon(
            onPressed: _openPeerSyncDialog,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.cloud_download_rounded, size: 16),
            label: Text(
              'Sync Database from Peer',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openPeerSyncDialog() async {
    final currentUser = await AuthService.instance.getStoredUser();
    final ipCtrl = TextEditingController(text: PeerSyncService.instance.lastSyncedPeerIp ?? '');
    final userCtrl = TextEditingController(text: currentUser?.username ?? '');
    final passCtrl = TextEditingController();

    bool isScanning = false;
    bool isSyncing = false;
    String statusText = '';
    String? dialogError;
    List<String> discoveredIps = [];

    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppConstants.posGreenLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.sync_alt_rounded, color: AppConstants.posGreen, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sync SQLite from Network Device',
                        style: GoogleFonts.inter(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      Text(
                        'Replicate complete database from another POS till',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (dialogError != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppConstants.posRedLight,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppConstants.posRed.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, color: AppConstants.posRed, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              dialogError!,
                              style: GoogleFonts.inter(color: AppConstants.posRed, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Text(
                    'Peer Device IP Address',
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: ipCtrl,
                          enabled: !isSyncing && !isScanning,
                          style: GoogleFonts.inter(fontSize: 13.5, color: AppConstants.posTextDark),
                          decoration: InputDecoration(
                            hintText: 'e.g. 192.168.1.50',
                            prefixIcon: const Icon(Icons.router_rounded, size: 18, color: AppConstants.posTextLight),
                            filled: true,
                            fillColor: const Color(0xFFF9FAFB),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: (isSyncing || isScanning)
                            ? null
                            : () async {
                                setDialogState(() {
                                  isScanning = true;
                                  dialogError = null;
                                  statusText = 'Scanning local network for devices...';
                                });
                                final ips = await PeerSyncService.instance.discoverPeerIps();
                                setDialogState(() {
                                  isScanning = false;
                                  discoveredIps = ips;
                                  if (ips.isNotEmpty) {
                                    ipCtrl.text = ips.first;
                                    statusText = 'Found ${ips.length} peer device(s) on network.';
                                  } else {
                                    statusText = 'No peer devices found via auto-discovery.';
                                  }
                                });
                              },
                        icon: isScanning
                            ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: AppConstants.posGreen))
                            : const Icon(Icons.radar_rounded, size: 16, color: AppConstants.posGreen),
                        label: Text('Discover', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppConstants.posGreen)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppConstants.posGreen),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                  ),
                  if (discoveredIps.length > 1) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: discoveredIps.map((ip) => ActionChip(
                        label: Text(ip, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600)),
                        onPressed: () => setDialogState(() => ipCtrl.text = ip),
                        backgroundColor: ipCtrl.text == ip ? AppConstants.posGreenLight : const Color(0xFFF3F4F6),
                      )).toList(),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'Account Username / Email',
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: userCtrl,
                    enabled: !isSyncing,
                    style: GoogleFonts.inter(fontSize: 13.5, color: AppConstants.posTextDark),
                    decoration: InputDecoration(
                      hintText: 'Enter username or email',
                      prefixIcon: const Icon(Icons.person_outline_rounded, size: 18, color: AppConstants.posTextLight),
                      filled: true,
                      fillColor: const Color(0xFFF9FAFB),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Account Password',
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: passCtrl,
                    obscureText: true,
                    enabled: !isSyncing,
                    style: GoogleFonts.inter(fontSize: 13.5, color: AppConstants.posTextDark),
                    decoration: InputDecoration(
                      hintText: 'Enter password to authenticate',
                      prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18, color: AppConstants.posTextLight),
                      filled: true,
                      fillColor: const Color(0xFFF9FAFB),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
                    ),
                  ),
                  if (statusText.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppConstants.posGreen.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          if (isSyncing || isScanning)
                            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppConstants.posGreen))
                          else
                            const Icon(Icons.info_outline_rounded, size: 16, color: AppConstants.posGreenDark),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              statusText,
                              style: GoogleFonts.inter(color: AppConstants.posGreenDark, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSyncing ? null : () => Navigator.pop(ctx),
                child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium, fontWeight: FontWeight.w600)),
              ),
              ElevatedButton.icon(
                onPressed: isSyncing
                    ? null
                    : () async {
                        final username = userCtrl.text.trim();
                        final password = passCtrl.text;
                        final targetIp = ipCtrl.text.trim();

                        if (username.isEmpty || password.isEmpty) {
                          setDialogState(() => dialogError = 'Username and password are required.');
                          return;
                        }

                        setDialogState(() {
                          isSyncing = true;
                          dialogError = null;
                          statusText = 'Starting SQLite synchronization...';
                        });

                        final res = await PeerSyncService.instance.manualSync(
                          explicitPeerIp: targetIp.isNotEmpty ? targetIp : null,
                          emailOrUsername: username,
                          password: password,
                          onProgress: (status) {
                            setDialogState(() => statusText = status);
                          },
                        );

                        if (res['success'] == true) {
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('✅ SQLite database successfully synchronized from network device!'),
                                backgroundColor: AppConstants.posGreenDark,
                                duration: Duration(seconds: 4),
                              ),
                            );
                            _loadSyncSettingsStatus();
                            _loadFloors();
                            _loadTaxSettings();
                            _loadGridSettings();
                          }
                        } else {
                          setDialogState(() {
                            isSyncing = false;
                            dialogError = res['message'] ?? 'Synchronization failed.';
                            statusText = '';
                          });
                        }
                      },
                icon: isSyncing
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.cloud_download_rounded, size: 16, color: Colors.white),
                label: Text(
                  isSyncing ? 'Syncing...' : 'Start Full Sync',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// A compact status chip showing one sync-managed setting.
  Widget _syncChip({
    required IconData icon,
    required String label,
    required String value,
    required bool synced,
    bool liveData = false,
  }) {
    final Color bg;
    final Color fg;
    final Color border;
    if (liveData) {
      bg = const Color(0xFFEFF6FF);
      fg = const Color(0xFF1D4ED8);
      border = const Color(0xFFBFDBFE);
    } else if (synced) {
      bg = AppConstants.posGreenLight;
      fg = AppConstants.posGreenDark;
      border = AppConstants.posGreen.withValues(alpha: 0.25);
    } else {
      bg = const Color(0xFFF3F4F6);
      fg = AppConstants.posTextLight;
      border = const Color(0xFFE5E7EB);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: fg.withValues(alpha: 0.7),
                  letterSpacing: 0.4,
                ),
              ),
              Text(
                value,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════
  //  CARD 1 — PRODUCT GRID LAYOUT
  // ══════════════════════════════════════════════════

  Widget _buildProductGridSettingsCard() {
    const columnOptions = [3, 4, 5, 6, 7];

    return _configCard(
      icon: Icons.grid_view_rounded,
      title: 'Product, ODS & KDS Grid Layout Settings',
      subtitle: 'Customize product card display, ODS density, and KDS card grid & orientation.',
      child: _isLoadingGrid
          ? _cardLoader()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Toggle: Enable Product Images ──
                Text(
                  'Product Images Visibility',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Enable to display 1:1 square product images. Disable for a clean text-only card layout with maximum name and price visibility.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    // [ ON ] Show Product Images
                    GestureDetector(
                      onTap: () => setState(() {
                        _draftShowProductImages = true;
                        _gridFeedback = null;
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        decoration: BoxDecoration(
                          color: _draftShowProductImages ? AppConstants.posGreen : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _draftShowProductImages ? AppConstants.posGreen : const Color(0xFFE5E7EB),
                            width: 1.5,
                          ),
                          boxShadow: _draftShowProductImages
                              ? [BoxShadow(color: AppConstants.posGreen.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))]
                              : [],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.image_rounded,
                              size: 16,
                              color: _draftShowProductImages ? Colors.white : AppConstants.posTextMedium,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Show Product Images',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: _draftShowProductImages ? FontWeight.w700 : FontWeight.w600,
                                color: _draftShowProductImages ? Colors.white : AppConstants.posTextDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // [ OFF ] Hide Product Images
                    GestureDetector(
                      onTap: () => setState(() {
                        _draftShowProductImages = false;
                        _gridFeedback = null;
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        decoration: BoxDecoration(
                          color: !_draftShowProductImages ? const Color(0xFF374151) : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: !_draftShowProductImages ? const Color(0xFF374151) : const Color(0xFFE5E7EB),
                            width: 1.5,
                          ),
                          boxShadow: !_draftShowProductImages
                              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 6, offset: const Offset(0, 2))]
                              : [],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.hide_image_rounded,
                              size: 16,
                              color: !_draftShowProductImages ? Colors.white : AppConstants.posTextMedium,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Hide Product Images',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: !_draftShowProductImages ? FontWeight.w700 : FontWeight.w600,
                                color: !_draftShowProductImages ? Colors.white : AppConstants.posTextDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Divider(color: Color(0xFFF3F4F6), height: 1),
                const SizedBox(height: 18),
                // ── Products per Row (Columns) ──
                Text(
                  'Products Per Row (Max Columns)',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'On tablet and desktop screens, the grid automatically fills up to this column density based on screen width.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: columnOptions.map((cols) {
                    final isSelected = _draftGridColumns == cols;
                    return GestureDetector(
                      onTap: () => setState(() {
                        _draftGridColumns = cols;
                        _gridFeedback = null;
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected ? AppConstants.posGreen : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected ? AppConstants.posGreen : const Color(0xFFE5E7EB),
                            width: 1.5,
                          ),
                          boxShadow: isSelected
                              ? [BoxShadow(color: AppConstants.posGreen.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))]
                              : [],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.grid_on_rounded,
                              size: 15,
                              color: isSelected ? Colors.white : AppConstants.posTextMedium,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$cols per row',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                color: isSelected ? Colors.white : AppConstants.posTextDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 22),
                const Divider(color: Color(0xFFF3F4F6), height: 1),
                const SizedBox(height: 18),
                // ── ODS Card Grid (Columns: 4, 5, 6) ──
                Text(
                  'ODS Card Grid (Order Display System)',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Configure how many ticket cards appear per row in ODS Mode (Preparing and Ready columns). Persisted in SQLite.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [4, 5, 6].map((cols) {
                    final isSelected = _draftOdsGridColumns == cols;
                    return GestureDetector(
                      onTap: () => setState(() {
                        _draftOdsGridColumns = cols;
                        _gridFeedback = null;
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected ? const Color(0xFF6366F1) : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected ? const Color(0xFF6366F1) : const Color(0xFFE5E7EB),
                            width: 1.5,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: const Color(0xFF6366F1).withValues(alpha: 0.25),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  )
                                ]
                              : [],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.display_settings_rounded,
                              size: 15,
                              color: isSelected ? Colors.white : AppConstants.posTextMedium,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$cols per row',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                color: isSelected ? Colors.white : AppConstants.posTextDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 22),
                const Divider(color: Color(0xFFF3F4F6), height: 1),
                const SizedBox(height: 18),
                // ── KDS Card Grid (Columns: 1, 2, 3) ──
                Text(
                  'KDS Card Grid (Kitchen Display System)',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Configure how many kitchen order cards appear per row in Kitchen Mode (KDS). Persisted in SQLite.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [1, 2, 3].map((cols) {
                    final isSelected = _draftKdsGridColumns == cols;
                    return GestureDetector(
                      onTap: () => setState(() {
                        _draftKdsGridColumns = cols;
                        _gridFeedback = null;
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFFE5E7EB),
                            width: 1.5,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: const Color(0xFFF59E0B).withValues(alpha: 0.25),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  )
                                ]
                              : [],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.kitchen_rounded,
                              size: 15,
                              color: isSelected ? Colors.white : AppConstants.posTextMedium,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$cols per row',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                color: isSelected ? Colors.white : AppConstants.posTextDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 22),
                const Divider(color: Color(0xFFF3F4F6), height: 1),
                const SizedBox(height: 18),
                // ── KDS Orientation (Vertical / Horizontal) ──
                Text(
                  'KDS Orientation',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Select vertical scrolling or horizontal swiping layout for Kitchen Mode (KDS).',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _buildKdsOrientationOption(
                      label: 'Vertical',
                      icon: Icons.view_agenda_rounded,
                      isSelected: _draftKdsOrientation == 'Vertical',
                      onTap: () => setState(() {
                        _draftKdsOrientation = 'Vertical';
                        _gridFeedback = null;
                      }),
                    ),
                    _buildKdsOrientationOption(
                      label: 'Horizontal',
                      icon: Icons.view_column_rounded,
                      isSelected: _draftKdsOrientation == 'Horizontal',
                      onTap: () => setState(() {
                        _draftKdsOrientation = 'Horizontal';
                        _gridFeedback = null;
                      }),
                    ),
                  ],
                ),
              ],
            ),
      footer: _isLoadingGrid
          ? null
          : _cardFooter(
              isDirty: _isGridDirty,
              isSaving: _isSavingGrid,
              onSave: _saveGridSettings,
              feedback: _gridFeedback,
              label: 'Save Grid Layout',
            ),
    );
  }

  Widget _buildKdsOrientationOption({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFFE5E7EB),
            width: 1.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  )
                ]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: isSelected ? Colors.white : AppConstants.posTextMedium,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected ? Colors.white : AppConstants.posTextDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════
  //  CARD 2 — FLOOR & TABLE MANAGEMENT
  // ══════════════════════════════════════════════════

  Widget _buildFloorAndTableManagementCard() {
    return _configCard(
      icon: Icons.table_restaurant_rounded,
      title: 'Floor & Table Management',
      subtitle: 'Configure dining floors and table layouts for your establishment.',
      headerAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: _loadFloors,
            icon: const Icon(Icons.refresh_rounded, size: 20, color: Color(0xFF6B7280)),
            tooltip: 'Reload floors & tables',
          ),
          const SizedBox(width: 4),
          ElevatedButton.icon(
            onPressed: _exportTablesQrPdf,
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 16, color: Colors.white),
            label: Text('Export Table', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F766E),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _openAddFloorDialog,
            icon: const Icon(Icons.add_rounded, size: 18, color: Colors.white),
            label: Text('Create Floor', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
      child: _isLoadingFloors
          ? _cardLoader()
          : _floors.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No floors created yet. Click "Create Floor" above to add your first floor.',
                      style: GoogleFonts.inter(color: AppConstants.posTextMedium),
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Floor selector bar
                    Row(
                      children: [
                        Text(
                          'Floors:',
                          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _floors.map((floor) {
                                final isSelected = _selectedFloor?.id == floor.id;
                                return GestureDetector(
                                  onTap: () {
                                    setState(() => _selectedFloor = floor);
                                    _loadTablesForFloor(floor.id);
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    margin: const EdgeInsets.only(right: 10),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppConstants.posGreen : const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isSelected ? AppConstants.posGreen : const Color(0xFFE5E7EB),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Text(
                                          floor.name,
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                            color: isSelected ? Colors.white : AppConstants.posTextDark,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        if (isSelected)
                                          Row(
                                            children: [
                                              GestureDetector(
                                                onTap: () => _openEditFloorDialog(floor),
                                                child: const Icon(Icons.edit_outlined, size: 15, color: Colors.white),
                                              ),
                                              const SizedBox(width: 4),
                                              GestureDetector(
                                                onTap: () => _confirmDeleteFloor(floor),
                                                child: const Icon(Icons.delete_outline_rounded, size: 15, color: Colors.white),
                                              ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Tables for the selected floor
                    if (_selectedFloor != null) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Tables in "${_selectedFloor!.name}":',
                              style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: _openAddTableDialog,
                            icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
                            label: Text('Create Table', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppConstants.posGreen,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _isLoadingTables
                          ? _cardLoader()
                          : _tables.isEmpty
                              ? Container(
                                  padding: const EdgeInsets.all(32),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF9FAFB),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE5E7EB)),
                                  ),
                                  child: Center(
                                    child: Column(
                                      children: [
                                        const Icon(Icons.table_bar_outlined, size: 36, color: Color(0xFF9CA3AF)),
                                        const SizedBox(height: 8),
                                        Text(
                                          'No tables created for "${_selectedFloor!.name}" yet.',
                                          style: GoogleFonts.inter(color: AppConstants.posTextMedium, fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : LayoutBuilder(
                                  builder: (context, constraints) {
                                    final columns = constraints.maxWidth >= 900
                                        ? 5
                                        : constraints.maxWidth >= 640
                                            ? 3
                                            : 2;
                                    return GridView.builder(
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: columns,
                                        childAspectRatio: 1.4,
                                        crossAxisSpacing: 14,
                                        mainAxisSpacing: 14,
                                      ),
                                      itemCount: _tables.length,
                                      itemBuilder: (_, i) => _buildTableTile(_tables[i]),
                                    );
                                  },
                                ),
                    ],
                  ],
                ),
      footer: _isLoadingFloors || _floorFeedback == null
          ? null
          : _feedbackMessage(_floorFeedback!),
    );
  }

  Widget _buildTableTile(TableModel table) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: table.isAvailable ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: table.isAvailable ? const Color(0xFF10B981) : const Color(0xFFF97316),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  table.tableName,
                  style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 14, color: AppConstants.posTextDark),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              GestureDetector(
                onTap: () {
                  final link = (table.qrUrl != null && table.qrUrl!.isNotEmpty)
                      ? table.qrUrl!
                      : '${AppConstants.baseUrl}/?tableId=${table.id}';
                  Clipboard.setData(ClipboardData(text: link));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Table link copied successfully'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                child: const Tooltip(
                  message: 'Copy Table Link',
                  child: Icon(Icons.copy_rounded, size: 16, color: Color(0xFF0F766E)),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _openTableQRDialog(table),
                child: const Tooltip(
                  message: 'View Smart Ordering QR Code',
                  child: Icon(Icons.qr_code_2_rounded, size: 18, color: AppConstants.posGreenDark),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _openEditTableDialog(table),
                child: const Icon(Icons.edit_outlined, size: 16, color: Color(0xFF6B7280)),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () => _confirmDeleteTable(table),
                child: const Icon(Icons.delete_outline_rounded, size: 16, color: AppConstants.posRed),
              ),
            ],
          ),
          const Spacer(),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: table.isAvailable ? AppConstants.posGreen : const Color(0xFFF97316),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  table.status,
                  style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ),
              const Spacer(),
              Text(
                'ID: #${table.id}',
                style: GoogleFonts.robotoMono(fontSize: 10, fontWeight: FontWeight.w600, color: AppConstants.posTextMedium),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════
  //  CARD 4 — SMART ORDERING & CUSTOMER SETTINGS
  // ══════════════════════════════════════════════════

  Widget _buildSmartOrderingCard() {
    return _configCard(
      icon: Icons.qr_code_scanner_rounded,
      title: 'Smart Ordering & Customer Settings',
      subtitle: 'Configure customer registration password requirements and Smart Ordering web URL.',
      child: _isLoadingSmartOrdering
          ? _cardLoader()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Register with Password',
                              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _draftRegisterWithPassword
                                  ? 'Enabled: Customer registration requires Name, Phone Number, and Password. Login requires Phone & Password.'
                                  : 'Disabled: Customer registration requires Name & Phone Number only. Login requires Phone Number.',
                              style: GoogleFonts.inter(fontSize: 12.5, color: AppConstants.posTextMedium),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Switch(
                        value: _draftRegisterWithPassword,
                        activeTrackColor: AppConstants.posGreen,
                        onChanged: (val) => setState(() {
                          _draftRegisterWithPassword = val;
                          _smartOrderingFeedback = null;
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Smart Ordering App Web Base URL',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: TextFormField(
                    controller: _smartOrderingUrlCtrl,
                    style: GoogleFonts.inter(fontSize: 13.5, color: AppConstants.posTextDark),
                    onChanged: (_) => setState(() => _smartOrderingFeedback = null),
                    decoration: InputDecoration(
                      hintText: 'e.g. http://localhost:5173',
                      filled: true,
                      fillColor: const Color(0xFFF9FAFB),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
      footer: _isLoadingSmartOrdering
          ? null
          : _cardFooter(
              isDirty: _isSmartOrderingDirty,
              isSaving: _isSavingSmartOrdering,
              onSave: _saveSmartOrderingSettings,
              feedback: _smartOrderingFeedback,
              label: 'Save Smart Ordering Settings',
            ),
    );
  }

  // ══════════════════════════════════════════════════
  //  CARD 3 — TAX PERCENTAGE
  // ══════════════════════════════════════════════════

  Widget _buildTaxSettingsCard() {
    return _configCard(
      icon: Icons.percent_rounded,
      title: 'Tax Percentage Settings',
      subtitle: 'Set default tax percentage applied during checkout.',
      child: _isLoadingTax
          ? _cardLoader()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _taxPresetChip(0.0, '0% (No Tax)'),
                    _taxPresetChip(5.0, '5% Standard'),
                    _taxPresetChip(7.0, '7% Reduced'),
                    _taxPresetChip(9.0, '9% High'),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: 200,
                  child: TextFormField(
                    controller: _taxCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                    // Keeps the Save button's enabled state in step with typing.
                    onChanged: (_) => setState(() => _taxFeedback = null),
                    decoration: InputDecoration(
                      labelText: 'Custom rate',
                      labelStyle: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                      floatingLabelStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posGreenDark),
                      suffixText: '%',
                      suffixStyle: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                      filled: true,
                      fillColor: const Color(0xFFF9FAFB),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
      footer: _isLoadingTax
          ? null
          : _cardFooter(
              isDirty: _isTaxDirty,
              isSaving: _isSavingTax,
              onSave: _saveTaxSettings,
              feedback: _taxFeedback,
              label: 'Save Tax Rate',
            ),
    );
  }

  Widget _taxPresetChip(double val, String label) {
    // Reflects the pending draft, not the persisted value — nothing is written
    // until Save is pressed.
    final draft = _draftTax;
    final isSelected = draft != null && (draft - val).abs() < 0.01;

    return GestureDetector(
      onTap: () => setState(() {
        _taxCtrl.text = val.toStringAsFixed(1);
        _taxFeedback = null;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppConstants.posGreen : const Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppConstants.posGreen : const Color(0xFFE5E7EB),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppConstants.posTextDark,
          ),
        ),
      ),
    );
  }
}

