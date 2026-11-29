import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import '../models/tax_model.dart';
import '../services/pos_service.dart';
import '../services/settings_service.dart';
import '../state/product_catalog.dart';
import '../utils/cart_signature.dart';
import '../utils/kitchen_delta.dart';
import '../utils/order_pricing.dart';
import '../widgets/modifier_selection_dialogs.dart';
import '../widgets/out_of_stock_overlay.dart';
import '../widgets/product_image.dart';
import '../widgets/product_sync_required_dialog.dart';
import '../widgets/refresh_products_button.dart';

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

  /// The order this table already has open, when it has one.
  ///
  /// Its lines are loaded into the cart, so a waiter returning to a seated
  /// table sees what the party has already ordered and can add to it, raise or
  /// lower a quantity, or take something off. The orders API replaces a table's
  /// lines with whatever is sent, so without this the round would arrive as the
  /// table's entire order and delete the rest of the meal.
  ///
  /// Its `kitchen_sent_items` are loaded too, which is what the Kitchen In
  /// button reads to decide whether it is orange.
  final Map<String, dynamic>? existingOrder;

  /// Whether the send button reads as a Kitchen In control: orange while the
  /// kitchen is owed something, grey once it is not.
  ///
  /// True for dine-in, where the same table is sent to over and over and "is
  /// there anything left to send" is a real question. A quick sale is rung once
  /// and gone, so its button stays the plain green primary action — colouring
  /// it by a state that is always the same would be noise.
  final bool kitchenInStyling;

  /// Sends the order. Returns the backend's response map so this screen can
  /// report the order number. The caller owns the order type and status.
  final Future<Map<String, dynamic>> Function(
    List<CartItem> items,
    String? customerName,
  )
  onSubmit;

  /// Optional callback receiving the computed [OrderPricingBreakdown] (multi-tax
  /// and round-off) so submitted totals match displayed totals to the paisa.
  final Future<Map<String, dynamic>> Function(
    List<CartItem> items,
    String? customerName,
    OrderPricingBreakdown pricing,
  )?
  onSubmitWithPricing;

  const OrderComposerScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.submitLabel,
    required this.onSubmit,
    this.onSubmitWithPricing,
    this.askForCustomer = false,
    this.existingOrder,
    this.kitchenInStyling = false,
  });

  @override
  State<OrderComposerScreen> createState() => _OrderComposerScreenState();
}

class _OrderComposerScreenState extends State<OrderComposerScreen> {
  final List<CartItem> _cart = [];
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _customerCtrl = TextEditingController();

  /// The menu comes from the shared catalogue, not from this screen.
  ///
  /// This used to fetch categories and products in `initState`, and refetch the
  /// products on every category chip and every debounced keystroke — so a
  /// waiter opening eight tables downloaded the menu eight times, and typing
  /// "chi" cost a round trip before anything appeared. All three are now local.
  final ProductCatalog _catalog = ProductCatalog.instance;

  int? _selectedCategoryId = kAllCategories;
  bool _isSubmitting = false;

  /// Whether the existing order has been read into the cart yet.
  ///
  /// A stored line is only a product id until there is a catalogue to look it
  /// up in, so hydration waits for one — see [_hydrateWhenReady].
  bool _hydrated = false;

  List<CategoryModel> get _categories => _catalog.categories;
  List<ProductModel> get _products =>
      _catalog.filter(categoryId: _selectedCategoryId, query: _searchCtrl.text);

  /// What the kitchen has already been told about this table, by
  /// [CartItem.kitchenKey]. Empty for a fresh table and for every quick sale.
  Map<String, int> _kitchenSent = {};

