import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/order_service.dart';

Future<Map<String, dynamic>?> showRefundDialog(
  BuildContext context, {
  required Map<String, dynamic> rawOrder,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => RefundDialog(rawOrder: rawOrder),
  );
}

class RefundDialog extends StatefulWidget {
  final Map<String, dynamic> rawOrder;

  const RefundDialog({super.key, required this.rawOrder});

  @override
  State<RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<RefundDialog> {
  bool _isLoading = true;
  String? _errorMessage;

  Map<String, dynamic>? _orderData;
  List<dynamic> _items = [];

  // Refund Mode: 'Partial' | 'Full'
  String _refundMode = 'Partial';

  // Map of order_item_id -> refund_quantity
  final Map<int, int> _refundQuantities = {};

  // Refund Reason & Payment
  String _selectedReason = 'Customer Dissatisfaction / Food Quality Issue';
  final List<String> _presetReasons = const [
    'Customer Dissatisfaction / Food Quality Issue',
    'Damaged / Spoiled Item',
    'Wrong Item Served',
    'Billing / Cashier Error',
    'Order Cancelled Post-Payment',
    'Other',
  ];

  late String _selectedPaymentMethod;
  final List<String> _paymentMethods = const [
    'Cash',
    'UPI / QR Pay',
    'Credit / Debit Card',
    'Online Wallet',
  ];

  final TextEditingController _notesCtrl = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final origPayment = widget.rawOrder['payment_method'] as String?;
    _selectedPaymentMethod = (_paymentMethods.contains(origPayment)) ? origPayment! : 'Cash';
    _loadOrderData();
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOrderData() async {
    final orderId = AppConstants.parseInt(widget.rawOrder['id']);
    if (orderId <= 0) {
      setState(() {
        _errorMessage = 'Invalid order ID';
        _isLoading = false;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final res = await OrderService.instance.getRefundableOrder(orderId);

    if (!mounted) return;

    if (res['success'] == true && res['order'] != null) {
      final order = res['order'] as Map<String, dynamic>;
      final items = order['items'] as List<dynamic>? ?? [];

      setState(() {
        _orderData = order;
        _items = items;
        _refundQuantities.clear();
        for (final it in items) {
          final id = AppConstants.parseInt(it['id']);
          _refundQuantities[id] = 0;
        }
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage = res['message'] as String? ?? 'Failed to load refundable items.';
        _isLoading = false;
      });
    }
  }

  void _onModeChanged(String mode) {
    if (_refundMode == mode) return;
    setState(() {
      _refundMode = mode;
      if (_refundMode == 'Full') {
        for (final it in _items) {
          final id = AppConstants.parseInt(it['id']);
          final rem = AppConstants.parseInt(it['remaining_quantity'], 0);
          _refundQuantities[id] = rem;
        }
      } else {
        for (final it in _items) {
          final id = AppConstants.parseInt(it['id']);
          _refundQuantities[id] = 0;
        }
      }
    });
  }

  void _updateQuantity(int itemId, int delta, int maxAvailable) {
    if (_refundMode == 'Full') return; // Read-only in Full mode
    final current = _refundQuantities[itemId] ?? 0;
    final next = (current + delta).clamp(0, maxAvailable);
    if (next != current) {
      setState(() {
        _refundQuantities[itemId] = next;
      });
    }
  }

  // ── LIVE FINANCIAL CALCULATIONS ────────────────────────────────
  double get _subtotalOrig => AppConstants.parseDouble(_orderData?['subtotal']);
  double get _discountOrig => AppConstants.parseDouble(_orderData?['discount_amount']);
  double get _taxPct => AppConstants.parseDouble(_orderData?['tax_percentage']);
  double get _taxOrig => AppConstants.parseDouble(_orderData?['tax_amount']);
  double get _grandTotalOrig => AppConstants.parseDouble(_orderData?['grand_total']);

  double get _subtotalPrevRef => AppConstants.parseDouble(_orderData?['refunded_subtotal']);
  double get _discountPrevRef => AppConstants.parseDouble(_orderData?['refunded_discount_amount']);
  double get _taxPrevRef => AppConstants.parseDouble(_orderData?['refunded_tax_amount']);
  double get _totalPrevRef => AppConstants.parseDouble(_orderData?['total_refunded_amount']);

  bool get _isFinishingAllItems {
    if (_items.isEmpty) return false;
    for (final it in _items) {
      final id = AppConstants.parseInt(it['id']);
      final qty = AppConstants.parseInt(it['quantity'], 0);
      final refQty = AppConstants.parseInt(it['refunded_quantity'], 0);
      final currentRef = _refundQuantities[id] ?? 0;
      if (refQty + currentRef < qty) {
        return false;
      }
    }
    return true;
  }

  int get _totalSelectedRefundUnits {
    return _refundQuantities.values.fold(0, (sum, q) => sum + q);
  }

  double get _refundGrossSubtotal {
    if (_isFinishingAllItems) {
      return (_subtotalOrig - _subtotalPrevRef).clamp(0.0, double.infinity);
    }
    double total = 0.0;
    for (final it in _items) {
      final id = AppConstants.parseInt(it['id']);
      final qty = _refundQuantities[id] ?? 0;
      final price = AppConstants.parseDouble(it['price']);
      total += qty * price;
    }
    return double.parse(total.toStringAsFixed(2));
  }

  double get _refundAllocatedDiscount {
    if (_subtotalOrig <= 0) return 0.0;
    if (_isFinishingAllItems) {
      return (_discountOrig - _discountPrevRef).clamp(0.0, double.infinity);
    }
    final ratio = _discountOrig / _subtotalOrig;
    final disc = _refundGrossSubtotal * ratio;
    final maxAllowed = (_discountOrig - _discountPrevRef).clamp(0.0, double.infinity);
    return double.parse(disc.clamp(0.0, maxAllowed).toStringAsFixed(2));
  }

  double get _refundNetTaxable {
    return (_refundGrossSubtotal - _refundAllocatedDiscount).clamp(0.0, double.infinity);
  }

  double get _refundAllocatedTax {
    if (_isFinishingAllItems) {
      return (_taxOrig - _taxPrevRef).clamp(0.0, double.infinity);
    }
    final tax = _refundNetTaxable * (_taxPct / 100);
    final maxAllowed = (_taxOrig - _taxPrevRef).clamp(0.0, double.infinity);
    return double.parse(tax.clamp(0.0, maxAllowed).toStringAsFixed(2));
  }

  double get _refundGrandTotal {
    if (_isFinishingAllItems) {
      return (_grandTotalOrig - _totalPrevRef).clamp(0.0, double.infinity);
    }
    final calc = _refundNetTaxable + _refundAllocatedTax;
    final maxAllowed = (_grandTotalOrig - _totalPrevRef).clamp(0.0, double.infinity);
    return double.parse(calc.clamp(0.0, maxAllowed).toStringAsFixed(2));
  }

  // ── SUBMIT REFUND ──────────────────────────────────────────────
  Future<void> _handleProcessRefund() async {
    if (_totalSelectedRefundUnits <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least 1 item to refund.'),
          backgroundColor: AppConstants.posRed,
        ),
      );
      return;
    }

    if (_selectedReason == 'Other' && _notesCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter notes explaining the refund reason.'),
          backgroundColor: AppConstants.posRed,
        ),
      );
      return;
    }

    // Confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.assignment_return_rounded, color: Color(0xFFF59E0B), size: 20),
            ),
            const SizedBox(width: 10),
            Text(
              'Confirm Refund',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to process a refund of ₹${_refundGrandTotal.toStringAsFixed(2)} '
          'for $_totalSelectedRefundUnits item(s) via $_selectedPaymentMethod?',
          style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(
              'Yes, Process Refund',
              style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isSubmitting = true);

    final orderId = AppConstants.parseInt(_orderData?['id']);
    final itemsPayload = <Map<String, dynamic>>[];

    _refundQuantities.forEach((itemId, qty) {
      if (qty > 0) {
        itemsPayload.add({
          'order_item_id': itemId,
          'refund_quantity': qty,
        });
      }
    });

    final res = await OrderService.instance.processRefund(
      orderId: orderId,
      refundType: _refundMode,
      items: itemsPayload,
      refundReason: _selectedReason,
      refundPaymentMethod: _selectedPaymentMethod,
      notes: _notesCtrl.text.trim().isNotEmpty ? _notesCtrl.text.trim() : null,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (res['success'] == true) {
      Navigator.pop(context, res);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message'] as String? ?? 'Refund failed. Please try again.'),
          backgroundColor: AppConstants.posRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderNum = widget.rawOrder['order_number'] as String? ?? 'ORD-0000';

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 780),
        child: _isLoading
            ? const SizedBox(
                height: 300,
                child: Center(
                  child: CircularProgressIndicator(color: AppConstants.posGreen),
                ),
              )
            : _errorMessage != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline_rounded, color: AppConstants.posRed, size: 48),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 18),
                        ElevatedButton(
                          onPressed: _loadOrderData,
                          style: ElevatedButton.styleFrom(backgroundColor: AppConstants.posGreen),
                          child: Text('Retry', style: GoogleFonts.inter(color: Colors.white)),
                        ),
                      ],
                    ),
                  )
                : _buildDialogContent(orderNum),
      ),
    );
  }

  Widget _buildDialogContent(String orderNum) {
    final remBalance = (_grandTotalOrig - _totalPrevRef).clamp(0.0, double.infinity);

    return Column(
      children: [
        // ── Header ──
        Container(
          padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.assignment_return_rounded, color: Color(0xFFF59E0B), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Process Refund — #$orderNum',
                      style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Original: ₹${_grandTotalOrig.toStringAsFixed(2)}  ·  '
                      'Already Refunded: ₹${_totalPrevRef.toStringAsFixed(2)}  ·  '
                      'Remaining: ₹${remBalance.toStringAsFixed(2)}',
                      style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),

        // ── Scrollable Body ──
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Mode Switch Tabs
                _buildModeSelector(),
                const SizedBox(height: 16),

                // 2. Items List Table
                Text(
                  'SELECT ITEMS TO REFUND',
                  style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF64748B), letterSpacing: 0.5),
                ),
                const SizedBox(height: 8),
                _buildItemsTable(),
                const SizedBox(height: 18),

                // 3. Reason & Payment Details
                _buildReasonAndPaymentSection(),
                const SizedBox(height: 18),

                // 4. Live Calculation Breakdown Card
                _buildLiveSummaryCard(),
              ],
            ),
          ),
        ),

        // ── Bottom Action Bar ──
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: Row(
            children: [
              TextButton(
                onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium, fontWeight: FontWeight.w600)),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: (_isSubmitting || _totalSelectedRefundUnits <= 0) ? null : _handleProcessRefund,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_circle_rounded, size: 18, color: Colors.white),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  disabledBackgroundColor: const Color(0xFFE2E8F0),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                label: Text(
                  _isSubmitting
                      ? 'Processing...'
                      : 'Process Refund (₹${_refundGrandTotal.toStringAsFixed(2)})',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── 1. MODE SELECTOR ──
  Widget _buildModeSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: _modeTab(
              title: 'Partial Refund',
              subtitle: 'Select specific products or quantities',
              mode: 'Partial',
              icon: Icons.tune_rounded,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _modeTab(
              title: 'Full Refund',
              subtitle: 'Refund all remaining products',
              mode: 'Full',
              icon: Icons.done_all_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeTab({
    required String title,
    required String subtitle,
    required String mode,
    required IconData icon,
  }) {
    final isSelected = _refundMode == mode;
    return InkWell(
      onTap: () => _onModeChanged(mode),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected
              ? [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 1)),
                ]
              : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFF64748B)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? AppConstants.posTextDark : const Color(0xFF64748B),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 2. ITEMS TABLE ──
  Widget _buildItemsTable() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Expanded(flex: 4, child: _tblHead('ITEM NAME')),
                Expanded(flex: 2, child: _tblHead('UNIT PRICE', alignRight: true)),
                Expanded(flex: 2, child: _tblHead('ORIG / PREV', alignCenter: true)),
                Expanded(flex: 2, child: _tblHead('AVAILABLE', alignCenter: true)),
                Expanded(flex: 3, child: _tblHead('REFUND QTY', alignCenter: true)),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),

          // Item rows
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _items.length,
            separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
            itemBuilder: (_, i) {
              final it = _items[i] as Map<String, dynamic>;
              return _buildItemRow(it);
            },
          ),
        ],
      ),
    );
  }

  Widget _tblHead(String label, {bool alignRight = false, bool alignCenter = false}) {
    TextAlign ta = TextAlign.left;
    if (alignRight) ta = TextAlign.right;
    if (alignCenter) ta = TextAlign.center;
    return Text(
      label,
      textAlign: ta,
      style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w800, color: const Color(0xFF64748B)),
    );
  }

  Widget _buildItemRow(Map<String, dynamic> it) {
    final id = AppConstants.parseInt(it['id']);
    final rawName = it['product_name'] as String? ?? 'Product';
    final price = AppConstants.parseDouble(it['price']);
    final origQty = AppConstants.parseInt(it['quantity'], 0);
    final refQty = AppConstants.parseInt(it['refunded_quantity'], 0);
    final remQty = AppConstants.parseInt(it['remaining_quantity'], 0);

    final currentSelected = _refundQuantities[id] ?? 0;
    final isFullyRefunded = remQty <= 0;

    final nameLines = rawName.split('\n');
    final mainName = nameLines.first;
    final subLines = nameLines.skip(1).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          // Item Name + Modifiers
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mainName,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isFullyRefunded ? const Color(0xFF94A3B8) : AppConstants.posTextDark,
                    decoration: isFullyRefunded ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (subLines.isNotEmpty)
                  ...subLines.map(
                    (s) => Text(
                      s,
                      style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF64748B)),
                    ),
                  ),
              ],
            ),
          ),

          // Unit Price
          Expanded(
            flex: 2,
            child: Text(
              '₹${price.toStringAsFixed(2)}',
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
            ),
          ),

          // Orig / Prev Ref
          Expanded(
            flex: 2,
            child: Text(
              '$origQty  /  $refQty',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)),
            ),
          ),

          // Available
          Expanded(
            flex: 2,
            child: Text(
              '$remQty',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isFullyRefunded ? const Color(0xFF94A3B8) : const Color(0xFF10B981),
              ),
            ),
          ),

          // Stepper: [-] [qty] [+]
          Expanded(
            flex: 3,
            child: isFullyRefunded
                ? Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Refunded',
                        style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: const Color(0xFF94A3B8)),
                      ),
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _qtyBtn(
                        icon: Icons.remove_rounded,
                        onTap: (_refundMode == 'Full' || currentSelected <= 0)
                            ? null
                            : () => _updateQuantity(id, -1, remQty),
                      ),
                      Container(
                        constraints: const BoxConstraints(minWidth: 32),
                        alignment: Alignment.center,
                        child: Text(
                          '$currentSelected',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: currentSelected > 0 ? const Color(0xFFF59E0B) : AppConstants.posTextDark,
                          ),
                        ),
                      ),
                      _qtyBtn(
                        icon: Icons.add_rounded,
                        onTap: (_refundMode == 'Full' || currentSelected >= remQty)
                            ? null
                            : () => _updateQuantity(id, 1, remQty),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _qtyBtn({required IconData icon, required VoidCallback? onTap}) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: enabled ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: enabled ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0)),
        ),
        child: Icon(icon, size: 14, color: enabled ? AppConstants.posTextDark : const Color(0xFFCBD5E1)),
      ),
    );
  }

  // ── 3. REASON & PAYMENT ──
  Widget _buildReasonAndPaymentSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Reason Dropdown
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'REFUND REASON *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF64748B), letterSpacing: 0.4),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedReason,
                        isExpanded: true,
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                        items: _presetReasons.map((r) {
                          return DropdownMenuItem<String>(
                            value: r,
                            child: Text(r, overflow: TextOverflow.ellipsis),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _selectedReason = val);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),

            // Refund Payment Method Dropdown
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'REFUND METHOD *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF64748B), letterSpacing: 0.4),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedPaymentMethod,
                        isExpanded: true,
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
                        items: _paymentMethods.map((m) {
                          return DropdownMenuItem<String>(
                            value: m,
                            child: Text(m),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _selectedPaymentMethod = val);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Staff Notes Input
        Text(
          'STAFF NOTES / REMARKS (OPTIONAL)',
          style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF64748B), letterSpacing: 0.4),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _notesCtrl,
          decoration: InputDecoration(
            hintText: 'e.g. Customer reported item was overcooked...',
            hintStyle: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF94A3B8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
          ),
          style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextDark),
        ),
      ],
    );
  }

  // ── 4. LIVE SUMMARY CARD ──
  Widget _buildLiveSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          _sumRow('Refund Gross Subtotal', _refundGrossSubtotal),
          if (_refundAllocatedDiscount > 0)
            _sumRow('Allocated Discount', _refundAllocatedDiscount, prefix: '- ', color: AppConstants.posRed),
          _sumRow('Net Taxable Refund', _refundNetTaxable),
          if (_refundAllocatedTax > 0)
            _sumRow(
              _taxPct > 0 ? 'Allocated GST (${_taxPct.toStringAsFixed(1)}%)' : 'Allocated GST',
              _refundAllocatedTax,
              prefix: '+ ',
              color: const Color(0xFF10B981),
            ),
          const Divider(height: 16, color: Color(0xFFE2E8F0)),
          Row(
            children: [
              Text(
                'TOTAL REFUND AMOUNT:',
                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: AppConstants.posTextDark),
              ),
              const Spacer(),
              Text(
                '₹${_refundGrandTotal.toStringAsFixed(2)}',
                style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: const Color(0xFFF59E0B)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sumRow(String label, double value, {String prefix = '', Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF64748B))),
          const Spacer(),
          Text(
            '$prefix₹${value.toStringAsFixed(2)}',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color ?? AppConstants.posTextDark,
            ),
          ),
        ],
      ),
    );
  }
}

