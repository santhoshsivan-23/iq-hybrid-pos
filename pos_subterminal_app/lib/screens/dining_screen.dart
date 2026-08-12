import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import '../services/pos_service.dart';
import '../widgets/refresh_products_button.dart';
import 'order_composer_screen.dart';

/// Floor plan for waiters: pick a floor, pick a table, build the order.
///
/// Orders go in as `KitchenIn`, which is what puts them on the Primary
/// terminal's kitchen queue. This app never completes or prints an order — the
/// counter does that when the customer pays.
class DiningScreen extends StatefulWidget {
  const DiningScreen({super.key});

  @override
  State<DiningScreen> createState() => _DiningScreenState();
}

class _DiningScreenState extends State<DiningScreen> {
  List<FloorModel> _floors = [];
  List<TableModel> _tables = [];
  FloorModel? _selectedFloor;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadFloors();
  }

  Future<void> _loadFloors() async {
    setState(() => _isLoading = true);

    final floors = await PosService.instance.fetchFloors();
    if (!mounted) return;

    final selected = floors.isEmpty ? null : floors.first;
    setState(() {
      _floors = floors;
      _selectedFloor = selected;
    });

    if (selected == null) {
      setState(() {
        _tables = [];
        _isLoading = false;
      });
    } else {
      await _loadTables(selected);
    }
  }

  Future<void> _loadTables(FloorModel floor) async {
    setState(() => _isLoading = true);
    final tables = await PosService.instance.fetchTables(floorId: floor.id);
    if (!mounted) return;
    setState(() {
      _tables = tables;
      _isLoading = false;
    });
  }

  Future<void> _openTable(TableModel table) async {
    // What the table already has, fetched before the cart opens.
    //
    // The orders API replaces a table's line items with whatever is sent, so a
    // handheld composing from an empty cart would delete the party's meal the
    // moment it added a round of drinks. The cart starts from the open order
    // instead, which also makes lowering a quantity or taking a dish off
    // something a waiter can do from the floor.
    final active = await PosService.instance.fetchActiveOrderForTable(table.id);
    if (!mounted) return;

    if (!active.available) {
      // Refusing to open is the safe failure. An empty cart here looks exactly
      // like a free table, and sending from it would wipe the order.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Could not read ${table.tableName}'s order. "
              'Check the connection and try again.'),
          backgroundColor: AppConstants.red,
        ),
      );
      return;
    }

    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => OrderComposerScreen(
          title: table.tableName,
          subtitle: '${_selectedFloor?.name ?? "Dining"} · Dine In',
          submitLabel: 'Kitchen In',
          existingOrder: active.order,
          kitchenInStyling: true,
          onSubmit: (items, customer) => PosService.instance.placeOrder(
            items: items,
            orderType: PosService.typeDineIn,
            // KitchenIn, not Pending: the ticket is for the kitchen to cook
            // now. The counter marks it Completed when the bill is settled.
            orderStatus: PosService.statusKitchenIn,
            floorId: table.floorId,
            floorName: _selectedFloor?.name,
            tableId: table.id,
            tableName: table.tableName,
            customerName: customer,
          ),
        ),
      ),
    );

    if (!mounted || result == null) return;

    // Seat the table so the rest of the floor sees it is in use.
    await PosService.instance.setTableStatus(table.id, 'Reserved');
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Order ${result['order_number'] ?? ''} sent for ${table.tableName}.',
        ),
        backgroundColor: AppConstants.green,
      ),
    );

    if (_selectedFloor != null) _loadTables(_selectedFloor!);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.background,
      appBar: AppBar(
        title: Text('Dining',
            style: GoogleFonts.inter(
                fontSize: 18, fontWeight: FontWeight.w800)),
        // One refresh affordance, not two. This bar already had a button for
        // reloading the floor plan; rather than sit a second refresh icon next
        // to it, the same press now syncs the product catalogue and reloads the
        // floors — which is what "refresh" plainly means on this screen.
        actions: [RefreshProductsButton(alsoRefresh: _loadFloors)],
      ),
      body: Column(
        children: [
          if (_floors.isNotEmpty) _buildFloorTabs(),
          Expanded(child: _buildTables()),
        ],
      ),
    );
  }

  Widget _buildFloorTabs() {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        itemCount: _floors.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (_, index) {
          final floor = _floors[index];
          final selected = _selectedFloor?.id == floor.id;
          return ChoiceChip(
            label: Text(floor.name),
            selected: selected,
            showCheckmark: false,
            onSelected: (_) {
              setState(() => _selectedFloor = floor);
              _loadTables(floor);
            },
            labelStyle: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppConstants.textMedium,
            ),
            backgroundColor: AppConstants.surface,
            selectedColor: AppConstants.green,
            side: BorderSide(
              color: selected ? AppConstants.green : const Color(0xFFE5E7EB),
            ),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          );
        },
      ),
    );
  }

  Widget _buildTables() {
    if (_isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: AppConstants.green));
    }

    if (_floors.isEmpty) {
      return _buildEmpty(
        icon: Icons.layers_outlined,
        title: 'No floors set up',
        message:
            'Floors and tables are configured on the main POS. Once they exist '
            'they will appear here.',
      );
    }

    if (_tables.isEmpty) {
      return _buildEmpty(
        icon: Icons.table_restaurant_outlined,
        title: 'No tables on this floor',
        message: 'Add tables to ${_selectedFloor?.name ?? "this floor"} '
            'on the main POS.',
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        if (_selectedFloor != null) await _loadTables(_selectedFloor!);
      },
      color: AppConstants.green,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 11,
          mainAxisSpacing: 11,
          childAspectRatio: 1.0,
        ),
        itemCount: _tables.length,
        itemBuilder: (_, index) => _buildTableCard(_tables[index]),
      ),
    );
  }

  Widget _buildTableCard(TableModel table) {
    // Reserved tables stay tappable: a waiter adding a round of drinks to a
    // seated table is the common case, not an error.
    final reserved = table.isReserved;
    final accent = reserved ? AppConstants.orange : AppConstants.green;

    return InkWell(
      onTap: () => _openTable(table),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: reserved
              ? AppConstants.orange.withValues(alpha: 0.08)
              : AppConstants.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.table_restaurant_rounded, size: 26, color: accent),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                table.tableName,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              reserved ? 'Seated' : 'Free',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: AppConstants.textLight),
            const SizedBox(height: 13),
            Text(title,
                style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textDark)),
            const SizedBox(height: 6),
            Text(message,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppConstants.textMedium,
                    height: 1.5)),
          ],
        ),
      ),
    );
  }
}