  double _taxPercentage = 5.0;
  TaxGroupModel? _activeTaxGroup;
  bool _roundOffEnabled = false;
  String _roundOffType = SettingsService.kRoundOffTypeUp;
  double _roundOffValue = 0.05;
  bool _showProductImages = true;
  int _gridColumns = 2;

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_onCatalogChanged);
    SettingsService.instance.syncRevision.addListener(_onSettingsChanged);
    SettingsService.instance.activeTaxGroupNotifier.addListener(
      _onSettingsChanged,
    );
    _loadSettings();
    // Cache-first, and a no-op once the catalogue is loaded. Opening a second
    // table issues no product request at all.
    _catalog.ensureLoaded();
    _hydrateWhenReady();
  }

  @override
  void dispose() {
    _catalog.removeListener(_onCatalogChanged);
    SettingsService.instance.syncRevision.removeListener(_onSettingsChanged);
    SettingsService.instance.activeTaxGroupNotifier.removeListener(
      _onSettingsChanged,
    );
    _searchCtrl.dispose();
    _customerCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = SettingsService.instance;
    final tax = await settings.getLocalTax();
    final taxGroup = await settings.getLocalActiveTaxGroup();
    final ro = await settings.getRoundOffSettings();
    final showImgs = await settings.getShowProductImages();
    final cols = await settings.getProductGridColumns();
    if (!mounted) return;
    setState(() {
      _taxPercentage = tax;
      _activeTaxGroup = taxGroup;
      _roundOffEnabled = ro.enabled;
      _roundOffType = ro.type;
      _roundOffValue = ro.value;
      _showProductImages = showImgs;
      _gridColumns = cols.clamp(2, 5);
    });
  }

  void _onSettingsChanged() {
    _loadSettings();
  }

  void _onCatalogChanged() {
    if (!mounted) return;
    setState(() {
      _hydrateWhenReady();
      if (_hydrated && _cart.isNotEmpty) {
        _reconcileCartWithCatalog(inSetState: true);
      }
    });
  }

  /// Loads the table's open order into the cart, once there is a catalogue.
  ///
  /// Hydration has to happen against the *whole* catalogue rather than a
  /// filtered view, so it reads `_catalog.productById` rather than the grid's
  /// current contents — a waiter who reopened a table with a category chip
  /// still selected would otherwise get stub lines for everything outside it.
  void _hydrateWhenReady() {
    if (_hydrated) return;
    if (_catalog.status != ProductCatalogStatus.ready) return;
    _hydrated = true;
    _hydrateFromExistingOrder();
  }

  /// Loads the table's open order into the cart.
  ///
  /// Called inside the same setState as the catalogue arriving, so the screen
  /// never renders an empty cart for a table that has one — a waiter who saw
  /// "0 items" for a seated table would reasonably start the order again.
  void _hydrateFromExistingOrder() {
    final order = widget.existingOrder;
    if (order == null) return;

    _kitchenSent = kitchenSentFromOrder(order);

    _cart.clear();
    final items = order['items'] as List<dynamic>? ?? [];
    for (final raw in items) {
      if (raw is! Map) continue;
      final line = Map<String, dynamic>.from(raw);

      final productId = line['product_id'] == null
          ? null
          : AppConstants.parseInt(line['product_id']);
      final storedName = line['product_name']?.toString() ?? 'Product';
      final price = AppConstants.parseDouble(line['price']);
      final quantity = AppConstants.parseInt(line['quantity']);
      if (quantity <= 0) continue;

      final match = productId == null ? null : _catalog.productById(productId);

      if (match == null) {
        // A dish that has since left the catalogue is still on the table and
        // still has to be cookable. The stored name already carries its
        // sub-lines, so it round-trips unchanged with no modifiers attached.
        _cart.add(
          CartItem(
            product: ProductModel(
              id: productId ?? 0,
              name: storedName,
              price: price,
            ),
            quantity: quantity,
          ),
        );
        continue;
      }

      // Structured combo selections
      final rawComboSel = line['combo_selections'];
      if (match.isCombo && rawComboSel is List && rawComboSel.isNotEmpty) {
        final combos = <SelectedComboItemConfig>[];
        for (final entry in rawComboSel) {
          if (entry is! Map) continue;
          final map = Map<String, dynamic>.from(entry);
          final incId = AppConstants.parseInt(
            map['included_product_id'] ?? map['product_id'],
          );
          final incName =
              (map['included_product_name'] ?? map['name'] ?? 'Item')
                  .toString();
          final incPrice = AppConstants.parseDouble(
            map['included_product_price'] ?? map['price'],
          );
          final incProd =
              (incId > 0 ? _catalog.productById(incId) : null) ??
              ProductModel(id: incId, name: incName, price: incPrice);
          final nestedMods = (map['modifiers'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map(
                (m) => SelectedModifierEntry.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList(growable: false);
          combos.add(
            SelectedComboItemConfig(
              includedProduct: incProd,
              selectedModifiers: nestedMods,
            ),
          );
        }
        final item = CartItem(
          product: match,
          quantity: quantity,
          comboSelections: combos,
        );
        _cart.add(
          (item.unitPrice - price).abs() >= 0.01
              ? item.copyWith(customPrice: price)
              : item,
        );
        continue;
      }

      // Structured centralized modifiers
      final rawMods = line['modifiers'];
      if (!match.isCombo && rawMods is List && rawMods.isNotEmpty) {
        final entries = rawMods
            .whereType<Map>()
            .map(
              (m) =>
                  SelectedModifierEntry.fromJson(Map<String, dynamic>.from(m)),
            )
            .toList(growable: false);
        final item = CartItem(
          product: match,
          quantity: quantity,
          modifierEntries: entries,
        );
        _cart.add(
          (item.unitPrice - price).abs() >= 0.01
              ? item.copyWith(customPrice: price)
              : item,
        );
        continue;
      }

      // Multiline combo fallback from stored product_name
      if (match.isCombo && storedName.contains('\n> ')) {
        final combos = _comboSelectionsFromStoredName(match, storedName);
        final item = CartItem(
          product: match,
          quantity: quantity,
          comboSelections: combos,
        );
        _cart.add(
          (item.unitPrice - price).abs() >= 0.01
              ? item.copyWith(customPrice: price)
              : item,
        );
        continue;
      }

      final parsedLegacy = _modifiersFromStoredName(match, storedName);
      final item = CartItem(
        product: match,
        quantity: quantity,
        selectedModifiers: parsedLegacy,
      );
      _cart.add(
        (item.unitPrice - price).abs() >= 0.01
            ? item.copyWith(customPrice: price)
            : item,
      );
    }
  }

  List<SelectedComboItemConfig> _comboSelectionsFromStoredName(
    ProductModel comboProduct,
    String storedName,
  ) {
    final configs = <SelectedComboItemConfig>[];
    ProductModel? currentInc;
    var currentMods = <SelectedModifierEntry>[];

    void flushCurrent() {
      if (currentInc == null) return;
      configs.add(
        SelectedComboItemConfig(
          includedProduct: currentInc!,
          selectedModifiers: currentMods,
        ),
      );
      currentInc = null;
      currentMods = <SelectedModifierEntry>[];
    }

    for (final rawLine in storedName.split('\n').skip(1)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('>')) {
        flushCurrent();
        final name = line.substring(1).trim();
        ProductModel? matched;
        for (final ci in comboProduct.comboItems) {
          if (ci.name == name) {
            matched = ci;
            break;
          }
        }
        currentInc =
            matched ?? ProductModel(id: 0, name: name, price: 0.0);
        continue;
      }
      if (currentInc != null && line.startsWith('•')) {
        var modText = line.substring(1).trim();
        var modPrice = 0.0;
        final priceMatch = RegExp(r'\(\+[^0-9]*([0-9]+(?:\.[0-9]+)?)\)$')
            .firstMatch(modText);
        if (priceMatch != null) {
          modPrice = double.tryParse(priceMatch.group(1)!) ?? 0.0;
          modText = modText.substring(0, priceMatch.start).trim();
        }
        var qty = 1;
        final qtyMatch = RegExp(r'^(.*?)\s*(?:\(x(\d+)\)|x(\d+))$')
            .firstMatch(modText);
        if (qtyMatch != null) {
          modText = qtyMatch.group(1)!.trim();
          qty = int.tryParse(qtyMatch.group(2) ?? qtyMatch.group(3) ?? '1') ?? 1;
        }
        if (modText.isNotEmpty) {
          currentMods.add(
            SelectedModifierEntry(
              modifierName: modText,
              unitPrice: qty > 0 ? modPrice / qty : modPrice,
              quantity: qty,
              includedProductId: currentInc!.id > 0 ? currentInc!.id : null,
              includedProductName: currentInc!.name,
            ),
          );
        }
      }
    }
    flushCurrent();
    return configs;
  }

  /// Rebuilds a line's chosen extras from the name the order stored.
  ///
  /// Modifiers survive a round trip only as `• Extra cheese (x2)` sub-lines
  /// inside `product_name`; the order tables have nowhere else to put them.
  /// Getting this wrong is not cosmetic — the extras are part of the line's
  /// kitchen identity, so a dish restored without them looks like a different
  /// dish and the counter's next Kitchen In would cook it twice.
  static List<ProductModifierModel> _modifiersFromStoredName(
    ProductModel product,
    String storedName,
  ) {
    // A combo's contents come from the product, not from a choice, and
    // CartItem.formattedName regenerates them.
    if (product.isCombo) return const [];

    final restored = <ProductModifierModel>[];

    for (final rawLine in storedName.split('\n').skip(1)) {
      var line = rawLine.trim();
      if (line.isEmpty || line.startsWith('>')) continue;
      if (line.startsWith('•')) line = line.substring(1).trim();

      var count = 1;
      final match = RegExp(r'^(.*?)\s*\(x(\d+)\)$').firstMatch(line);
      if (match != null) {
        line = match.group(1)!.trim();
        count = int.tryParse(match.group(2)!) ?? 1;
      }
      if (line.isEmpty) continue;

      final known = product.modifiers.where((m) => m.name == line);
      final modifier = known.isNotEmpty
          ? known.first
          : ProductModifierModel(name: line, price: 0);

      // One entry per unit — the same shape the modifier popup produces.
      for (var i = 0; i < count; i++) {
        restored.add(modifier);
      }
    }

    return restored;
  }

  /// Redraws the grid against the catalogue already in memory.
  ///
  /// No debounce, because there is nothing to debounce any more: this used to
  /// fire a request per keystroke and wait 350ms to avoid firing several, which
  /// meant the grid lagged a third of a second behind the waiter's thumb even
  /// when the answer was three items long. Filtering 5,000 cached products is
  /// one pass over a prebuilt index, so it can simply happen per character.
  void _onSearchChanged(String _) => setState(() {});

  // ── Cart ──────────────────────────────────────────

  double get _subtotal =>
      _cart.fold<double>(0, (sum, item) => sum + item.lineTotal);
  OrderPricingBreakdown get _pricing => OrderPricing.computeTotals(
        subtotal: _subtotal,
        taxPercentage: _taxPercentage,
        taxGroup: _activeTaxGroup,
        roundOffEnabled: _roundOffEnabled,
        roundOffType: _roundOffType,
        roundOffValue: _roundOffValue,
        items: _cart
            .map(
              (i) => OrderPricingItem(
                productId: i.product.id > 0 ? i.product.id : null,
                lineSubtotal: i.lineTotal,
              ),
            )
            .toList(growable: false),
      );

  double get _grandTotal => _pricing.payableAmount;
  int get _itemCount => _cart.fold<int>(0, (sum, item) => sum + item.quantity);

  /// The cart collapsed the way the kitchen counts it.
  Map<String, int> get _kitchenCurrent {
    final out = <String, int>{};
    for (final item in _cart) {
      out[item.kitchenKey] = (out[item.kitchenKey] ?? 0) + item.quantity;
    }
    return out;
  }

  /// Whether sending would tell the kitchen anything it does not already know.
  ///
  /// Drives the colour of the send button and whether pressing it does
  /// anything. On a table with no open order — and on every quick sale — the
  /// kitchen knows nothing, so any cart at all is pending.
  bool get _hasPendingKitchenWork =>
      hasPendingKitchenChanges(_kitchenCurrent, _kitchenSent);

  /// Tapping a plain product adds it; combos and products with Modifier Sets or
  /// legacy per-product modifiers open the matching customization dialog first.
  Future<void> _onProductTapped(ProductModel product) async {
    if (!product.isSellable) return;

    if (product.isCombo) {
      final result = await ComboModifierSelectionDialog.show(
        context,
        comboProduct: product,
        resolveModifierSets: _catalog.getModifierSetsForProduct,
      );
      if (!mounted || result == null) return;
      _addToCart(
        product,
        comboSelections: result.comboSelections,
        quantity: result.quantity,
      );
      return;
    }

    final modifierSets = _catalog.getModifierSetsForProduct(product);
    if (modifierSets.isNotEmpty) {
      final entries = await ProductModifierSelectionDialog.show(
        context,
        product: product,
        modifierSets: modifierSets,
      );
      if (!mounted || entries == null) return;
      _addToCart(product, modifierEntries: entries);
      return;
    }

    if (product.isModifier && product.modifiers.isNotEmpty) {
      _openModifierPopup(product);
    } else {
      _addToCart(product);
    }
  }

  void _addToCart(
    ProductModel product, {
    List<ProductModifierModel>? chosenModifiers,
    List<SelectedModifierEntry>? modifierEntries,
    List<SelectedComboItemConfig>? comboSelections,
    int quantity = 1,
  }) {
    if (!product.isSellable || quantity <= 0) return;
    setState(() {
      final incoming = CartItem(
        product: product,
        quantity: quantity,
        selectedModifiers:
            chosenModifiers ??
            (product.isModifier && modifierEntries == null
                ? List.of(product.modifiers)
                : null),
        modifierEntries: modifierEntries ?? const [],
        comboSelections: comboSelections ?? const [],
      );

      final existing = _cart.indexWhere(
        (i) => i.signature == incoming.signature,
      );
      if (existing >= 0) {
        _cart[existing].quantity += quantity;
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
                  _addToCart(product, chosenModifiers: chosen);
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

  bool _reconcileCartWithCatalog({bool inSetState = false}) {
    var changed = false;
    final byId = {
      for (final p in _catalog.products) p.id: p,
    };
    final allMods = _catalog.modifiers;
    final allSets = _catalog.modifierSets;
    final nextCart = <CartItem>[];

    for (final item in _cart) {
      final sentQty = _kitchenSent[item.kitchenKey] ?? 0;
      final fresh = byId[item.product.id];
      if (sentQty <= 0 &&
          (fresh == null || !fresh.isActive || fresh.isOutOfStock)) {
        changed = true;
        continue;
      }

      if (sentQty > 0) {
        nextCart.add(item);
        continue;
      }

      final reconciled = reconcileCartItemWithCatalog(
        product: item.product,
        modifierEntries: item.modifierEntries,
        comboSelections: item.comboSelections,
        legacyModifiers: item.selectedModifiers,
        currentCustomPrice: item.unitPrice,
        allModifiers: allMods,
        allModifierSets: allSets,
        productLookup: (id) => byId[id],
      );
      if (reconciled.changed) {
        changed = true;
      }

      nextCart.add(
        CartItem(
          product: reconciled.product,
          quantity: item.quantity,
          selectedModifiers: List.from(item.selectedModifiers),
          modifierEntries: reconciled.modifierEntries,
          comboSelections: reconciled.comboSelections,
          customPrice: item.customPrice != null ? reconciled.customPrice : null,
        ),
      );
    }

    void applyCart() {
      _cart
        ..clear()
        ..addAll(nextCart);
    }

    if (inSetState) {
      applyCart();
    } else if (changed || nextCart.length != _cart.length) {
      setState(applyCart);
    }
    return changed;
  }

  String? _validateCartModifiers() {
    for (final item in _cart) {
      final sentQty = _kitchenSent[item.kitchenKey] ?? 0;
      if (sentQty > 0 && item.quantity <= sentQty) continue;
      if (item.modifierEntries.isEmpty &&
          item.comboSelections.isEmpty &&
          _catalog.getModifierSetsForProduct(item.product).isEmpty) {
        continue;
      }
      final err = validateCartItemModifiersAfterSync(
        product: item.product,
        modifierEntries: item.modifierEntries,
        comboSelections: item.comboSelections,
        getSetsForProduct: _catalog.getModifierSetsForProduct,
      );
      if (err != null) return err;
    }
    return null;
  }

  Future<void> _submit() async {
    if (_cart.isEmpty) return;

    if (!_hasPendingKitchenWork) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('The kitchen already has everything on this table.'),
          backgroundColor: AppConstants.textDark,
        ),
      );
      return;
    }

    // Validate centralized Modifier Set rules before sync / submission.
    final preValidationErr = _validateCartModifiers();
    if (preValidationErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(preValidationErr),
          backgroundColor: AppConstants.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Terminal-based product, modifier & modifier-set synchronization check
    // before Sub-Terminal Kitchen In or Pending Order submission.
    final syncGate = await checkSubTerminalProductSync(context);
    if (!mounted || syncGate == SubTerminalSyncGateResult.cancelled) return;
    if (syncGate == SubTerminalSyncGateResult.synced) {
      final changed = _reconcileCartWithCatalog();
      if (changed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Menu synchronized. Cart updated with latest items, modifiers, and prices — please review and submit again.',
            ),
            backgroundColor: AppConstants.green,
          ),
        );
        return;
      }
      if (_cart.isEmpty) return;
      final postValidationErr = _validateCartModifiers();
      if (postValidationErr != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(postValidationErr),
            backgroundColor: AppConstants.orange,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    setState(() => _isSubmitting = true);

    final customer =
        widget.askForCustomer && _customerCtrl.text.trim().isNotEmpty
        ? _customerCtrl.text.trim()
        : null;
    final itemsSnapshot = List<CartItem>.of(_cart);
    final result = widget.onSubmitWithPricing != null
        ? await widget.onSubmitWithPricing!(itemsSnapshot, customer, _pricing)
        : await widget.onSubmit(itemsSnapshot, customer);

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result['success'] == true) {
      Navigator.of(context).pop(result);
    } else {
      final syncEx = ProductSyncRequiredException.tryFromResponseMap(result);
      if (syncEx != null || result['sync_required'] == true) {
        final pendingProducts = syncEx?.pendingProductIds ?? const <int>[];
        final pendingMods = syncEx?.pendingModifierIds ?? const <int>[];
        final pendingSets = syncEx?.pendingModifierSetIds ?? const <int>[];
        final gate = await checkSubTerminalProductSync(
          context,
          forcePrompt: true,
          pendingCount:
              syncEx?.pendingCount ?? AppConstants.parseInt(result['pending_count']),
          message: syncEx?.message ?? result['message']?.toString(),
          pendingProductIds: pendingProducts,
          pendingModifierIds: pendingMods,
          pendingModifierSetIds: pendingSets,
          hasModifierChanges: pendingMods.isNotEmpty || pendingSets.isNotEmpty,
        );
        if (mounted && gate == SubTerminalSyncGateResult.synced) {
          _reconcileCartWithCatalog();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Menu synchronized. Please review your order and tap again to submit.',
              ),
              backgroundColor: AppConstants.green,
            ),
          );
        }
        return;
      }
      if (result['register_closed'] == true) {
        showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.lock_outline_rounded, color: Color(0xFFD97706)),
              const SizedBox(width: 10),
              Text(
                'Cash Register Closed',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ],
          ),
          content: Text(
            result['message']?.toString() ??
                'Cash Register is not opened for today. Please open the Cash Register from the Primary Terminal before proceeding with cash sales.',
            style: GoogleFonts.inter(fontSize: 13.5),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.green,
                foregroundColor: Colors.white,
              ),
              child: const Text('OK'),
            ),
          ],
        ),
      );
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
        // Same button, same corner, on every screen the catalogue reaches.
        actions: const [RefreshProductsButton()],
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
                  onPressed: () => setState(_searchCtrl.clear),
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
      onSelected: (_) => setState(() => _selectedCategoryId = id),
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
    // Only a genuinely empty screen gets the spinner. A Refresh running over a
    // catalogue that is already here leaves the menu up and shows its progress
    // in the app bar button instead.
    if (_catalog.isInitialLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppConstants.green),
      );
    }

    final products = _products;
    if (products.isEmpty) {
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
              // An empty catalogue plus an error is a load that failed, not a
              // shop with nothing to sell — and the two send a waiter looking
              // for different problems.
              _catalog.products.isEmpty && _catalog.lastError != null
                  ? 'Could not load products. Tap ↻ to try again.'
                  : _searchCtrl.text.isEmpty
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
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _gridColumns,
        crossAxisSpacing: 11,
        mainAxisSpacing: 11,
        childAspectRatio: 0.86,
      ),
      itemCount: products.length,
      itemBuilder: (_, index) => _buildProductCard(products[index]),
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final quantity = _quantityOf(product);
    final resolvedSets = _catalog.getModifierSetsForProduct(product);
    final isCombo = product.isCombo;
    final hasComboItems = isCombo && product.comboItems.isNotEmpty;
    final hasComboModifiers = isCombo &&
        product.comboItems
            .any((ci) => _catalog.getModifierSetsForProduct(ci).isNotEmpty);
    final isModifier = resolvedSets.isNotEmpty ||
        (product.isModifier && product.modifiers.isNotEmpty);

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
                    if (hasComboItems)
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
                        if (hasComboModifiers || isModifier) ...[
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
    final fallback = Container(
      color: AppConstants.background,
      child: const Icon(
        Icons.fastfood_rounded,
        size: 30,
        color: AppConstants.textLight,
      ),
    );
    if (!_showProductImages) {
      return fallback;
    }
    return ProductImage(
      product: product,
      fit: BoxFit.cover,
      fallback: fallback,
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
            // Orange when the kitchen is owed something — a dish added, a
            // quantity changed either way, a line taken off — and grey when it
            // is not. Same reading as the Kitchen In button on the counter's
            // POS, because it is the same question: does the kitchen's copy of
            // this table match what is on screen?
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: !widget.kitchenInStyling
                    ? AppConstants.green
                    : _hasPendingKitchenWork
                        ? AppConstants.orange
                        : AppConstants.textLight,
                foregroundColor: Colors.white,
                disabledBackgroundColor: (widget.kitchenInStyling
                        ? AppConstants.orange
                        : AppConstants.green)
                    .withValues(alpha: 0.5),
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
            child: Builder(
              builder: (_) {
                final pricing = _pricing;
                return Column(
                  children: [
                    _totalRow('Subtotal', pricing.subtotal),
                    const SizedBox(height: 5),
                    if (pricing.hasDetailedTaxes)
                      for (final t in pricing.taxBreakdown) ...[
                        _totalRow(t.displayLabel, t.taxAmount),
                        const SizedBox(height: 4),
                      ]
                    else
                      _totalRow(
                        'Tax (${formatTaxPercentLabel(pricing.taxPercentage)}%)',
                        pricing.taxAmount,
                      ),
                    if (pricing.hasRoundOff) ...[
                      const SizedBox(height: 4),
                      _totalRow(
                        'Round Off',
                        pricing.roundOffAmount,
                        signed: true,
                      ),
                    ],
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 9),
                      child: Divider(height: 1, color: AppConstants.border),
                    ),
                    _totalRow('Total', pricing.payableAmount, emphasise: true),
                  ],
                );
              },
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
                Padding(
                  padding: const EdgeInsets.only(top: 2, left: 2),
                  child: CartCustomizationLinesView(item: item, dense: true),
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

  Widget _totalRow(
    String label,
    double value, {
    bool emphasise = false,
    bool signed = false,
  }) {
    final valueText = signed
        ? '${value >= 0 ? '+' : '-'}${AppConstants.money(value.abs())}'
        : AppConstants.money(value);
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
          valueText,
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
