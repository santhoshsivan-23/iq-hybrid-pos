import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/category_model.dart';
import '../models/product_model.dart';
import '../models/product_modifier_model.dart';
import '../services/barcode_cart_mixin.dart';
import '../services/settings_service.dart';
import '../state/product_catalog.dart';
import '../utils/cart_signature.dart';
import '../widgets/cart_line_total.dart';
import '../widgets/category_selector.dart';
import '../widgets/out_of_stock_overlay.dart';
import '../widgets/product_search_bar.dart';
import '../services/order_service.dart';
import '../services/receipt_service.dart';
import '../models/receipt_model.dart';
import '../widgets/receipt_preview_dialog.dart';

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

  // Discount
  String _discountType = 'none'; // 'none' | 'fixed' | 'percentage'
  double _discountValue = 0.0;

  // Tax from settings
  double _taxPercentage = 5.0;

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_onCatalogChanged);
    // Cache-first, and a no-op once the catalogue is loaded. Navigating here
    // from Dine-In issues no request at all.
    _catalog.ensureLoaded();
    _loadScreenSettings();
    startBarcodeScanning();
  }

  @override
  void dispose() {
    _catalog.removeListener(_onCatalogChanged);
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
    final cols = await SettingsService.instance.getProductGridColumns();

    if (!mounted) return;

    setState(() {
      _taxPercentage = tax;
      _gridColumns = cols;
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

  double get _discountAmount {
    if (_discountType == 'fixed') {
      return _discountValue > _subtotal ? _subtotal : _discountValue;
    } else if (_discountType == 'percentage') {
      return (_subtotal * _discountValue / 100).clamp(0.0, _subtotal);
    }
    return 0.0;
  }

  double get _subtotalAfterDiscount =>
      (_subtotal - _discountAmount).clamp(0.0, double.infinity);
  double get _taxAmount => _subtotalAfterDiscount * (_taxPercentage / 100);
  double get _grandTotal => _subtotalAfterDiscount + _taxAmount;

  // ── CART OPERATIONS ─────────────────────────────────────────

  void _onProductCardTapped(ProductModel product) {
    if (product.isModifier) {
      _openModifierCustomizationPopup(product);
    } else {
      _addToCart(product);
    }
  }

  void _addToCart(
    ProductModel product, [
    List<ProductModifierModel>? chosenModifiers,
  ]) {
    // The overlay already blocks the tap; this is the guarantee. Quantity
    // steppers on a cart line and the modifier popup both land here too, so a
    // dish that sells out while an order is open cannot be topped up.
    if (!product.isSellable) return;
    setState(() {
      // Build the line this tap would create, then look for one that already
      // matches it. Comparing signatures rather than product ids is what keeps
      // a second "Combo A + Extra cheese" from becoming its own row: the old
      // check only topped up `isNormal` products, so every combo and every
      // modifier product appended a fresh line of quantity 1.
      final incoming = _CartItem(
        product: product,
        selectedModifiers:
            chosenModifiers ??
            (product.isModifier ? List.from(product.modifiers) : []),
      );

      final idx = _cart.indexWhere((c) => c.signature == incoming.signature);
      if (idx >= 0) {
        _cart[idx].quantity++;
      } else {
        _cart.add(incoming);
      }
    });
  }

  /// Tops up one cart line.
  ///
  /// Line-based, not product-based: with two configurations of the same product
  /// in the cart, "+" on the second row must grow that row rather than the
  /// first one — or add a third row at the default configuration.
  void _incrementLine(_CartItem item) {
    if (!item.product.isSellable) return;
    setState(() => item.quantity++);
  }

  void _decrementLine(_CartItem item) {
    setState(() {
      if (item.quantity > 1) {
        item.quantity--;
      } else {
        _cart.remove(item);
      }
    });
  }

  void _removeLine(_CartItem item) {
    setState(() => _cart.remove(item));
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
                                          fontWeight: FontWeight.w600,
                                          color: currentQty > 0
                                              ? AppConstants.posTextDark
                                              : AppConstants.posTextMedium,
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

  /// Product count per category name, for the dropdown's badges. Precomputed
  /// by the catalogue rather than recounted here on every frame.
  Map<String, int> get _categoryCounts => _catalog.categoryCounts;

  /// Square cards at every column count.
  static const double _childAspectRatio = 1.0;

  /// Smallest a square tile may get before columns are dropped — below this a
  /// card has no room for its name and price.
  static const double _minTileWidth = 150;

  /// The configured column count, capped so tiles stay legible when the
  /// product area is narrow (small window, or the cart panel taking its share).
  int _effectiveColumns(double availableWidth) {
    final fits = ((availableWidth - 32) / _minTileWidth).floor();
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
      builder: (context, constraints) => GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _effectiveColumns(constraints.maxWidth),
          childAspectRatio: _childAspectRatio,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: products.length,
        itemBuilder: (_, i) => _buildProductCard(products[i]),
      ),
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final qty = _getQty(product.id);
    final inCart = qty > 0;

    return OutOfStockOverlay(
      isOutOfStock: product.isOutOfStock,
      child: GestureDetector(
        onTap: () => _onProductCardTapped(product),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: inCart ? AppConstants.posGreen : const Color(0xFFF0F0F0),
              width: inCart ? 2.0 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: inCart
                    ? AppConstants.posGreen.withValues(alpha: 0.15)
                    : Colors.black.withValues(alpha: 0.05),
                blurRadius: inCart ? 10 : 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        color: Color(0xFFF8F9FA),
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(14),
                        ),
                      ),
                      child:
                          product.imageUrl != null &&
                              product.imageUrl!.isNotEmpty
                          ? ClipRRect(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(14),
                              ),
                              child: Image.network(
                                product.imageUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    _emojiFallback(product.name),
                              ),
                            )
                          : _emojiFallback(product.name),
                    ),

                    // Product Type Badge
                    if (product.isModifier || product.isCombo)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: product.isModifier
                                ? const Color(0xFF8B5CF6)
                                : const Color(0xFFF59E0B),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            product.isModifier ? 'Modifier' : 'Combo',
                            style: GoogleFonts.inter(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),

                    if (inCart)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppConstants.posGreen,
                            borderRadius: BorderRadius.circular(8),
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
              Expanded(
                flex: 4,
                child: LayoutBuilder(
                  builder: (context, details) {
                    // A square card gives the details block less height than the
                    // old portrait one, so the layout is chosen from the room it
                    // actually has rather than from the column count.
                    final compact = details.maxHeight < 70;

                    return Padding(
                      padding: EdgeInsets.all(compact ? 6 : 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              product.name,
                              style: GoogleFonts.inter(
                                fontSize: compact ? 12 : 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posTextDark,
                                height: 1.2,
                              ),
                              maxLines: compact ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!compact)
                            Text(
                              product.categoryName ?? 'General',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                color: AppConstants.posTextMedium,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          SizedBox(height: compact ? 2 : 4),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  formatCurrency(product.price),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: compact ? 12 : 13,
                                    fontWeight: FontWeight.w800,
                                    color: AppConstants.posGreen,
                                  ),
                                ),
                              ),
                              const Spacer(),

                              // If Product with Modifiers, show "Customize" button!
                              if (product.isModifier)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3E8FF),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFC4B5FD),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.tune_rounded,
                                        size: 10,
                                        color: Color(0xFF8B5CF6),
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Customize',
                                        style: GoogleFonts.inter(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF8B5CF6),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Container(
                                  width: compact ? 20 : 24,
                                  height: compact ? 20 : 24,
                                  decoration: const BoxDecoration(
                                    color: AppConstants.posGreenLight,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: compact ? 14 : 16,
                                    color: AppConstants.posGreen,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppConstants.posGreenLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.point_of_sale_rounded,
                    size: 20,
                    color: AppConstants.posGreen,
                  ),
                ),
                const SizedBox(width: 10),
                // Flexible: "Clear All" only appears once the cart has an
                // item, and on a narrow cart panel the two together overran
                // the row. The title gives way rather than overflowing.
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
                if (_cart.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() {
                      _cart.clear();
                      _discountType = 'none';
                      _discountValue = 0.0;
                    }),
                    child: Text(
                      'Clear All',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppConstants.posRed,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),

          // Cart items list
          Expanded(
            child: _cart.isEmpty
                ? _buildEmptyCart()
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Color(0xFFF8F8F8)),
                    itemBuilder: (_, i) => _buildCartItem(_cart[i]),
                  ),
          ),

          // Totals + Discount + Place Order
          if (_cart.isNotEmpty) ...[
            const Divider(height: 1, color: Color(0xFFF0F0F0)),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // formatCurrency throughout: the line totals above use it, so
                  // the summary has to agree or one panel shows two currencies.
                  _totalRow('Sub Total', formatCurrency(_subtotal)),
                  if (_discountAmount > 0) ...[
                    const SizedBox(height: 6),
                    _totalRow(
                      'Discount (${_discountType == 'fixed' ? '₹' : ''}${_discountValue.toStringAsFixed(1)}${_discountType == 'percentage' ? '%' : ''})',
                      '-${formatCurrency(_discountAmount)}',
                      textColor: AppConstants.posRed,
                    ),
                  ],
                  const SizedBox(height: 6),
                  _totalRow(
                    'Tax (${_taxPercentage.toStringAsFixed(1)}%)',
                    formatCurrency(_taxAmount),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: _DashedDivider(),
                  ),
                  _totalRow(
                    'Grand Total',
                    formatCurrency(_grandTotal),
                    isTotal: true,
                  ),
                  const SizedBox(height: 14),

                  // Discount button
                  GestureDetector(
                    onTap: _openDiscountDialog,
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.local_offer_outlined,
                            size: 18,
                            color: AppConstants.posGreen,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _discountType != 'none'
                                ? 'Discount: ${_discountType == 'fixed' ? '\$' : ''}${_discountValue.toStringAsFixed(1)}${_discountType == 'percentage' ? '%' : ''}'
                                : 'Add Discount',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppConstants.posTextDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Place Order button
                  GestureDetector(
                    onTap: _handlePlaceOrder,
                    child: Container(
                      width: double.infinity,
                      height: 48,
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
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
                    fontSize: 14,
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
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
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
                onTotalChanged: (newTotal) => setState(
                  () => item.customPrice = newTotal / item.quantity,
                ),
              ),

              // Remove
              GestureDetector(
                onTap: () => _removeLine(item),
                child: const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppConstants.posTextLight,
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
                        fontSize: 11,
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
                for (var m in item.selectedModifiers) {
                  modCounts[m.name] = (modCounts[m.name] ?? 0) + 1;
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4, left: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: modCounts.entries.map((entry) {
                      final label = entry.value > 1
                          ? '• ${entry.key} (x${entry.value})'
                          : '• ${entry.key}';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          label,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF8B5CF6),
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
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Icon(icon, size: 16, color: iconColor),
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
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: isTotal ? 15 : 13,
            fontWeight: isTotal ? FontWeight.w700 : FontWeight.w400,
            color:
                textColor ??
                (isTotal
                    ? AppConstants.posTextDark
                    : AppConstants.posTextMedium),
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: isTotal ? 17 : 13,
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

  void _openDiscountDialog() {
    String type = _discountType == 'none' ? 'fixed' : _discountType;
    final ctrl = TextEditingController(
      text: _discountValue > 0 ? _discountValue.toString() : '',
    );

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Apply Discount',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              color: AppConstants.posTextDark,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Text(
                        'Fixed (\$)',
                        style: GoogleFonts.inter(fontSize: 13),
                      ),
                      selected: type == 'fixed',
                      selectedColor: AppConstants.posGreenLight,
                      labelStyle: TextStyle(
                        color: type == 'fixed'
                            ? AppConstants.posGreen
                            : AppConstants.posTextDark,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setDlgState(() => type = 'fixed'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: Text(
                        'Percentage (%)',
                        style: GoogleFonts.inter(fontSize: 13),
                      ),
                      selected: type == 'percentage',
                      selectedColor: AppConstants.posGreenLight,
                      labelStyle: TextStyle(
                        color: type == 'percentage'
                            ? AppConstants.posGreen
                            : AppConstants.posTextDark,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setDlgState(() => type = 'percentage'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: ctrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autofocus: true,
                decoration: InputDecoration(
                  labelText: type == 'fixed' ? 'Amount (\$)' : 'Percentage (%)',
                  hintText: '0.00',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppConstants.posGreen),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() {
                  _discountType = 'none';
                  _discountValue = 0.0;
                });
                Navigator.pop(ctx);
              },
              child: Text(
                'Remove Discount',
                style: GoogleFonts.inter(color: AppConstants.posRed),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                final val = double.tryParse(ctrl.text.trim()) ?? 0.0;
                setState(() {
                  _discountType = val > 0 ? type : 'none';
                  _discountValue = val;
                });
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                'Apply',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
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

  Future<void> _handlePlaceOrder() async {
    if (_cart.isEmpty) return;

    final mode = await _askPlaceOrderMode();
    if (mode == null || !mounted) return;
    final isComplete = mode == 'complete';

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
    );

    if (!mounted) return;
    Navigator.pop(context);

    if (res['success'] == true) {
      final orderNum = res['order_number'] as String? ?? 'ORD-0000';
      final paidTotal = _grandTotal;

      // Snapshot the receipt before the cart is cleared.
      final receiptOrder = ReceiptOrder(
        orderNumber: orderNum,
        status: isComplete
            ? OrderService.statusCompleted
            : OrderService.statusPending,
        subtotal: _subtotal,
        discount: _discountAmount,
        taxAmount: _taxAmount,
        taxPercentage: _taxPercentage,
        total: _grandTotal,
        createdAt: DateTime.now(),
      );
      final receiptItems = _buildReceiptItems();

      setState(() {
        _cart.clear();
        _discountType = 'none';
        _discountValue = 0.0;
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
          await ReceiptService.printKitchenTicket(
            order: {'id': completedId, 'order_number': orderNum},
          );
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message'] ?? 'Failed to place order'),
          backgroundColor: AppConstants.posRed,
        ),
      );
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
