import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/category_model.dart';
import '../models/coupon_model.dart';
import '../models/product_model.dart';
import '../models/product_modifier_model.dart';
import '../services/barcode_cart_mixin.dart';
import '../services/settings_service.dart';
import '../state/product_catalog.dart';
import '../utils/cart_signature.dart';
import '../utils/order_pricing.dart';
import '../widgets/apply_coupon_dialog.dart';
import '../widgets/cart_line_total.dart';
import '../widgets/category_selector.dart';
import '../widgets/out_of_stock_overlay.dart';
import '../widgets/product_image.dart';
import '../widgets/product_search_bar.dart';
import '../services/order_service.dart';
import '../services/receipt_auto_print.dart';
import '../services/receipt_service.dart';
import '../models/receipt_model.dart';
import '../widgets/receipt_preview_dialog.dart';
import '../widgets/discount_dialog.dart';
import '../widgets/payment_method_dialog.dart';
import '../widgets/product_sync_required_dialog.dart';
import '../widgets/cash_float/register_closed_dialog.dart';
import '../widgets/customer_order_section.dart';
import '../widgets/smart_order_qr_dialog.dart';

// ══════════════════════════════════════════════════════
//  CART ITEM MODEL
// ══════════════════════════════════════════════════════

class _CartItem {
  final ProductModel product;
  int quantity;
  double customPrice;
  List<ProductModifierModel> selectedModifiers;

  _CartItem({
    required this.product,
    int quantity = 1,
    double? customPrice,
    List<ProductModifierModel>? selectedModifiers,
  }) : quantity = quantity,
       selectedModifiers = selectedModifiers ?? [],
       customPrice =
           customPrice ??
           (product.isCombo
               ? product.price
               : (product.price +
                     (selectedModifiers ?? []).fold(
                       0.0,
                       (sum, m) => sum + m.price,
                     )));

  double get unitPrice => customPrice;
  double get total => unitPrice * quantity;

  /// Identity used to decide whether adding a product tops up an existing line
  /// or starts a new one.
  ///
  /// Product alone is not enough: the same pizza with different extras is two
  /// different things to the kitchen. Price is in the key too, so a line whose
  /// total was manually overridden is never silently merged back into one at
  /// the standard price. A combo's contents come from the product, so its id
  /// already covers them.
  String get signature => cartSignature(product, selectedModifiers, unitPrice);
}

// ══════════════════════════════════════════════════════
//  QUICK SALE SCREEN
// ══════════════════════════════════════════════════════

class QuickSaleScreen extends StatefulWidget {
  const QuickSaleScreen({super.key});

  @override
  State<QuickSaleScreen> createState() => _QuickSaleScreenState();
}

