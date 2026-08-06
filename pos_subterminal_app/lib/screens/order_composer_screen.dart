import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import '../services/pos_service.dart';
import '../widgets/out_of_stock_overlay.dart';

/// The order-building screen, shared by Dining and Quick Sale.
///
/// Both flows do the same thing once a destination is known — browse the
/// catalogue, build a cart, send it — so they share this screen and differ only
/// in the header, the button label and what [onSubmit] does with the lines.
class OrderComposerScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final String submitLabel;

  /// Whether to collect a customer name. Quick sales are walk-ups with no
  /// table to identify them by; a dine-in order already has one.
  final bool askForCustomer;

  /// Sends the order. Returns the backend's response map so this screen can
  /// report the order number. The caller owns the order type and status.
  final Future<Map<String, dynamic>> Function(
    List<CartItem> items,
    String? customerName,
  )
  onSubmit;

  const OrderComposerScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.submitLabel,
    required this.onSubmit,
    this.askForCustomer = false,
  });

  @override
  State<OrderComposerScreen> createState() => _OrderComposerScreenState();
}

class _OrderComposerScreenState extends State<OrderComposerScreen> {
  final List<CartItem> _cart = [];
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _customerCtrl = TextEditingController();

  List<CategoryModel> _categories = [];
  List<ProductModel> _products = [];
  int? _selectedCategoryId;
  bool _isLoading = true;
  bool _isSubmitting = false;
  Timer? _searchDebounce;

  static const double _taxPercentage = 5.0;

