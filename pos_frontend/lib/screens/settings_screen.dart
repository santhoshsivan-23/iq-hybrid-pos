import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/floor_table_model.dart';
import '../services/floor_table_service.dart';
import '../services/settings_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Tax Settings
  double _taxPercentage = 5.0;
  final TextEditingController _customTaxCtrl = TextEditingController();
  bool _isSavingTax = false;

  // Grid Layout Settings (3, 4, 5, 6, 7 per row)
  int _gridColumns = 4;

  // Floor & Table Management Settings
  bool _isLoadingFloors = true;
  List<FloorModel> _floors = [];
  FloorModel? _selectedFloor;

  bool _isLoadingTables = false;
  List<TableModel> _tables = [];

  @override
  void initState() {
    super.initState();
    _loadSettingsData();
  }

  @override
  void dispose() {
    _customTaxCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettingsData() async {
    // 1. Load Tax Percentage & Grid Columns
    final tax = await SettingsService.instance.getTaxPercentage();
    final gridCols = await SettingsService.instance.getProductGridColumns();

    // 2. Load Floors
    final floorRes = await FloorTableService.instance.getFloors();

    if (!mounted) return;

    List<FloorModel> loadedFloors = [];
    if (floorRes['success'] == true) {
      loadedFloors = floorRes['floors'] as List<FloorModel>;
    }

    setState(() {
      _taxPercentage = tax;
      _gridColumns = gridCols;
      _customTaxCtrl.text = tax.toStringAsFixed(1);
      _floors = loadedFloors;
      if (_floors.isNotEmpty) {
        _selectedFloor = _floors.first;
      }
      _isLoadingFloors = false;
    });

    if (_selectedFloor != null) {
      _loadTablesForFloor(_selectedFloor!.id);
    }
  }

  Future<void> _loadTablesForFloor(int floorId) async {
    setState(() => _isLoadingTables = true);
    final res = await FloorTableService.instance.getTables(floorId: floorId);
    if (!mounted) return;

    if (res['success'] == true) {
      setState(() {
        _tables = res['tables'] as List<TableModel>;
        _isLoadingTables = false;
      });
    } else {
      setState(() => _isLoadingTables = false);
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.inter(color: Colors.white)),
        backgroundColor: isError ? AppConstants.posRed : AppConstants.posGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ── TAX SETTINGS HANDLER ──
  Future<void> _saveTax(double val) async {
    setState(() => _isSavingTax = true);
    final res = await SettingsService.instance.saveTaxPercentage(val);
    if (!mounted) return;
    setState(() => _isSavingTax = false);

    if (res['success'] == true) {
      setState(() {
        _taxPercentage = val;
        _customTaxCtrl.text = val.toStringAsFixed(1);
      });
      _showSnackBar('Tax percentage updated to ${val.toStringAsFixed(1)}%!');
    } else {
      _showSnackBar(res['message'] ?? 'Failed to update tax', isError: true);
    }
  }

  // ── FLOOR MANAGEMENT DIALOGS ──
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
            Text('Create New Floor', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Enter floor name (e.g. Ground Floor, VIP Area, Outdoor):', style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium)),
            const SizedBox(height: 10),
            TextFormField(
              controller: ctrl,
              autofocus: true,
              style: GoogleFonts.inter(fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Floor name',
                filled: true,
                fillColor: const Color(0xFFF9FAFB),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
                _showSnackBar('Floor "$name" created successfully!');
                _loadSettingsData();
              } else {
                _showSnackBar(res['message'] ?? 'Failed to create floor', isError: true);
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
        title: Text('Edit Floor Name', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16)),
        content: TextFormField(
          controller: ctrl,
          style: GoogleFonts.inter(fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Floor name',
            filled: true,
            fillColor: const Color(0xFFF9FAFB),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
                _showSnackBar('Floor updated successfully!');
                _loadSettingsData();
              } else {
                _showSnackBar(res['message'] ?? 'Failed to update floor', isError: true);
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
        title: Text('Delete Floor', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
        content: Text('Are you sure you want to delete floor "${floor.name}"? All tables under this floor will also be deleted.', style: GoogleFonts.inter(color: AppConstants.posTextMedium)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final res = await FloorTableService.instance.deleteFloor(floor.id);
              if (res['success'] == true) {
                _showSnackBar('Floor deleted successfully');
                _loadSettingsData();
              } else {
                _showSnackBar(res['message'] ?? 'Failed to delete floor', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posRed),
            child: Text('Delete', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ── TABLE MANAGEMENT DIALOGS ──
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
            Text('Add Table to ${_selectedFloor!.name}', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Enter Table Name / Number (e.g. Table 5, VIP 2):', style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium)),
            const SizedBox(height: 10),
            TextFormField(
              controller: ctrl,
              autofocus: true,
              style: GoogleFonts.inter(fontSize: 14),
              decoration: InputDecoration(
                hintText: 'e.g. Table 5',
                filled: true,
                fillColor: const Color(0xFFF9FAFB),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
                _showSnackBar('Table "$tableName" added successfully!');
                _loadTablesForFloor(_selectedFloor!.id);
              } else {
                _showSnackBar(res['message'] ?? 'Failed to add table', isError: true);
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
        title: Text('Edit Table Details', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16)),
        content: TextFormField(
          controller: ctrl,
          style: GoogleFonts.inter(fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Table name',
            filled: true,
            fillColor: const Color(0xFFF9FAFB),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
                _showSnackBar('Table details updated successfully!');
                if (_selectedFloor != null) _loadTablesForFloor(_selectedFloor!.id);
              } else {
                _showSnackBar(res['message'] ?? 'Failed to update table', isError: true);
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
        title: Text('Delete Table', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
        content: Text('Are you sure you want to delete table "${table.tableName}"?', style: GoogleFonts.inter(color: AppConstants.posTextMedium)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final res = await FloorTableService.instance.deleteTable(table.id);
              if (res['success'] == true) {
                _showSnackBar('Table deleted successfully');
                if (_selectedFloor != null) _loadTablesForFloor(_selectedFloor!.id);
              } else {
                _showSnackBar(res['message'] ?? 'Failed to delete table', isError: true);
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
  //  BUILD
  // ══════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: Column(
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
          Column(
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
                'Manage floors, table layouts, and billing tax rates.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: AppConstants.posTextMedium,
                ),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            onPressed: _loadSettingsData,
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF6B7280)),
            tooltip: 'Refresh Settings',
          ),
        ],
      ),
    );
  }

  // ── FLOOR & TABLE MANAGEMENT CARD ──
  Widget _buildFloorAndTableManagementCard() {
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
                child: const Icon(Icons.table_restaurant_rounded, color: AppConstants.posGreen, size: 22),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Floor & Table Management',
                    style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                  ),
                  Text(
                    'Configure dining floors and table layouts for your establishment.',
                    style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                  ),
                ],
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _openAddFloorDialog,
                icon: const Icon(Icons.add_rounded, size: 18, color: Colors.white),
                label: Text('Create Floor', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),
          const SizedBox(height: 20),

          // Floors Horizontal Tabs / Selector
          _isLoadingFloors
              ? const Center(child: CircularProgressIndicator(color: AppConstants.posGreen))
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
                        // Floor Selector Bar + Actions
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

                        // TABLES SECTION FOR SELECTED FLOOR
                        if (_selectedFloor != null) ...[
                          Row(
                            children: [
                              Text(
                                'Tables in "${_selectedFloor!.name}":',
                                style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
                              ),
                              const Spacer(),
                              ElevatedButton.icon(
                                onPressed: _openAddTableDialog,
                                icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
                                label: Text('Create Table', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppConstants.posGreen,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          _isLoadingTables
                              ? const Center(child: CircularProgressIndicator(color: AppConstants.posGreen))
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
                                  : GridView.builder(
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 5,
                                        childAspectRatio: 1.4,
                                        crossAxisSpacing: 14,
                                        mainAxisSpacing: 14,
                                      ),
                                      itemCount: _tables.length,
                                      itemBuilder: (_, i) {
                                        final table = _tables[i];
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
                                      },
                                    ),
                        ],
                      ],
                    ),
        ],
      ),
    );
  }

  // ── TAX SETTINGS CARD ──
  Widget _buildTaxSettingsCard() {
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
                child: const Icon(Icons.percent_rounded, color: AppConstants.posGreen, size: 22),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tax Percentage Settings',
                    style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                  ),
                  Text(
                    'Set default tax percentage applied during checkout.',
                    style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _taxPresetChip(0.0, '0% (No Tax)'),
              const SizedBox(width: 10),
              _taxPresetChip(5.0, '5% Standard'),
              const SizedBox(width: 10),
              _taxPresetChip(7.0, '7% Reduced'),
              const SizedBox(width: 10),
              _taxPresetChip(9.0, '9% High'),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              SizedBox(
                width: 160,
                child: TextFormField(
                  controller: _customTaxCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    suffixText: '%',
                    filled: true,
                    fillColor: const Color(0xFFF9FAFB),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: _isSavingTax
                    ? null
                    : () {
                        final val = double.tryParse(_customTaxCtrl.text.trim()) ?? 0.0;
                        _saveTax(val);
                      },
                style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posGreen),
                child: Text('Save Tax Rate', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _taxPresetChip(double val, String label) {
    final isSelected = (_taxPercentage - val).abs() < 0.01;
    return GestureDetector(
      onTap: () => _saveTax(val),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppConstants.posGreen : const Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(10),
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

  // ── PRODUCT GRID SETTINGS CARD ──
  Widget _buildProductGridSettingsCard() {
    final columnOptions = [3, 4, 5, 6, 7];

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
                child: const Icon(Icons.grid_view_rounded, color: AppConstants.posGreen, size: 22),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Product Grid Layout Settings',
                    style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                  ),
                  Text(
                    'Customize the number of products displayed per row in Quick Sale and Dine-in.',
                    style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: columnOptions.map((cols) {
              final isSelected = _gridColumns == cols;
              return GestureDetector(
                onTap: () async {
                  setState(() => _gridColumns = cols);
                  await SettingsService.instance.setProductGridColumns(cols);
                  _showSnackBar('Product grid updated to $cols products per row!');
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.only(right: 12),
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
        ],
      ),
    );
  }
}
