import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import '../services/floor_table_service.dart';
import '../services/settings_service.dart';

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
  // ── Card 1: Product grid layout ─────────────────────────
  bool _isLoadingGrid = true;
  bool _isSavingGrid = false;
  int _savedGridColumns = 4;
  int _draftGridColumns = 4;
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

  @override
  void initState() {
    super.initState();
    // Three independent fetches — a card never waits on, or refetches for,
    // another card's data.
    _loadGridSettings();
    _loadFloors();
    _loadTaxSettings();
  }

  @override
  void dispose() {
    _taxCtrl.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════
  //  CARD 1 — PRODUCT GRID LAYOUT
  // ══════════════════════════════════════════════════

  Future<void> _loadGridSettings() async {
    setState(() => _isLoadingGrid = true);
    final cols = await SettingsService.instance.getProductGridColumns();
    if (!mounted) return;
    setState(() {
      _savedGridColumns = cols;
      _draftGridColumns = cols;
      _isLoadingGrid = false;
    });
  }

  Future<void> _saveGridSettings() async {
    setState(() {
      _isSavingGrid = true;
      _gridFeedback = null;
    });

    final ok = await SettingsService.instance.setProductGridColumns(_draftGridColumns);
    if (!mounted) return;

    setState(() {
      _isSavingGrid = false;
      if (ok) {
        _savedGridColumns = _draftGridColumns;
        _gridFeedback = _CardFeedback(
          'Product grid saved — $_draftGridColumns products per row.',
        );
      } else {
        _gridFeedback = const _CardFeedback(
          'Could not save the grid layout. Please try again.',
          isError: true,
        );
      }
    });
  }

  bool get _isGridDirty => _draftGridColumns != _savedGridColumns;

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
                  _buildProductGridSettingsCard(),
                  const SizedBox(height: 24),
                  _buildFloorAndTableManagementCard(),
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
  //  CARD 1 — PRODUCT GRID LAYOUT
  // ══════════════════════════════════════════════════

  Widget _buildProductGridSettingsCard() {
    const columnOptions = [3, 4, 5, 6, 7];

    return _configCard(
      icon: Icons.grid_view_rounded,
      title: 'Product Grid Layout Settings',
      subtitle: 'Customize the number of products displayed per row in Quick Sale and Dine-in.',
      child: _isLoadingGrid
          ? _cardLoader()
          : Wrap(
              spacing: 12,
              runSpacing: 12,
              children: columnOptions.map((cols) {
                final isSelected = _draftGridColumns == cols;
                return GestureDetector(
                  onTap: () => setState(() {
                    _draftGridColumns = cols;
                    _gridFeedback = null;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    decoration: BoxDecoration(
                      color: isSelected ? AppConstants.posGreen : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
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
                          size: 16,
                          color: isSelected ? Colors.white : AppConstants.posTextMedium,
                        ),
                        const SizedBox(width: 8),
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
        ],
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