  @override
  void initState() {
    super.initState();
    _loadCatalogue();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _customerCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogue() async {
    setState(() => _isLoading = true);

    final categories = await PosService.instance.fetchCategories();
    final products = await PosService.instance.fetchProducts(
      search: _searchCtrl.text.trim(),
      categoryId: _selectedCategoryId,
    );

    if (!mounted) return;
    setState(() {
      _categories = categories;
      _products = products;
      _isLoading = false;
    });
  }

  Future<void> _reloadProducts() async {
    setState(() => _isLoading = true);
    final products = await PosService.instance.fetchProducts(
      search: _searchCtrl.text.trim(),
      categoryId: _selectedCategoryId,
    );
    if (!mounted) return;
    setState(() {
      _products = products;
      _isLoading = false;
    });
  }

  void _onSearchChanged(String _) {
    // Debounced so a fast typist does not fire a request per keystroke.
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), _reloadProducts);
  }

  // ── Cart ──────────────────────────────────────────

  double get _subtotal =>
      _cart.fold<double>(0, (sum, item) => sum + item.lineTotal);
  double get _taxAmount => _subtotal * _taxPercentage / 100;
  double get _grandTotal => _subtotal + _taxAmount;
  int get _itemCount => _cart.fold<int>(0, (sum, item) => sum + item.quantity);

  /// Tapping a plain product adds it; tapping one with modifiers has to ask
  /// what the customer wants first.
  void _onProductTapped(ProductModel product) {
    if (product.isModifier && product.modifiers.isNotEmpty) {
      _openModifierPopup(product);
    } else {
      _addToCart(product);
    }
  }

  void _addToCart(
    ProductModel product, [
    List<ProductModifierModel>? chosenModifiers,
  ]) {
    // The overlay already blocks the tap; this is the guarantee. The modifier
    // popup lands here too, so a dish that sold out while it was open cannot
    // slip onto the ticket.
    if (!product.isSellable) return;
    setState(() {
      // Build the line this tap would create, then look for one that already
      // matches it. Two coffees with different extras are different things to
      // make and still keep their own lines — but the *same* configuration now
      // stacks. The old check only topped up `isNormal` products, so every
      // combo and every modifier product appended a fresh line of quantity 1,
      // and one order reached Sales History as N duplicated rows.
      final incoming = CartItem(
        product: product,
        selectedModifiers:
            chosenModifiers ??
            (product.isModifier ? List.of(product.modifiers) : null),
      );

      final existing = _cart.indexWhere(
        (i) => i.signature == incoming.signature,
      );
      if (existing >= 0) {
        _cart[existing].quantity++;
      } else {
        _cart.add(incoming);
      }
    });
  }

  /// Total of this product across every line, for the card's badge.
  int _quantityOf(ProductModel product) => _cart
      .where((i) => i.product.id == product.id)
      .fold<int>(0, (sum, i) => sum + i.quantity);

  // ── Modifier customisation ────────────────────────

  /// Lets the waiter dial each extra up or down before the item is added.
  ///
  /// Every modifier starts at one, matching the tablet POS: the common case is
  /// "as listed", and dropping something the customer does not want is faster
  /// than adding back everything they do.
  void _openModifierPopup(ProductModel product) {
    final quantities = <String, int>{
      for (final m in product.modifiers) m.name: 1,
    };

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setPopupState) {
          final extras = product.modifiers.fold<double>(
            0,
            (sum, m) => sum + m.price * (quantities[m.name] ?? 0),
          );
          final total = product.price + extras;

          return AlertDialog(
            backgroundColor: AppConstants.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            title: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppConstants.violetLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.tune_rounded,
                    color: AppConstants.violet,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Customize ${product.name}',
                        style: GoogleFonts.inter(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.textDark,
                        ),
                      ),
                      Text(
                        'Adjust the extras below',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: AppConstants.textMedium,
                        ),
                      ),
                    ],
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
                    'BASE PRICE  ${AppConstants.money(product.price)}',
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textMedium,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(
                      child: Column(
                        children: product.modifiers
                            .map(
                              (mod) => _buildModifierRow(
                                mod,
                                quantities[mod.name] ?? 0,
                                (next) => setPopupState(
                                  () => quantities[mod.name] = next,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                  const Divider(height: 20, color: AppConstants.border),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Item total',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.textDark,
                        ),
                      ),
                      Text(
                        AppConstants.money(total),
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.violet,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(color: AppConstants.textMedium),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  // One entry per unit, so a modifier taken twice is counted
                  // twice in both the price and the printed sub-line.
                  final chosen = <ProductModifierModel>[];
                  for (final mod in product.modifiers) {
                    for (var i = 0; i < (quantities[mod.name] ?? 0); i++) {
                      chosen.add(mod);
                    }
                  }
                  _addToCart(product, chosen);
                },
                icon: const Icon(
                  Icons.add_shopping_cart_rounded,
                  size: 17,
                  color: Colors.white,
                ),
                label: Text(
                  'Add to Cart',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.violet,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildModifierRow(
    ProductModifierModel mod,
    int quantity,
    void Function(int) onChanged,
  ) {
    final chosen = quantity > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mod.name,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: chosen
                        ? AppConstants.textDark
                        : AppConstants.textLight,
                  ),
                ),
                Text(
                  '+${AppConstants.money(mod.price)} each',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: chosen
                        ? AppConstants.violet
                        : AppConstants.textLight,
                  ),
                ),
              ],
            ),
          ),
          _qtyButton(
            Icons.remove_rounded,
            quantity > 0 ? () => onChanged(quantity - 1) : null,
          ),
          SizedBox(
            width: 30,
            child: Text(
              '$quantity',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: AppConstants.textDark,
              ),
            ),
          ),
          _qtyButton(Icons.add_rounded, () => onChanged(quantity + 1)),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (_cart.isEmpty) return;

    setState(() => _isSubmitting = true);

    final customer =
        widget.askForCustomer && _customerCtrl.text.trim().isNotEmpty
        ? _customerCtrl.text.trim()
        : null;
    final result = await widget.onSubmit(List.of(_cart), customer);

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result['success'] == true) {
      // Pop with the response so the caller can refresh its own view — the
      // dining screen repaints the table it just seated, for instance.
      Navigator.of(context).pop(result);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['message']?.toString() ?? 'Could not send order.',
          ),
          backgroundColor: AppConstants.red,
        ),
      );
    }
  }

  // ── Build ─────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: GoogleFonts.inter(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: AppConstants.textDark,
              ),
            ),
            Text(
              widget.subtitle,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: AppConstants.textLight,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          _buildSearch(),
          if (_categories.isNotEmpty) _buildCategoryChips(),
          Expanded(child: _buildProductGrid()),
        ],
      ),
      bottomNavigationBar: _buildCartBar(),
    );
  }

  Widget _buildSearch() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: TextField(
        controller: _searchCtrl,
        onChanged: _onSearchChanged,
        decoration: InputDecoration(
          hintText: 'Search products…',
          hintStyle: GoogleFonts.inter(
            fontSize: 14,
            color: AppConstants.textLight,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 20,
            color: AppConstants.textLight,
          ),
          suffixIcon: _searchCtrl.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: AppConstants.textLight,
                  onPressed: () {
                    _searchCtrl.clear();
                    _reloadProducts();
                  },
                ),
          filled: true,
          fillColor: AppConstants.surface,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(11),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(11),
            borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(11),
            borderSide: const BorderSide(color: AppConstants.green, width: 1.5),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChips() {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        itemCount: _categories.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (_, index) {
          if (index == 0) {
            return _categoryChip('All', null, _selectedCategoryId == null);
          }
          final category = _categories[index - 1];
          return _categoryChip(
            category.name,
            category.id,
            _selectedCategoryId == category.id,
          );
        },
      ),
    );
  }

  Widget _categoryChip(String label, int? id, bool selected) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() => _selectedCategoryId = id);
        _reloadProducts();
      },
      showCheckmark: false,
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    );
  }

  Widget _buildProductGrid() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppConstants.green),
      );
    }

    if (_products.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inventory_2_outlined,
              size: 38,
              color: AppConstants.textLight,
            ),
            const SizedBox(height: 12),
            Text(
              'No products found',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppConstants.textDark,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _searchCtrl.text.isEmpty
                  ? 'Nothing is active in this category.'
                  : 'Nothing matches "${_searchCtrl.text.trim()}".',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.textMedium,
              ),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 11,
        mainAxisSpacing: 11,
        childAspectRatio: 0.86,
      ),
      itemCount: _products.length,
      itemBuilder: (_, index) => _buildProductCard(_products[index]),
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final quantity = _quantityOf(product);
    final isCombo = product.isCombo && product.comboItems.isNotEmpty;
    final isModifier = product.isModifier && product.modifiers.isNotEmpty;

    return OutOfStockOverlay(
      isOutOfStock: product.isOutOfStock,
      compact: true,
      child: InkWell(
        onTap: () => _onProductTapped(product),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            color: AppConstants.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: quantity > 0
                  ? AppConstants.green
                  : const Color(0xFFE5E7EB),
              width: quantity > 0 ? 1.7 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(13),
                      ),
                      child: _buildProductImage(product),
                    ),
                    // What is inside the bundle, over the image — a combo whose
                    // contents are invisible is just an unexplained price.
                    if (isCombo)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: _buildComboContents(product),
                      ),
                    if (isCombo || isModifier)
                      Positioned(
                        top: 7,
                        left: 7,
                        child: _buildTypeBadge(isCombo),
                      ),
                    if (quantity > 0)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppConstants.green,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$quantity',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        // Flexible, not a fixed child followed by a Spacer: on a
                        // narrow phone — or with the system font scaled up — a
                        // four-figure price beside the Customize chip overflows
                        // the tile. The price ellipsises instead.
                        Flexible(
                          child: Text(
                            AppConstants.money(product.price),
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppConstants.green,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        // Says the tap will ask a question rather than silently
                        // adding the item.
                        if (isModifier) ...[
                          const SizedBox(width: 5),
                          _buildCustomizeLabel(),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeBadge(bool isCombo) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: isCombo ? AppConstants.amber : AppConstants.violet,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isCombo ? 'Combo' : 'Modifier',
        style: GoogleFonts.inter(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildCustomizeLabel() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppConstants.violetLight,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: AppConstants.violet.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.tune_rounded, size: 10, color: AppConstants.violet),
          const SizedBox(width: 3),
          Text(
            'Customize',
            style: GoogleFonts.inter(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: AppConstants.violet,
            ),
          ),
        ],
      ),
    );
  }

  /// The bundled items, listed over the bottom of the combo's image.
  Widget _buildComboContents(ProductModel product) {
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
      decoration: BoxDecoration(
        // Scrim rather than a flat fill, so the names stay readable whatever
        // the product photo happens to be.
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.62),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Two names plus a count: a long bundle would otherwise cover the
          // whole tile.
          ...product.comboItems
              .take(2)
              .map(
                (item) => Text(
                  '> ${item.name}',
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          if (product.comboItems.length > 2)
            Text(
              '+${product.comboItems.length - 2} more',
              style: GoogleFonts.inter(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProductImage(ProductModel product) {
    final url = product.absoluteImageUrl;
    if (url == null) {
      return Container(
        color: AppConstants.background,
        child: const Icon(
          Icons.fastfood_rounded,
          size: 30,
          color: AppConstants.textLight,
        ),
      );
    }

    return Image.network(
      url,
      fit: BoxFit.cover,
      // A broken image must not blank the tile — the name and price still
      // have to be tappable.
      errorBuilder: (_, _, _) => Container(
        color: AppConstants.background,
        child: const Icon(
          Icons.fastfood_rounded,
          size: 30,
          color: AppConstants.textLight,
        ),
      ),
    );
  }

  Widget _buildCartBar() {
    if (_cart.isEmpty) return const SizedBox.shrink();

    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        decoration: BoxDecoration(
          color: AppConstants.surface,
          border: const Border(top: BorderSide(color: Color(0xFFE5E7EB))),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 14,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: _openCartSheet,
                borderRadius: BorderRadius.circular(9),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(
                            '$_itemCount ${_itemCount == 1 ? "item" : "items"}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppConstants.textMedium,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.keyboard_arrow_up_rounded,
                            size: 17,
                            color: AppConstants.textMedium,
                          ),
                        ],
                      ),
                      Text(
                        AppConstants.money(_grandTotal),
                        style: GoogleFonts.inter(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.textDark,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.green,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppConstants.green.withValues(
                  alpha: 0.5,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 15,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      widget.submitLabel,
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _openCartSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        // The sheet edits the same cart the page behind it shows, so both have
        // to repaint: setModalState redraws the sheet, setState the page.
        builder: (sheetContext, setModalState) {
          void update(VoidCallback action) {
            setModalState(action);
            setState(() {});
          }

          return _buildCartSheet(sheetContext, update);
        },
      ),
    );
  }

  Widget _buildCartSheet(
    BuildContext sheetContext,
    void Function(VoidCallback) update,
  ) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(sheetContext).size.height * 0.78,
      ),
      decoration: const BoxDecoration(
        color: AppConstants.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: AppConstants.borderMedium,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
            child: Row(
              children: [
                Text(
                  'Order',
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.textDark,
                  ),
                ),
                const Spacer(),
                Text(
                  '$_itemCount ${_itemCount == 1 ? "item" : "items"}',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppConstants.textMedium,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppConstants.border),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: _cart.length,
              separatorBuilder: (_, _) => const Divider(
                height: 1,
                indent: 18,
                endIndent: 18,
                color: AppConstants.border,
              ),
              itemBuilder: (_, index) {
                final item = _cart[index];
                return _buildCartLine(item, update, sheetContext);
              },
            ),
          ),
          const Divider(height: 1, color: AppConstants.border),
          if (widget.askForCustomer)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              child: TextField(
                controller: _customerCtrl,
                decoration: InputDecoration(
                  labelText: 'Customer name (optional)',
                  labelStyle: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppConstants.textMedium,
                  ),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
            child: Column(
              children: [
                _totalRow('Subtotal', _subtotal),
                const SizedBox(height: 5),
                _totalRow(
                  'Tax (${_taxPercentage.toStringAsFixed(0)}%)',
                  _taxAmount,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 9),
                  child: Divider(height: 1, color: AppConstants.border),
                ),
                _totalRow('Total', _grandTotal, emphasise: true),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          Navigator.of(sheetContext).pop();
                          _submit();
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Text(
                    widget.submitLabel,
                    style: GoogleFonts.inter(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCartLine(
    CartItem item,
    void Function(VoidCallback) update,
    BuildContext sheetContext,
  ) {
    final combos = item.product.isCombo
        ? item.product.comboItems
        : <ProductModel>[];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.product.name,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  AppConstants.money(item.unitPrice),
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.textLight,
                  ),
                ),

                // The same sub-lines the kitchen ticket will carry, so what the
                // waiter confirms on screen is what the kitchen reads.
                ...combos.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(top: 2, left: 2),
                    child: Text(
                      '> ${c.name}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.amber,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                ...item.modifierCounts.entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(top: 2, left: 2),
                    child: Text(
                      entry.value > 1
                          ? '• ${entry.key} (x${entry.value})'
                          : '• ${entry.key}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.violet,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _qtyButton(Icons.remove_rounded, () {
            update(() {
              item.quantity--;
              if (item.quantity <= 0) _cart.remove(item);
            });
            // Emptying the cart from inside the sheet leaves nothing to show,
            // so the sheet closes rather than sitting there blank.
            if (_cart.isEmpty) Navigator.of(sheetContext).pop();
          }),
          SizedBox(
            width: 34,
            child: Text(
              '${item.quantity}',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppConstants.textDark,
              ),
            ),
          ),
          _qtyButton(Icons.add_rounded, () => update(() => item.quantity++)),
          SizedBox(
            width: 74,
            child: Text(
              AppConstants.money(item.lineTotal),
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppConstants.textDark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A null [onTap] renders the button greyed and inert — used for "minus" at
  /// zero, where the alternative is a button that looks live but does nothing.
  Widget _qtyButton(IconData icon, VoidCallback? onTap) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: AppConstants.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Icon(
          icon,
          size: 16,
          color: enabled ? AppConstants.textDark : AppConstants.textLight,
        ),
      ),
    );
  }

  Widget _totalRow(String label, double value, {bool emphasise = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: emphasise ? 15 : 13,
            fontWeight: emphasise ? FontWeight.w800 : FontWeight.w500,
            color: emphasise ? AppConstants.textDark : AppConstants.textMedium,
          ),
        ),
        Text(
          AppConstants.money(value),
          style: GoogleFonts.inter(
            fontSize: emphasise ? 17 : 13,
            fontWeight: emphasise ? FontWeight.w800 : FontWeight.w600,
            color: emphasise ? AppConstants.green : AppConstants.textDark,
          ),
        ),
      ],
    );
  }
}