class _QuickSaleScreenState extends State<QuickSaleScreen>
    with BarcodeScanCartMixin<QuickSaleScreen> {
  /// The menu comes from the shared catalogue, not from this screen.
  ///
  /// This used to hold `_allProducts` and fetch them in `initState`, which is
  /// why moving to Dine-In and back re-downloaded the whole thing. Now the
  /// screen subscribes and draws whatever the catalogue currently holds.
  final ProductCatalog _catalog = ProductCatalog.instance;

  /// Tax and column count, which are this screen's own settings rather than
  /// catalogue data. Tracked separately so a slow settings read cannot hold the
  /// products back, and a catalogue refresh cannot re-trigger a settings read.
  bool _settingsLoaded = false;

  String _selectedCategoryName = kAllCategories;
  final List<_CartItem> _cart = [];
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  List<CategoryModel> get _categories => _catalog.categories;

  // Configurable Grid Columns (3, 4, 5, 6, 7 per row)
  int _gridColumns = 4;
  bool _showProductImages = true;
  bool _showPrintQrInCart = true;

  // Order session number for Quick Sale
  String? _currentOrderNumber;

  void _ensureOrderNumber() {
    if (_currentOrderNumber == null) {
      final millis = DateTime.now().millisecondsSinceEpoch.toString();
      _currentOrderNumber = 'QS-${millis.substring(millis.length - 6)}';
    }
  }

  // Discount
  String _discountType = 'none'; // 'none' | 'fixed' | 'percentage'
  double _discountValue = 0.0;

  // Coupon (only one coupon applied per order initially)
  CouponModel? _appliedCoupon;

  // Customer Details (Walk-in by default)
  int? _customerId;
  String? _customerName;
  String? _customerPhone;
  double? _customerCredits;
  int? _customerPoints;

  // Tax from settings
  double _taxPercentage = 5.0;

  // Round-Off from settings
  bool _roundOffEnabled = true;
  String _roundOffType = 'Round Up';
  double _roundOffValue = 0.05;

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_onCatalogChanged);
    SettingsService.instance.syncRevision.addListener(_onSettingsSynced);
    // Cache-first, and a no-op once the catalogue is loaded. Navigating here
    // from Dine-In issues no request at all.
    _catalog.ensureLoaded();
    _loadScreenSettings();
    startBarcodeScanning();
  }

  void _onSettingsSynced() {
    _loadScreenSettings();
  }

  @override
  void dispose() {
    _catalog.removeListener(_onCatalogChanged);
    SettingsService.instance.syncRevision.removeListener(_onSettingsSynced);
    stopBarcodeScanning();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onCatalogChanged() {
    if (mounted) setState(() {});
  }

  // ── BARCODE SCANNING ────────────────────────────────
  //
  // Quick Sale has no "open the cart" step, so every scan is actionable and
  // `canAcceptScan` keeps its default.

  /// Routed through the same handler a tap on a product card uses, so a
  /// scanned dish with modifiers still opens the modifier popup and a second
  /// scan of the same item raises the quantity on the existing line.
  @override
  void addScannedProductToCart(ProductModel product) =>
      _onProductCardTapped(product);

  @override
  TextEditingController? get scanSearchController => _searchCtrl;

  @override
  void onScanSearchQueryChanged(String query) {
    if (!mounted) return;
    setState(() => _searchQuery = query);
  }

  @override
  void showScanMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? AppConstants.posRed : AppConstants.posGreenDark,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _loadScreenSettings() async {
    final tax = await SettingsService.instance.getTaxPercentage();
    final roundOff = await SettingsService.instance.getRoundOffSettings();
    final cols = await SettingsService.instance.getProductGridColumns();
    final showImages = await SettingsService.instance.getShowProductImages();
    final showQr = await SettingsService.instance.getShowPrintQrInCart();

    if (!mounted) return;

    setState(() {
      _taxPercentage = tax;
      _roundOffEnabled = roundOff.enabled;
      _roundOffType = roundOff.type;
      _roundOffValue = roundOff.value;
      _gridColumns = cols;
      _showProductImages = showImages;
      _showPrintQrInCart = showQr;
      _settingsLoaded = true;
    });
  }

  // ── COMPUTED TOTALS ──────────────────────────────────────────

  /// Filtering happens against the shared catalogue's in-memory index, never
  /// over the network — a shop with 5,000 products would otherwise pay a round
  /// trip per keystroke.
  List<ProductModel> get _filteredProducts => _catalog.filter(
    categoryName: _selectedCategoryName,
    query: _searchQuery,
  );

  double get _subtotal => _cart.fold(0.0, (s, i) => s + i.total);

  int get _totalQuantity => _cart.fold(0, (s, i) => s + i.quantity);

  OrderPricingBreakdown get _pricing => OrderPricing.computeTotals(
    subtotal: _subtotal,
    normalDiscountType: _discountType,
    normalDiscountValue: _discountValue,
    taxPercentage: _taxPercentage,
    coupon: _appliedCoupon,
    roundOffEnabled: _roundOffEnabled,
    roundOffType: _roundOffType,
    roundOffValue: _roundOffValue,
  );

  double get _discountAmount => _pricing.normalDiscountAmount;

  double get _couponDiscountAmount => _pricing.couponDiscountAmount;

  double get _taxableSubtotal => _pricing.taxableSubtotal;

  double get _taxAmount => _pricing.taxAmount;

  double get _totalIncludingGst => _pricing.totalIncludingGst;

  double get _grandTotal => _pricing.grandTotal;

  // ── COUPON REVALIDATION & ACTIONS ───────────────────────────

  bool _revalidateAppliedCoupon({bool showPopupOnInvalid = true}) {
    final coupon = _appliedCoupon;
    if (coupon == null) return true;
    if (_cart.isEmpty) {
      setState(() => _appliedCoupon = null);
      return true;
    }

    final check = OrderPricing.validateCouponLocally(
      coupon: coupon,
      subtotal: _subtotal,
      totalQuantity: _totalQuantity,
      normalDiscountType: _discountType,
      normalDiscountValue: _discountValue,
      taxPercentage: _taxPercentage,
    );
    if (check.ok) return true;

    setState(() => _appliedCoupon = null);
    if (showPopupOnInvalid && mounted) {
      showCouponValidationPopup(
        context,
        title: check.title,
        message: check.message,
      );
    }
    return false;
  }

  Future<void> _openApplyCouponDialog() async {
    if (_cart.isEmpty) return;
    final chosen = await showApplyCouponDialog(
      context,
      subtotal: _subtotal,
      totalQuantity: _totalQuantity,
      normalDiscountType: _discountType,
      normalDiscountValue: _discountValue,
      normalDiscountAmount: _discountAmount,
      taxPercentage: _taxPercentage,
      currentlyAppliedCoupon: _appliedCoupon,
      onRemoveCoupon: _appliedCoupon == null ? null : _removeCoupon,
    );
    if (chosen != null && mounted) {
      setState(() => _appliedCoupon = chosen);
    }
  }

  void _removeCoupon() {
    if (_appliedCoupon == null) return;
    setState(() => _appliedCoupon = null);
  }

  // ── CART OPERATIONS ─────────────────────────────────────────

  void _onProductCardTapped(ProductModel product) {
    if (product.isModifier) {
      _openModifierCustomizationPopup(product);
    } else if (product.isCombo) {
      _openComboPopup(product);
    } else {
      _addToCart(product);
    }
  }

  void _addToCart(
    ProductModel product, [
    List<ProductModifierModel>? chosenModifiers,
    int quantity = 1,
  ]) {
    _ensureOrderNumber();
    // The overlay already blocks the tap; this is the guarantee. Quantity
    // steppers on a cart line and the modifier popup both land here too, so a
    // dish that sells out while an order is open cannot be topped up.
    if (!product.isSellable) return;
    if (product.trackStock) {
      final currentInCart = _getQty(product.id);
      final maxAvailable = product.stock ?? 0;
      if (currentInCart + quantity > maxAvailable) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cannot add more "${product.name}". Only $maxAvailable available in stock ($currentInCart already in cart).',
            ),
            backgroundColor: Colors.red.shade700,
            duration: const Duration(seconds: 2),
          ),
        );
        return;
      }
    }
    setState(() {
      // Build the line this tap would create, then look for one that already
      // matches it. Comparing signatures rather than product ids is what keeps
      // a second "Combo A + Extra cheese" from becoming its own row: the old
      // check only topped up `isNormal` products, so every combo and every
      // modifier product appended a fresh line of quantity 1.
      final incoming = _CartItem(
        product: product,
        quantity: quantity,
        selectedModifiers:
            chosenModifiers ??
            (product.isModifier ? List.from(product.modifiers) : []),
      );

      final idx = _cart.indexWhere((c) => c.signature == incoming.signature);
      if (idx >= 0) {
        _cart[idx].quantity += quantity;
      } else {
        _cart.add(incoming);
      }
    });
    _revalidateAppliedCoupon();
  }

  /// Tops up one cart line.
  ///
  /// Line-based, not product-based: with two configurations of the same product
  /// in the cart, "+" on the second row must grow that row rather than the
  /// first one — or add a third row at the default configuration.
  void _incrementLine(_CartItem item) {
    if (!item.product.isSellable) return;
    if (item.product.trackStock) {
      final currentInCart = _getQty(item.product.id);
      final maxAvailable = item.product.stock ?? 0;
      if (currentInCart + 1 > maxAvailable) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cannot add more "${item.product.name}". Only $maxAvailable available in stock.',
            ),
            backgroundColor: Colors.red.shade700,
            duration: const Duration(seconds: 2),
          ),
        );
        return;
      }
    }
    setState(() => item.quantity++);
    _revalidateAppliedCoupon();
  }

  void _decrementLine(_CartItem item) {
    setState(() {
      if (item.quantity > 1) {
        item.quantity--;
      } else {
        _cart.remove(item);
      }
    });
    _revalidateAppliedCoupon();
  }

  void _removeLine(_CartItem item) {
    setState(() => _cart.remove(item));
    _revalidateAppliedCoupon();
  }

  /// Quantity badge on a product card: the total across every configuration of
  /// that product, since the card represents the product, not one cart line.
  int _getQty(int id) =>
      _cart.where((i) => i.product.id == id).fold(0, (s, i) => s + i.quantity);

  // ── MODIFIER CUSTOMIZATION POPUP ──
  void _openModifierCustomizationPopup(ProductModel product) {
    // Track quantity per modifier name (default 1 for all modifiers)
    final Map<String, int> modQuantities = {
      for (var m in product.modifiers) m.name: 1,
    };

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setPopupState) {
          // Compute total price live: Base price + SUM(mod.price * modQuantity)
          double modTotal = 0.0;
          for (var mod in product.modifiers) {
            final qty = modQuantities[mod.name] ?? 0;
            modTotal += mod.price * qty;
          }
          final double totalPrice = product.price + modTotal;

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            contentPadding: const EdgeInsets.all(24),
            title: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3E8FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.tune_rounded,
                    color: Color(0xFF8B5CF6),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Customize ${product.name}',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      Text(
                        'Adjust modifier quantities below:',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BASE PRICE: ${formatCurrency(product.price)}',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.posTextMedium,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: Column(
                        children: product.modifiers.map((mod) {
                          final currentQty = modQuantities[mod.name] ?? 0;
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 6,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        mod.name,
                                        style: GoogleFonts.inter(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.black,
                                        ),
                                      ),
                                      Text(
                                        '+${formatCurrency(mod.price)} each',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: const Color(0xFF8B5CF6),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    InkWell(
                                      onTap: () {
                                        setPopupState(() {
                                          if (currentQty > 0) {
                                            modQuantities[mod.name] =
                                                currentQty - 1;
                                          }
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF3F4F6),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFE5E7EB),
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.remove,
                                          size: 16,
                                          color: AppConstants.posTextDark,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 36,
                                      alignment: Alignment.center,
                                      child: Text(
                                        '$currentQty',
                                        style: GoogleFonts.inter(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: currentQty > 0
                                              ? const Color(0xFF8B5CF6)
                                              : AppConstants.posTextMedium,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () {
                                        setPopupState(() {
                                          modQuantities[mod.name] =
                                              currentQty + 1;
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF3E8FF),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFC4B5FD),
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.add,
                                          size: 16,
                                          color: Color(0xFF8B5CF6),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const Divider(height: 24, color: Color(0xFFF0F0F0)),
                  Row(
                    children: [
                      Text(
                        'Total Price:',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        formatCurrency(totalPrice),
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posGreen,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(color: AppConstants.posTextMedium),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  // Build selected modifiers list based on quantities
                  final List<ProductModifierModel> finalSelectedMods = [];
                  for (var mod in product.modifiers) {
                    final qty = modQuantities[mod.name] ?? 0;
                    for (int i = 0; i < qty; i++) {
                      finalSelectedMods.add(mod);
                    }
                  }
                  _addToCart(product, finalSelectedMods);
                },
                icon: const Icon(
                  Icons.add_shopping_cart_rounded,
                  size: 18,
                  color: Colors.white,
                ),
                label: Text(
                  'Add to Cart',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openComboPopup(ProductModel product) {
    int comboQuantity = 1;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setPopupState) {
          final double totalPrice = product.price * comboQuantity;

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            contentPadding: const EdgeInsets.all(24),
            title: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF59E0B), width: 1.2),
                  ),
                  child: const Icon(
                    Icons.fastfood_rounded,
                    color: Color(0xFFD97706),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      Text(
                        'Combo Package (${product.comboItems.length} items included)',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFFB45309),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'COMBO PRICE PER UNIT',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      Text(
                        formatCurrency(product.price),
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'INCLUDED PRODUCTS (VIEW ONLY)',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.posTextMedium,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 220),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: product.comboItems.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: Text(
                                'No specific sub-items listed for this combo bundle.',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: AppConstants.posTextMedium,
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            itemCount: product.comboItems.length,
                            separatorBuilder: (_, __) => const Divider(
                              height: 1,
                              color: Color(0xFFE5E7EB),
                            ),
                            itemBuilder: (context, idx) {
                              final item = product.comboItems[idx];
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '${idx + 1}',
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppConstants.posTextDark,
                                        ),
                                      ),
                                    ),
                                    if (item.price > 0)
                                      Text(
                                        formatCurrency(item.price),
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: AppConstants.posTextMedium,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 16),
                  // Entire Combo Quantity Stepper
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFFDE68A),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Combo Quantity',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF92400E),
                                ),
                              ),
                              Text(
                                'Increase/decrease the whole combo package',
                                style: GoogleFonts.inter(
                                  fontSize: 10.5,
                                  color: const Color(0xFFB45309),
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: comboQuantity > 1
                              ? () => setPopupState(() => comboQuantity--)
                              : null,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: comboQuantity > 1
                                  ? Colors.white
                                  : const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: comboQuantity > 1
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Icon(
                              Icons.remove,
                              size: 16,
                              color: comboQuantity > 1
                                  ? const Color(0xFFD97706)
                                  : AppConstants.posTextLight,
                            ),
                          ),
                        ),
                        Container(
                          width: 44,
                          alignment: Alignment.center,
                          child: Text(
                            '$comboQuantity',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF92400E),
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () => setPopupState(() => comboQuantity++),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.add,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 24, color: Color(0xFFF0F0F0)),
                  Row(
                    children: [
                      Text(
                        'Total Combo Price:',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posTextDark,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        formatCurrency(totalPrice),
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posGreen,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(color: AppConstants.posTextMedium),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _addToCart(product, null, comboQuantity);
                },
                icon: const Icon(
                  Icons.add_shopping_cart_rounded,
                  size: 18,
                  color: Colors.white,
                ),
                label: Text(
                  'Add $comboQuantity Combo to Cart',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ══════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════

  /// No top bar: the screen opens straight onto the menu section — category
  /// filter, search, category tabs, product grid — with the cart alongside.
  @override
  Widget build(BuildContext context) {
    // Only a genuinely empty screen gets the spinner. A Refresh running over a
    // catalogue that is already here leaves the menu on screen and shows its
    // progress in the header button instead.
    if (!_settingsLoaded || _catalog.isInitialLoading) {
      return Container(
        color: AppConstants.posBackground,
        child: const Center(
          child: CircularProgressIndicator(color: AppConstants.posGreen),
        ),
      );
    }

    return Row(
      children: [
        // Menu section: 75% width.
        Expanded(
          flex: 60,
          child: Container(
            color: AppConstants.posBackground,
            child: Column(
              children: [
                _buildSearchBar(),
                _buildCategorySection(),
                Expanded(child: _buildProductGrid()),
              ],
            ),
          ),
        ),
        // Cart section: 35% width.
        Expanded(
          flex: 40,
          child: _buildCartPanel(),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════
  //  SEARCH BAR — category dropdown + product search
  // ══════════════════════════════════════════════════

  /// Belongs to the menu section, not the page: it sits inside the product
  /// column so it never spans across the cart panel.
  Widget _buildSearchBar() {
    return ProductSearchBar(
      categories: _categories,
      selectedCategory: _selectedCategoryName,
      productCounts: _categoryCounts,
      onCategorySelected: (name) =>
          setState(() => _selectedCategoryName = name),
      controller: _searchCtrl,
      query: _searchQuery,
      onQueryChanged: (val) => setState(() => _searchQuery = val),
    );
  }

  // ── Category tabs ────────────────────────────────────────────

  Widget _buildCategorySection() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: CategoryCardsRow(
        categories: _categories,
        selected: _selectedCategoryName,
        productCounts: _categoryCounts,
        onSelected: (name) => setState(() => _selectedCategoryName = name),
      ),
    );
  }

  // ══════════════════════════════════════════════════
  //  PRODUCT GRID
  // ══════════════════════════════════════════════════

  /// Minimum tile width allowing up to 6 products per row on tablet screens.
  static const double _minTileWidthWithImages = 115;
  static const double _minTileWidthNoImages = 110;

  /// Product count per category name, for the dropdown's badges. Precomputed
  /// by the catalogue rather than recounted here on every frame.
  Map<String, int> get _categoryCounts => _catalog.categoryCounts;

  /// The configured column count, capped so tiles stay legible when the
  /// product area is narrow (small window, or the cart panel taking its share).
  int _effectiveColumns(double availableWidth) {
    final minWidth = _showProductImages ? _minTileWidthWithImages : _minTileWidthNoImages;
    final fits = ((availableWidth - 32) / minWidth).floor();
    return fits.clamp(1, _gridColumns);
  }

  Widget _buildProductGrid() {
    final products = _filteredProducts;
    if (products.isEmpty) {
      // An empty catalogue plus an error is a load that failed, not a shop with
      // nothing to sell. Saying "No products found" to a cashier whose network
      // is down sends them looking for the wrong problem.
      final failed = _catalog.products.isEmpty && _catalog.lastError != null;

      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              failed ? Icons.cloud_off_rounded : Icons.search_off_rounded,
              size: 48,
              color: const Color(0xFF9CA3AF),
            ),
            const SizedBox(height: 12),
            Text(
              failed ? 'Could not load products' : 'No products found',
              style: GoogleFonts.inter(
                fontSize: 15,
                color: AppConstants.posTextLight,
              ),
            ),
            if (failed) ...[
              const SizedBox(height: 6),
              Text(
                'Use Refresh in the header to try again.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: AppConstants.posTextLight,
                ),
              ),
            ],
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = _effectiveColumns(constraints.maxWidth);
        const double crossSpacing = 10.0;
        const double mainSpacing = 10.0;
        const double paddingTotal = 32.0; // 16px on left & right
        final double colWidth =
            (constraints.maxWidth - paddingTotal - ((cols - 1) * crossSpacing)) / cols;

        // When images are enabled:
        // Image is a 1:1 square of height colWidth.
        // Text area below receives dedicated vertical space so names and prices
        // are never clipped or hidden.
        // When images are disabled:
        // Maintains a 1:1 square aspect ratio (colWidth x colWidth) with clean vertical space.
        final double cardHeight = _showProductImages ? (colWidth + 68.0) : colWidth;
        final double childAspectRatio = colWidth / cardHeight;

        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            childAspectRatio: childAspectRatio,
            crossAxisSpacing: crossSpacing,
            mainAxisSpacing: mainSpacing,
          ),
          itemCount: products.length,
          itemBuilder: (_, i) => _buildProductCard(products[i]),
        );
      },
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final qty = _getQty(product.id);
    final inCart = qty > 0;

    final Color cardBg = inCart
        ? Colors.white
        : product.isCombo
            ? const Color(0xFFFFFBEB)
            : product.isModifier
                ? const Color(0xFFFAF5FF)
                : Colors.white;

    final Color borderColor = inCart
        ? AppConstants.posGreen
        : product.isCombo
            ? const Color(0xFFF59E0B)
            : product.isModifier
                ? const Color(0xFF8B5CF6)
                : const Color(0xFFE5E7EB);

    final double borderWidth = (inCart || product.isCombo || product.isModifier) ? 2.0 : 1.0;

    return OutOfStockOverlay(
      isOutOfStock: product.isOutOfStock,
      child: GestureDetector(
        onTap: () => _onProductCardTapped(product),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: borderWidth,
            ),
            boxShadow: [
              BoxShadow(
                color: inCart
                    ? AppConstants.posGreen.withValues(alpha: 0.15)
                    : product.isCombo
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.08)
                        : product.isModifier
                            ? const Color(0xFF8B5CF6).withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.04),
                blurRadius: inCart ? 8 : 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: _showProductImages
              ? _buildProductCardWithImage(product, qty, inCart)
              : _buildProductCardNoImage(product, qty, inCart),
        ),
      ),
    );
  }

  Widget _buildProductCardWithImage(ProductModel product, int qty, bool inCart) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1:1 Square Product Image area
        AspectRatio(
          aspectRatio: 1.0,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                decoration: const BoxDecoration(
                  color: Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(11),
                  ),
                ),
                child: product.imageUrl != null && product.imageUrl!.isNotEmpty
                    ? ProductImage(
                        product: product,
                        fit: BoxFit.cover,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(11),
                        ),
                        fallback: _emojiFallback(product.name),
                      )
                    : _emojiFallback(product.name),
              ),
              if (product.isModifier || product.isCombo)
                Positioned(
                  top: 5,
                  left: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: product.isModifier
                          ? const Color(0xFF8B5CF6)
                          : const Color(0xFFF59E0B),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      product.isModifier ? 'Modifier' : 'Combo',
                      style: GoogleFonts.inter(
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              if (inCart)
                Positioned(
                  top: 5,
                  right: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppConstants.posGreen,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$qty',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Product name and price below image
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  product.name,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                    height: 1.15,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatCurrency(product.price),
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.posGreen,
                      ),
                    ),
                    if (product.trackStock)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: (product.stock ?? 0) <= 5
                              ? const Color(0xFFFEE2E2)
                              : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${product.stock ?? 0} left',
                          style: GoogleFonts.inter(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: (product.stock ?? 0) <= 5
                                ? Colors.red.shade700
                                : AppConstants.posTextLight,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProductCardNoImage(ProductModel product, int qty, bool inCart) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top Row: Badges & in-cart indicator
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (product.isModifier || product.isCombo)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: product.isModifier
                        ? const Color(0xFF8B5CF6).withValues(alpha: 0.15)
                        : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    product.isModifier ? 'Modifier' : 'Combo',
                    style: GoogleFonts.inter(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: product.isModifier
                          ? const Color(0xFF8B5CF6)
                          : const Color(0xFFD97706),
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
              if (inCart)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: AppConstants.posGreen,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$qty',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),

          // Center: Product Name (allows multiple lines cleanly without clipping)
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                product.name,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextDark,
                  height: 1.25,
                ),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),

          // Bottom Row: Price & Stock
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatCurrency(product.price),
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.posGreen,
                ),
              ),
              if (product.trackStock)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (product.stock ?? 0) <= 5
                        ? const Color(0xFFFEE2E2)
                        : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${product.stock ?? 0} left',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: (product.stock ?? 0) <= 5
                          ? Colors.red.shade700
                          : AppConstants.posTextMedium,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emojiFallback(String name) {
    final n = name.toLowerCase();
    String emoji = '🍽️';
    if (n.contains('burger')) emoji = '🍔';
    if (n.contains('juice') || n.contains('drink') || n.contains('cola'))
      emoji = '🧃';
    if (n.contains('fries') || n.contains('fry')) emoji = '🍟';
    if (n.contains('combo') || n.contains('meal')) emoji = '🍱';
    if (n.contains('salad')) emoji = '🥗';
    if (n.contains('soup')) emoji = '🍜';
    if (n.contains('pasta')) emoji = '🍝';
    if (n.contains('taco')) emoji = '🌮';
    if (n.contains('sushi')) emoji = '🍣';
    return Center(child: Text(emoji, style: const TextStyle(fontSize: 38)));
  }

  // ══════════════════════════════════════════════════
  //  CART PANEL
  // ══════════════════════════════════════════════════

  void _showTakeawayQrDialog() async {
    final bizId = await SettingsService.resolveCurrentBusinessId();
    final baseUrl = await SettingsService.instance.getSmartOrderingBaseUrl();
    final defaultUrl = SettingsService.buildSmartOrderingUrl(
      baseUrl: baseUrl,
      mode: 'takeaway',
      businessId: bizId,
    );

    if (!mounted) return;
    SmartOrderQrDialog.show(
      context: context,
      title: 'Takeaway · Smart Ordering QR',
      subtitle: 'Scan to place online takeaway orders',
      fetchQr: () => SettingsService.instance.getSmartOrderQR(mode: 'takeaway', businessId: bizId),
      defaultUrl: defaultUrl,
      placardTitle: 'TAKEAWAY ORDER',
      placardSubtitle: 'Scan with your phone camera to order online',
      placardType: 'SMART ORDERING TAKEAWAY PLACARD',
      fileNamePrefix: 'takeaway-qr',
    );
  }

  Future<void> _voidQuickSaleOrder() async {
    if (_cart.isEmpty) return;

    final orderNumber = _currentOrderNumber ??
        'QS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        actionsPadding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppConstants.posRed.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.remove_shopping_cart_rounded, color: AppConstants.posRed, size: 22),
            ),
            const SizedBox(width: 12),
            Text(
              'Void Order',
              style: GoogleFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w700,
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
              'Are you sure you want to void this Quick Sale order?',
              style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  Text(
                    'Order Number: ',
                    style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                  ),
                  Text(
                    orderNumber,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.posRed,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'All items in this cart and any applied discounts or customer info will be cleared. This cannot be undone.',
              style: GoogleFonts.inter(fontSize: 12.5, color: AppConstants.posTextMedium),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppConstants.posBorderMedium),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppConstants.posTextDark),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posRed,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              elevation: 0,
            ),
            child: Text(
              'Void Order',
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    // Snapshot voided items before clearing cart
    final itemsToVoid = List<_CartItem>.from(_cart);
    final customerName = _customerName;
    final customerPhone = _customerPhone;

    // 1. Print void ticket for removed products
    if (itemsToVoid.isNotEmpty) {
      final receiptItems = <ReceiptItem>[];
      for (var i = 0; i < itemsToVoid.length; i++) {
        final item = itemsToVoid[i];
        receiptItems.add(
          ReceiptItem(
            cartItemId: i,
            productId: item.product.id,
            categoryId: item.product.categoryId,
            name: item.product.name,
            quantity: item.quantity,
            lineTotal: item.total,
            selectedModifiers: item.selectedModifiers
                .map((m) => ReceiptSubItem(id: m.id ?? 0, name: m.name))
                .toList(),
            comboItems: item.product.comboItems
                .map((c) => ReceiptSubItem(id: c.id, name: c.name))
                .toList(),
          ),
        );
      }

      unawaited(ReceiptService.printVoidOrder(
        orderNumber: orderNumber,
        orderType: 'QuickSale',
        customerName: customerName,
        customerPhone: customerPhone,
        voidedItems: receiptItems,
      ));
    }

    // 2. Clear cart state
    setState(() {
      _cart.clear();
      _discountType = 'none';
      _discountValue = 0.0;
      _appliedCoupon = null;
      _customerId = null;
      _customerName = null;
      _customerPhone = null;
      _customerCredits = null;
      _customerPoints = null;
      _currentOrderNumber = null;
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Order #$orderNumber has been voided.'),
          backgroundColor: AppConstants.posRed,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Widget _buildCartPanel() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: Color(0xFFF0F0F0))),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppConstants.posGreenLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.point_of_sale_rounded,
                    size: 18,
                    color: AppConstants.posGreen,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Quick Sale Cart',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppConstants.posTextDark,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Spacer(),
                if (_showPrintQrInCart)
                  Tooltip(
                    message: 'Print Takeaway QR Code',
                    child: InkWell(
                      onTap: _showTakeawayQrDialog,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppConstants.posBorderMedium),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          size: 18,
                          color: AppConstants.posGreenDark,
                        ),
                      ),
                    ),
                  ),
                if (_cart.isNotEmpty) ...[
                  if (_showPrintQrInCart) const SizedBox(width: 8),
                  InkWell(
                    onTap: _voidQuickSaleOrder,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.delete_sweep_rounded, size: 15, color: AppConstants.posRed),
                          const SizedBox(width: 4),
                          Text(
                            'Void',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppConstants.posRed,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),

          // Cart items list
          Expanded(
            child: _cart.isEmpty
                ? _buildEmptyCart()
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Color(0xFFF8F8F8)),
                    itemBuilder: (_, i) => _buildCartItem(_cart[i]),
                  ),
          ),

          // Totals + Discount + Coupon + Place Order
          const Divider(height: 1, color: Color(0xFFF0F0F0)),
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                children: [
                  // formatCurrency throughout: the line totals above use it, so
                  // the summary has to agree or one panel shows two currencies.
                  _totalRow('Sub Total', formatCurrency(_subtotal)),
                  if (_discountAmount > 0) ...[
                    const SizedBox(height: 5),
                    _totalRow(
                      'Discount (${_discountType == 'fixed' ? '₹' : ''}${_discountValue.toStringAsFixed(1)}${_discountType == 'percentage' ? '%' : ''})',
                      '-${formatCurrency(_discountAmount)}',
                      textColor: AppConstants.posRed,
                    ),
                  ],
                  if (_appliedCoupon != null && _pricing.isBeforeGst) ...[
                    const SizedBox(height: 5),
                    _totalRow(
                      'Coupon (${_appliedCoupon!.couponType} · ${_appliedCoupon!.couponCode})',
                      '-${formatCurrency(_couponDiscountAmount)}',
                      textColor: AppConstants.posRed,
                    ),
                  ],
                  if (_discountAmount > 0 ||
                      (_appliedCoupon != null && _pricing.isBeforeGst)) ...[
                    const SizedBox(height: 5),
                    _totalRow(
                      'Taxable Subtotal',
                      formatCurrency(_taxableSubtotal),
                    ),
                  ],
                  const SizedBox(height: 5),
                  _totalRow(
                    'Tax (${_taxPercentage.toStringAsFixed(1)}%)',
                    formatCurrency(_taxAmount),
                  ),
                  if (_appliedCoupon != null && _pricing.isAfterGst) ...[
                    const SizedBox(height: 5),
                    _totalRow(
                      'Total Including GST',
                      formatCurrency(_totalIncludingGst),
                    ),
                    const SizedBox(height: 5),
                    _totalRow(
                      'Coupon (${_appliedCoupon!.couponType} · ${_appliedCoupon!.couponCode})',
                      '-${formatCurrency(_couponDiscountAmount)}',
                      textColor: AppConstants.posRed,
                    ),
                  ],
                  if (_pricing.hasRoundOff) ...[
                    const SizedBox(height: 5),
                    _totalRow(
                      'Total',
                      formatCurrency(_pricing.originalAmount),
                    ),
                    const SizedBox(height: 5),
                    _totalRow(
                      'Round-Off ($_roundOffType)',
                      _pricing.roundOffAmount > 0
                          ? '+${formatCurrency(_pricing.roundOffAmount)}'
                          : '-${formatCurrency(_pricing.roundOffAmount.abs())}',
                      textColor: _pricing.roundOffAmount > 0
                          ? AppConstants.posGreenDark
                          : AppConstants.posRed,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: _DashedDivider(),
                    ),
                    _totalRow(
                      'Payable Amount',
                      formatCurrency(_pricing.payableAmount),
                      isTotal: true,
                    ),
                  ] else ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: _DashedDivider(),
                    ),
                    _totalRow(
                      'Grand Total',
                      formatCurrency(_grandTotal),
                      isTotal: true,
                    ),
                  ],
                  if (_appliedCoupon != null) ...[
                    const SizedBox(height: 10),
                    _buildAppliedCouponBanner(
                      coupon: _appliedCoupon!,
                      onRemove: _removeCoupon,
                    ),
                  ],
                  const SizedBox(height: 10),

                  // Discount + Apply Coupon buttons
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: _openDiscountDialog,
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.local_offer_outlined,
                                  size: 17,
                                  color: AppConstants.posGreen,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _discountType != 'none'
                                        ? 'Discount: ${_discountType == 'fixed' ? '₹' : ''}${_discountValue.toStringAsFixed(1)}${_discountType == 'percentage' ? '%' : ''}'
                                        : 'Add Discount',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppConstants.posTextDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          onTap: _openApplyCouponDialog,
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: _appliedCoupon != null
                                  ? AppConstants.posGreenLight
                                  : const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _appliedCoupon != null
                                    ? AppConstants.posGreen
                                    : const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.confirmation_number_outlined,
                                  size: 17,
                                  color: AppConstants.posGreen,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    _appliedCoupon != null
                                        ? 'Change Coupon'
                                        : 'Apply Coupon',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: _appliedCoupon != null
                                          ? AppConstants.posGreenDark
                                          : AppConstants.posTextDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Customer details section (Dotted Divider, Add Customer / Customer Details button, Customer Info / Walk-in)
                  CustomerOrderSection(
                    customerId: _customerId,
                    customerName: _customerName,
                    customerPhone: _customerPhone,
                    customerCredits: _customerCredits,
                    customerPoints: _customerPoints,
                    onCustomerChanged: (result) {
                      setState(() {
                        if (result.isRemoved) {
                          _customerId = null;
                          _customerName = null;
                          _customerPhone = null;
                          _customerCredits = null;
                          _customerPoints = null;
                        } else {
                          _customerId = result.id;
                          _customerName = result.name;
                          _customerPhone = result.phone;
                          _customerCredits = result.credits;
                          _customerPoints = result.points;
                        }
                      });
                    },
                  ),
                  // Place Order button (hidden only when cart is empty)
                  if (_cart.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    GestureDetector(
                      onTap: _handlePlaceOrder,
                      child: Container(
                        width: double.infinity,
                        height: 50,
                        decoration: BoxDecoration(
                          color: AppConstants.posGreen,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: AppConstants.posGreen.withValues(alpha: 0.3),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            'Place Order',
                            style: GoogleFonts.inter(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyCart() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFFF5F5F5),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.shopping_bag_outlined,
              size: 32,
              color: Color(0xFF9CA3AF),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Your cart is empty',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppConstants.posTextDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap any product card to add to order',
            style: GoogleFonts.inter(
              fontSize: 12,
              color: AppConstants.posTextLight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCartItem(_CartItem item) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Name | Qty | Line total | Remove. Every slot after the name has a
          // fixed width, so changing a quantity or a price never reflows the
          // row and the three columns stay aligned down the whole cart.
          Row(
            children: [
              // Product Name — the only flexible slot
              Expanded(
                child: Text(
                  item.product.name,
                  style: GoogleFonts.inter(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),

              // Qty controls
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _qtyButton(
                    Icons.remove,
                    () => _decrementLine(item),
                    const Color(0xFFF3F4F6),
                    AppConstants.posTextDark,
                  ),
                  SizedBox(
                    width: kCartQtyWidth,
                    child: Text(
                      '${item.quantity}',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                  ),
                  _qtyButton(
                    Icons.add,
                    () => _incrementLine(item),
                    AppConstants.posGreenLight,
                    AppConstants.posGreen,
                  ),
                ],
              ),
              const SizedBox(width: 6),

              // Line total — tap to override it
              CartLineTotal(
                total: item.total,
                productName: item.product.name,
                quantity: item.quantity,
                onTotalChanged: (newTotal) {
                  setState(() => item.customPrice = newTotal / item.quantity);
                  _revalidateAppliedCoupon();
                },
              ),

              const SizedBox(width: 6),

              // Remove
              GestureDetector(
                onTap: () => _removeLine(item),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppConstants.posRedLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFBD5D5)),
                  ),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppConstants.posRed,
                  ),
                ),
              ),
            ],
          ),

          // Render Combo Included Items with '>' symbol
          if (item.product.isCombo && item.product.comboItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: item.product.comboItems.map((c) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '> ${c.name}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFD97706),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

          // Render Selected Modifiers with '•' symbol (grouped by quantity)
          if (item.selectedModifiers.isNotEmpty)
            Builder(
              builder: (_) {
                Map<String, int> modCounts = {};
                Map<String, double> modPrices = {};
                for (var m in item.selectedModifiers) {
                  modCounts[m.name] = (modCounts[m.name] ?? 0) + 1;
                  modPrices[m.name] = m.price;
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4, left: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: modCounts.entries.map((entry) {
                      final price = modPrices[entry.key] ?? 0;
                      final priceNote = price > 0
                          ? ' (+${formatCurrency(price * entry.value)})'
                          : '';
                      final label = entry.value > 1
                          ? '• ${entry.key} (x${entry.value})$priceNote'
                          : '• ${entry.key}$priceNote';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          label,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.black,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _qtyButton(
    IconData icon,
    VoidCallback onTap,
    Color bg,
    Color iconColor,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 18, color: iconColor),
      ),
    );
  }

  Widget _buildAppliedCouponBanner({
    required CouponModel coupon,
    required VoidCallback onRemove,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppConstants.posGreenLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppConstants.posGreenBorder),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.confirmation_number_rounded,
            size: 16,
            color: AppConstants.posGreenDark,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '${coupon.couponName} (${coupon.couponCode})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppConstants.posGreenDark,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onRemove,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  'Remove Coupon',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posRed,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(
    String label,
    String value, {
    bool isTotal = false,
    Color? textColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: isTotal ? 16 : 13.5,
              fontWeight: isTotal ? FontWeight.w700 : FontWeight.w400,
              color:
                  textColor ??
                  (isTotal
                      ? AppConstants.posTextDark
                      : AppConstants.posTextMedium),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: isTotal ? 17.5 : 13.5,
            fontWeight: isTotal ? FontWeight.w800 : FontWeight.w600,
            color:
                textColor ??
                (isTotal
                    ? AppConstants.posTextDark
                    : AppConstants.posTextMedium),
          ),
        ),
      ],
    );
  }

  // ── DISCOUNT DIALOG ──────────────────────────────────────────

  void _openDiscountDialog() async {
    final result = await showDiscountDialog(
      context,
      currentType: _discountType,
      currentValue: _discountValue,
      subtotal: _subtotal,
    );

    if (result != null) {
      setState(() {
        if (result.remove || result.type == 'none' || result.value <= 0) {
          _discountType = 'none';
          _discountValue = 0.0;
        } else {
          _discountType = result.type;
          _discountValue = result.value;
        }
      });
      _revalidateAppliedCoupon();
    }
  }

  // ── HANDLE PLACE ORDER (Saves order to backend) ───────────────

  /// Asks whether the order should be parked as Pending or completed now.
  ///
  ///  • Pending  → saved only, no receipt is printed.
  ///  • Complete → saved and the receipt goes to every enabled printer.
  ///
  /// Pending orders are printed later, when they are completed from
  /// Sales History.
  Future<String?> _askPlaceOrderMode() {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppConstants.posGreenLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                color: AppConstants.posGreen,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Place Order',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextDark,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Grand Total: ${formatCurrency(_grandTotal)}',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: AppConstants.posGreen,
                ),
              ),
              const SizedBox(height: 14),

              // Pending Order — save only, no printing
              GestureDetector(
                onTap: () => Navigator.pop(ctx, 'pending'),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 14,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.pending_actions_rounded,
                        color: Color(0xFF3B82F6),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pending Order',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: const Color(0xFF1D4ED8),
                              ),
                            ),
                            Text(
                              'Save only — no receipt printed.',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: AppConstants.posTextMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Complete Order — save and print
              GestureDetector(
                onTap: () => Navigator.pop(ctx, 'complete'),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 14,
                  ),
                  decoration: BoxDecoration(
                    color: AppConstants.posGreen,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Complete Order',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Complete and print the receipt.',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: AppConstants.posTextMedium),
            ),
          ),
        ],
      ),
    );
  }

  /// Snapshots the cart into printable receipt lines.
  ///
  /// Combo components and modifiers are named exactly as they are stored in
  /// `product_name`, so a receipt reprinted later from Sales History is
  /// identical to the one printed here.
  List<ReceiptItem> _buildReceiptItems() {
    final out = <ReceiptItem>[];
    for (var idx = 0; idx < _cart.length; idx++) {
      final i = _cart[idx];
      final combos = <ReceiptSubItem>[];
      final mods = <ReceiptSubItem>[];

      if (i.product.isCombo && i.product.comboItems.isNotEmpty) {
        for (var c = 0; c < i.product.comboItems.length; c++) {
          combos.add(ReceiptSubItem(id: c, name: i.product.comboItems[c].name));
        }
      } else if (i.selectedModifiers.isNotEmpty) {
        final counts = <String, int>{};
        for (final m in i.selectedModifiers) {
          counts[m.name] = (counts[m.name] ?? 0) + 1;
        }
        var k = 0;
        counts.forEach((name, qty) {
          mods.add(
            ReceiptSubItem(id: k++, name: qty > 1 ? '$name (x$qty)' : name),
          );
        });
      }

      out.add(
        ReceiptItem(
          cartItemId: idx,
          productId: i.product.id,
          categoryId: i.product.categoryId,
          name: i.product.name,
          quantity: i.quantity,
          lineTotal: i.total,
          comboItems: combos,
          selectedModifiers: mods,
        ),
      );
    }
    return out;
  }

  /// Updates items in [_cart] from the newly synchronized [ProductCatalog].
  /// Returns true if any cart item was removed or had its price/quantity changed.
  bool _reconcileCartWithCatalog() {
    bool changed = false;
    final updatedCart = <_CartItem>[];
    for (final item in _cart) {
      final fresh = _catalog.productById(item.product.id);
      if (fresh == null || !fresh.isActive) {
        changed = true;
        continue;
      }
      final modSum =
          item.selectedModifiers.fold(0.0, (s, m) => s + m.price);
      final oldStdPrice = item.product.isCombo
          ? item.product.price
          : (item.product.price + modSum);
      final wasStdPrice = (item.customPrice - oldStdPrice).abs() < 0.005;
      final newStdPrice =
          fresh.isCombo ? fresh.price : (fresh.price + modSum);
      final newPrice = wasStdPrice ? newStdPrice : item.customPrice;
      if ((newPrice - item.customPrice).abs() >= 0.005 ||
          fresh.name != item.product.name) {
        changed = true;
      }
      int nextQty = item.quantity;
      if (fresh.trackStock && fresh.availableQuantity < nextQty) {
        changed = true;
        if (fresh.availableQuantity <= 0) {
          continue;
        }
        nextQty = fresh.availableQuantity;
      }
      updatedCart.add(
        _CartItem(
          product: fresh,
          quantity: nextQty,
          customPrice: newPrice,
          selectedModifiers: List.from(item.selectedModifiers),
        ),
      );
    }
    setState(() {
      _cart
        ..clear()
        ..addAll(updatedCart);
    });
    return changed;
  }

  Future<void> _handlePlaceOrder() async {
    if (_cart.isEmpty) return;
    if (!_revalidateAppliedCoupon()) return;

    // Terminal-based product synchronization check before Quick Sale
    // Pending Order or Complete Order.
    final syncGate = await checkProductSyncBeforeProceeding(context);
    if (!mounted || syncGate == ProductSyncGateResult.cancelled) return;
    if (syncGate == ProductSyncGateResult.synced) {
      final changed = _reconcileCartWithCatalog();
      if (changed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Products synchronized. Cart updated with latest prices/stock — please review and proceed again.',
            ),
            backgroundColor: AppConstants.posGreenDark,
          ),
        );
        return;
      }
      if (_cart.isEmpty) return;
    }

    final mode = await _askPlaceOrderMode();
    if (mode == null || !mounted) return;
    final isComplete = mode == 'complete';

    String selectedPaymentMethod = 'Cash';
    List<Map<String, dynamic>>? splitPayments;
    if (isComplete) {
      final chosen = await showPaymentMethodSelectionDialog(
        context,
        subtitle: 'Quick Sale · Complete Order',
        grandTotal: _grandTotal,
        customerId: _customerId,
        customerName: _customerName,
        customerCredits: _customerCredits,
      );
      if (chosen == null || !mounted) return;
      selectedPaymentMethod = chosen.paymentMethod;
      splitPayments = chosen.splitPayments;
    }

    // Subterminal cash gating check before initiating transaction
    if (!RegisterClosedDialog.checkCanTransact(
      context: context,
      paymentMethod: selectedPaymentMethod,
    )) {
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: AppConstants.posGreen),
      ),
    );

    final itemsPayload = _cart.map((i) {
      String formattedName = i.product.name;
      if (i.product.isCombo && i.product.comboItems.isNotEmpty) {
        final comboSubItems = i.product.comboItems
            .map((c) => '> ${c.name}')
            .join('\n');
        formattedName += '\n$comboSubItems';
      } else if (i.selectedModifiers.isNotEmpty) {
        Map<String, int> modCounts = {};
        for (var m in i.selectedModifiers) {
          modCounts[m.name] = (modCounts[m.name] ?? 0) + 1;
        }
        final modSubItems = modCounts.entries
            .map((e) => e.value > 1 ? '• ${e.key} (x${e.value})' : '• ${e.key}')
            .join('\n');
        formattedName += '\n$modSubItems';
      }
      return {
        'product_id': i.product.id,
        'product_name': formattedName,
        'quantity': i.quantity,
        'price': i.unitPrice,
      };
    }).toList();

    final res = await OrderService.instance.placeOrder(
      items: itemsPayload,
      subtotal: _subtotal,
      discountType: _discountType,
      discountValue: _discountValue,
      discountAmount: _discountAmount,
      taxPercentage: _taxPercentage,
      taxAmount: _taxAmount,
      grandTotal: _grandTotal,
      orderStatus: isComplete
          ? OrderService.statusCompleted
          : OrderService.statusPending,
      orderType: OrderService.typeQuickSale,
      customerId: _customerId,
      customerName: _customerName,
      customerPhone: _customerPhone,
      paymentMethod: selectedPaymentMethod,
      splitPayments: splitPayments,
      couponId: _appliedCoupon?.id,
      couponCode: _appliedCoupon?.couponCode,
    );

    if (!mounted) return;
    Navigator.pop(context);

    if (res['success'] == true) {
      final orderNum = res['order_number'] as String? ?? 'ORD-0000';
      final paidTotal = res['grand_total'] != null
          ? AppConstants.parseDouble(res['grand_total'])
          : _grandTotal;
      final serverTaxAmt = res['tax_amount'] != null
          ? AppConstants.parseDouble(res['tax_amount'])
          : _taxAmount;
      final serverDiscountAmt = res['discount_amount'] != null
          ? AppConstants.parseDouble(res['discount_amount'])
          : _discountAmount;
      final couponDetails = res['coupon_details'] is Map
          ? Map<String, dynamic>.from(res['coupon_details'] as Map)
          : null;
      final couponName =
          couponDetails?['coupon_name']?.toString() ?? _appliedCoupon?.couponName;
      final couponCode = couponDetails?['coupon_code']?.toString() ??
          res['applied_coupon_code']?.toString() ??
          _appliedCoupon?.couponCode;
      final couponType =
          couponDetails?['coupon_type']?.toString() ?? _appliedCoupon?.couponType;
      final couponDiscount = res['coupon_discount_amount'] != null
          ? AppConstants.parseDouble(res['coupon_discount_amount'])
          : (couponDetails?['actual_discount_amount'] != null
              ? AppConstants.parseDouble(couponDetails!['actual_discount_amount'])
              : _couponDiscountAmount);
      final couponMode = res['coupon_deduction_mode']?.toString() ??
          couponDetails?['deduction_mode']?.toString() ??
          ((couponName != null || couponCode != null || couponDiscount > 0)
              ? _pricing.deductionMode
              : null);
      final couponAppliedAt = couponDetails?['applied_at']?.toString();

      final pricingRo = _pricing.roundOffAmount;
      final serverRo = res['round_off_amount'] != null
          ? AppConstants.parseDouble(res['round_off_amount'])
          : null;
      final finalRo = serverRo ?? (_pricing.hasRoundOff ? pricingRo : 0.0);

      final serverOrigAmt = res['original_amount'] != null
          ? AppConstants.parseDouble(res['original_amount'])
          : null;
      final finalOrigAmt = (serverOrigAmt != null && serverOrigAmt > 0)
          ? serverOrigAmt
          : (_pricing.hasRoundOff ? _pricing.originalAmount : null);

      final serverPayableAmt = res['payable_amount'] != null
          ? AppConstants.parseDouble(res['payable_amount'])
          : null;
      final finalPayableAmt = (serverPayableAmt != null && serverPayableAmt > 0)
          ? serverPayableAmt
          : (_pricing.hasRoundOff ? _pricing.payableAmount : paidTotal);

      final serverRoType = res['round_off_type']?.toString();
      final finalRoType = serverRoType ?? (_pricing.hasRoundOff ? _roundOffType : null);

      // Snapshot the receipt before the cart is cleared.
      final receiptOrder = ReceiptOrder(
        orderNumber: orderNum,
        status: isComplete
            ? OrderService.statusCompleted
            : OrderService.statusPending,
        subtotal: _subtotal,
        discount: serverDiscountAmt,
        taxAmount: serverTaxAmt,
        taxPercentage: _taxPercentage,
        total: paidTotal,
        originalAmount: finalOrigAmt,
        roundOffAmount: finalRo,
        payableAmount: finalPayableAmt,
        roundOffType: finalRoType,
        createdAt: DateTime.now(),
        orderType: OrderService.typeQuickSale,
        customerName: _customerName,
        customerPhone: _customerPhone,
        paymentMethod: isComplete ? selectedPaymentMethod : null,
        splitPayments: isComplete ? splitPayments : null,
        couponName: couponName,
        couponCode: couponCode,
        couponType: couponType,
        couponDiscount: couponDiscount,
        couponDeductionMode: couponMode,
        couponAppliedAt: couponAppliedAt,
      );
      final receiptItems = _buildReceiptItems();

      setState(() {
        _cart.clear();
        _discountType = 'none';
        _discountValue = 0.0;
        _appliedCoupon = null;
        _customerId = null;
        _customerName = null;
        _customerPhone = null;
        _customerCredits = null;
        _customerPoints = null;
        _currentOrderNumber = null;
      });

      // Only a completed order prints. Pending orders are printed later,
      // when they are completed from Sales History.
      if (isComplete) {
        // Complete puts out both copies — the kitchen ticket for the pass and
        // the order receipt for the customer. Without the first one the kitchen
        // never sees an order the customer has already been charged for.
        //
        // Claim-guarded inside printKitchenTicket, so a Quick Sale the Kitchen
        // In (T) board already sent through does not produce a second ticket;
        // that is what makes calling it unconditionally safe here.
        final completedId = AppConstants.parseInt(res['order_id']);
        if (completedId > 0) {
          ReceiptAutoPrint.instance.markAsPrinted(completedId);
          final fullOrderMap = Map<String, dynamic>.from(
            res['order'] is Map ? res['order'] as Map : {},
          );
          fullOrderMap['id'] = completedId;
          fullOrderMap['order_number'] = orderNum;
          if (!fullOrderMap.containsKey('items') ||
              (fullOrderMap['items'] is List &&
                  (fullOrderMap['items'] as List).isEmpty)) {
            fullOrderMap['items'] = itemsPayload;
          }
          await ReceiptService.printKitchenTicket(order: fullOrderMap);
          if (!mounted) return;
        }

        final businessName = await ReceiptService.resolveBusinessName();
        if (!mounted) return;
        await showReceiptPreview(
          context: context,
          order: receiptOrder,
          items: receiptItems,
          businessName: businessName,
        );
        if (!mounted) return;
      }

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: AppConstants.posGreen,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isComplete ? 'Order Completed!' : 'Order Saved as Pending',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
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
                'Order Number: $orderNum',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Type: Quick Sale  •  Status: ${isComplete ? 'Completed' : 'Pending'}',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.black87,
                ),
              ),
              if (isComplete) ...[
                const SizedBox(height: 4),
                Text(
                  'Payment: $selectedPaymentMethod',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.posTextDark,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'Grand Total: ${formatCurrency(paidTotal)}',
                style: GoogleFonts.inter(
                  color: AppConstants.posGreenDark,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isComplete
                    ? 'Order saved. Kitchen ticket and order receipt sent to the printer.'
                    : 'Order saved as pending. The receipt prints when you complete it from Sales History.',
                style: GoogleFonts.inter(
                  color: Colors.black87,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
              ),
              child: Text(
                'Done',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      if (res['sync_required'] == true) {
        final gate = await checkProductSyncBeforeProceeding(
          context,
          forcePrompt: true,
          pendingCount: AppConstants.parseInt(res['pending_count']),
          message: res['message']?.toString(),
        );
        if (mounted && gate == ProductSyncGateResult.synced) {
          _reconcileCartWithCatalog();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Products synchronized. Please tap Proceed to Payment again to continue.',
              ),
              backgroundColor: AppConstants.posGreenDark,
            ),
          );
        }
      } else if (res['register_closed'] == true) {
        RegisterClosedDialog.handleRegisterClosedResponse(
          context,
          customMessage: res['message'] as String?,
        );
      } else if (res['error_code'] != null) {
        setState(() => _appliedCoupon = null);
        await showCouponValidationPopup(
          context,
          title: res['title']?.toString().isNotEmpty == true
              ? res['title'].toString()
              : 'Unable to Apply Coupon',
          message: res['message']?.toString().isNotEmpty == true
              ? res['message'].toString()
              : 'The coupon could not be applied to this order.',
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? 'Failed to place order'),
            backgroundColor: AppConstants.posRed,
          ),
        );
      }
    }
  }
}

// ══════════════════════════════════════════════════════
//  DASHED DIVIDER WIDGET
// ══════════════════════════════════════════════════════

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxWidth = constraints.constrainWidth();
        const dashWidth = 5.0;
        const dashHeight = 1.0;
        final dashCount = (boxWidth / (2 * dashWidth)).floor();
        return Flex(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          direction: Axis.horizontal,
          children: List.generate(dashCount, (_) {
            return const SizedBox(
              width: dashWidth,
              height: dashHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFFE5E7EB)),
              ),
            );
          }),
        );
      },
    );
  }
}
