import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/category_model.dart';
import '../models/product_model.dart';
import '../services/category_service.dart';
import '../services/product_lookup_service.dart';
import '../services/product_service.dart';
import '../state/product_catalog.dart';
import '../widgets/app_dropdown.dart';
import '../widgets/image_upload_field.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen>
    with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  List<ProductModel> _products = [];
  List<ProductModel> _allAvailableProducts = [];
  List<CategoryModel> _allCategories = [];
  InventoryStats _stats = InventoryStats();
  int _currentPage = 1;
  int _totalPages = 1;
  int _totalCount = 0;
  final int _limit = 40;
  String _searchQuery = '';
  String _selectedStatusFilter = '';
  final TextEditingController _searchCtrl = TextEditingController();

  // Slide-out Drawer Animation Controller
  late AnimationController _drawerAnimCtrl;
  late Animation<Offset> _drawerSlideAnim;
  bool _isDrawerOpen = false;
  ProductModel? _editingProduct;

  // Product Type State ('normal' | 'modifier' | 'combo')
  String _currentProductType = 'normal';

  // Drawer Form Controllers
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _subtitleCtrl = TextEditingController();
  /// Doubles as the product's barcode value — the label carries the SKU and a
  /// scan reads it straight back. There is no separate barcode field, because
  /// there is no separate barcode.
  final _skuCtrl = TextEditingController();

  final _brandCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();

  /// URL of the uploaded product image, set by [ImageUploadField]. Images only
  /// ever arrive by uploading a file from the device — never by pasting a link.
  String? _productImageUrl;
  int? _selectedCategoryId;
  String _productStatus = 'Active';
  bool _isSavingProduct = false;

  /// Products whose availability toggle is mid-flight, so the row can show a
  /// spinner and refuse a second tap before the first has landed.
  final Set<int> _togglingStockIds = {};

  // Modifier Controllers (for 'modifier' product type)
  final List<TextEditingController> _modNameCtrls = [];
  final List<TextEditingController> _modPriceCtrls = [];

  // Combo Selection (for 'combo' product type)
  List<int> _selectedComboItemIds = [];

  @override
  void initState() {
    super.initState();
    _drawerAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _drawerSlideAnim =
        Tween<Offset>(begin: const Offset(1.0, 0.0), end: Offset.zero).animate(
          CurvedAnimation(parent: _drawerAnimCtrl, curve: Curves.easeInOut),
        );

    _fetchData();
  }

  @override
  void dispose() {
    _drawerAnimCtrl.dispose();
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _subtitleCtrl.dispose();
    _skuCtrl.dispose();
    _brandCtrl.dispose();
    _priceCtrl.dispose();
    _clearModifierControllers();
    super.dispose();
  }

  void _clearModifierControllers() {
    for (var c in _modNameCtrls) {
      c.dispose();
    }
    for (var c in _modPriceCtrls) {
      c.dispose();
    }
    _modNameCtrls.clear();
    _modPriceCtrls.clear();
  }

  void _addModifierRow([String name = '', String price = '']) {
    setState(() {
      _modNameCtrls.add(TextEditingController(text: name));
      _modPriceCtrls.add(TextEditingController(text: price));
    });
  }

  void _removeModifierRow(int index) {
    if (index >= 0 && index < _modNameCtrls.length) {
      setState(() {
        _modNameCtrls[index].dispose();
        _modPriceCtrls[index].dispose();
        _modNameCtrls.removeAt(index);
        _modPriceCtrls.removeAt(index);
      });
    }
  }

  Future<void> _fetchData({int page = 1}) async {
    setState(() => _isLoading = true);

    // Fetch categories for product dropdown picker
    final catRes = await CategoryService.instance.getCategories(all: true);
    if (catRes['success'] == true) {
      _allCategories = catRes['categories'] as List<CategoryModel>;
    }

    // Fetch paginated products (40/page default, latest first)
    final res = await ProductService.instance.getProducts(
      page: page,
      limit: _limit,
      search: _searchQuery,
      status: _selectedStatusFilter,
    );

    // Fetch all products for combo selection
    final allProdsRes = await ProductService.instance.getProducts(limit: 200);
    if (allProdsRes['success'] == true) {
      _allAvailableProducts = allProdsRes['products'] as List<ProductModel>;
    }

    if (!mounted) return;

    if (res['success'] == true) {
      final pagination = res['pagination'] as Map<String, dynamic>? ?? {};
      setState(() {
        _products = res['products'] as List<ProductModel>;
        _stats = res['stats'] as InventoryStats;
        _currentPage = pagination['page'] as int? ?? page;
        _totalPages = pagination['totalPages'] as int? ?? 1;
        _totalCount = pagination['total'] as int? ?? _products.length;
        _isLoading = false;
      });
    } else {
      setState(() => _isLoading = false);
      _showSnackBar(res['message'] ?? 'Failed to load products', isError: true);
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

  // ── PRODUCT TYPE SELECTION MODAL ──
  void _showProductTypeSelectionDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.all(24),
        title: Column(
          children: [
            Text(
              'Select Product Type',
              style: GoogleFonts.inter(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppConstants.posTextDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Choose what type of product you would like to create:',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.posTextMedium,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              // Option 1: Normal Product
              _productTypeOptionCard(
                title: 'Normal Product',
                description:
                    'Existing product flow for standard inventory items.',
                icon: Icons.inventory_2_outlined,
                color: AppConstants.posGreen,
                onTap: () {
                  Navigator.pop(ctx);
                  _openProductDrawer(productType: 'normal');
                },
              ),
              const SizedBox(height: 14),

              // Option 2: Product with Modifiers
              _productTypeOptionCard(
                title: 'Product with Modifiers',
                description:
                    'Allows adding customizable options/modifiers with individual prices.',
                icon: Icons.tune_rounded,
                color: const Color(0xFF8B5CF6),
                onTap: () {
                  Navigator.pop(ctx);
                  _openProductDrawer(productType: 'modifier');
                },
              ),
              const SizedBox(height: 14),

              // Option 3: Combo Product
              _productTypeOptionCard(
                title: 'Combo Product',
                description:
                    'Create a combo bundle by selecting Normal Products and Modifier Products.',
                icon: Icons.fastfood_rounded,
                color: const Color(0xFFF59E0B),
                onTap: () {
                  Navigator.pop(ctx);
                  _openProductDrawer(productType: 'combo');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _productTypeOptionCard({
    required String title,
    required String description,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.2), width: 1.5),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: color),
            ],
          ),
        ),
      ),
    );
  }

  // ── RIGHT SIDE SLIDE-OUT DRAWER CONTROLS ──
  void _openProductDrawer({
    ProductModel? product,
    String productType = 'normal',
  }) {
    _clearModifierControllers();
    setState(() {
      _editingProduct = product;
      _currentProductType = product != null ? product.productType : productType;
      _nameCtrl.text = product?.name ?? '';
      _subtitleCtrl.text = product?.subtitle ?? '';
      _skuCtrl.text = product?.sku ?? '';
      _brandCtrl.text = product?.brand ?? '';
      _priceCtrl.text = product != null ? product.price.toString() : '';
      _productImageUrl = product?.imageUrl;
      _selectedCategoryId = product?.categoryId;
      _productStatus = product?.status ?? 'Active';

      // Populate Modifiers if Editing or creating a Modifier Product
      if (_currentProductType == 'modifier') {
        if (product != null && product.modifiers.isNotEmpty) {
          for (var mod in product.modifiers) {
            _modNameCtrls.add(TextEditingController(text: mod.name));
            _modPriceCtrls.add(
              TextEditingController(text: mod.price.toString()),
            );
          }
        } else {
          _modNameCtrls.add(TextEditingController());
          _modPriceCtrls.add(TextEditingController());
        }
      }

      // Populate Combo Selection
      if (_currentProductType == 'combo') {
        _selectedComboItemIds = product != null
            ? product.comboItems.map((c) => c.id).toList()
            : [];
      }

      _isDrawerOpen = true;
    });
    _drawerAnimCtrl.forward();
  }

  void _closeProductDrawer() {
    _drawerAnimCtrl.reverse().then((_) {
      if (mounted) {
        setState(() {
          _isDrawerOpen = false;
          _editingProduct = null;
          _clearModifierControllers();
          _selectedComboItemIds.clear();
        });
      }
    });
  }

  Future<void> _saveProduct() async {
    if (!_formKey.currentState!.validate()) return;

    // Validate Modifiers if Product with Modifiers
    List<Map<String, dynamic>>? modifiersPayload;
    if (_currentProductType == 'modifier') {
      modifiersPayload = [];
      for (int i = 0; i < _modNameCtrls.length; i++) {
        final name = _modNameCtrls[i].text.trim();
        final priceStr = _modPriceCtrls[i].text.trim();
        if (name.isNotEmpty) {
          final price = double.tryParse(priceStr) ?? 0.0;
          modifiersPayload.add({'name': name, 'price': price});
        }
      }
      if (modifiersPayload.isEmpty) {
        _showSnackBar(
          'Please add at least one modifier with a valid name.',
          isError: true,
        );
        return;
      }
    }

    // Validate Combo Selection if Combo Product
    if (_currentProductType == 'combo' && _selectedComboItemIds.isEmpty) {
      _showSnackBar(
        'Please select at least one product for the combo.',
        isError: true,
      );
      return;
    }

    setState(() => _isSavingProduct = true);

    final double price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    final String? imgUrl =
        (_productImageUrl != null && _productImageUrl!.isNotEmpty)
        ? _productImageUrl
        : null;

    final Map<String, dynamic> res;
    if (_editingProduct != null) {
      res = await ProductService.instance.updateProduct(
        id: _editingProduct!.id,
        name: _nameCtrl.text.trim(),
        subtitle: _subtitleCtrl.text.trim(),
        categoryId: _selectedCategoryId,
        sku: _skuCtrl.text.trim(),
        brand: _brandCtrl.text.trim(),
        price: price,
        status: _productStatus,
        imageUrl: imgUrl,
        productType: _currentProductType,
        modifiers: modifiersPayload,
        comboItemIds: _currentProductType == 'combo'
            ? _selectedComboItemIds
            : null,
      );
    } else {
      res = await ProductService.instance.addProduct(
        name: _nameCtrl.text.trim(),
        subtitle: _subtitleCtrl.text.trim(),
        categoryId: _selectedCategoryId,
        sku: _skuCtrl.text.trim(),
        brand: _brandCtrl.text.trim(),
        price: price,
        status: _productStatus,
        imageUrl: imgUrl,
        productType: _currentProductType,
        modifiers: modifiersPayload,
        comboItemIds: _currentProductType == 'combo'
            ? _selectedComboItemIds
            : null,
      );
    }

    if (!mounted) return;
    setState(() => _isSavingProduct = false);

    if (res['success'] == true) {
      // Scans are answered from a per-session cache. A price change, or a
      // barcode moved from one product to another, has to invalidate it or the
      // till would keep ringing up the copy taken before this edit.
      ProductLookupService.instance.clearCache();

      // The shared catalogue is corrected from the row the server just
      // confirmed — SQLite and the ordering screens both, without a request
      // between them. Applied from the response rather than the form, so a
      // value the server adjusted is what the till ends up selling at.
      final saved = res['product'];
      if (saved is Map) {
        ProductCatalog.instance.saveProduct(
          ProductModel.fromJson(Map<String, dynamic>.from(saved)),
        );
      } else {
        // No row came back, so there is nothing to apply. Fall back to a
        // re-sync the next time an ordering screen opens.
        ProductCatalog.instance.markStale();
      }

      _closeProductDrawer();
      _showSnackBar(
        res['message'] ??
            (_editingProduct != null
                ? 'Product updated successfully!'
                : 'Product added successfully!'),
      );
      _fetchData(page: _currentPage);
    } else {
      _showSnackBar(res['message'] ?? 'Failed to save product', isError: true);
    }
  }

  // ── CONFIRM DELETE DIALOG ──
  // ── AVAILABILITY TOGGLE ───────────────────────────────────────

  /// Flips one product between In Stock and Out of Stock.
  ///
  /// The row is updated from the product the server returns rather than from
  /// the value that was sent, so the list always shows what was actually
  /// stored — a rejected write leaves the old state visible instead of a lie.
  Future<void> _toggleStockStatus(ProductModel product) async {
    if (_togglingStockIds.contains(product.id)) return;

    setState(() => _togglingStockIds.add(product.id));

    final res = await ProductService.instance.updateStockStatus(
      id: product.id,
      outOfStock: product.isInStock,
    );

    if (!mounted) return;

    if (res['success'] == true) {
      final updated = res['product'] is Map<String, dynamic>
          ? ProductModel.fromJson(res['product'] as Map<String, dynamic>)
          : null;

      setState(() {
        _togglingStockIds.remove(product.id);
        if (updated != null) {
          final index = _products.indexWhere((p) => p.id == product.id);
          if (index >= 0) _products[index] = updated;
        }
      });

      // "Sold out" is the edit the floor needs fastest, so it goes straight
      // through to the cache and the ordering screens rather than waiting for
      // the next time one of them is opened.
      if (updated != null) {
        ProductCatalog.instance.saveProduct(updated);
      } else {
        ProductCatalog.instance.markStale();
      }

      _showSnackBar(
        updated != null && updated.isOutOfStock
            ? '${product.name} is now out of stock'
            : '${product.name} is back in stock',
      );
    } else {
      setState(() => _togglingStockIds.remove(product.id));
      _showSnackBar(
        res['message'] as String? ?? 'Could not update availability',
        isError: true,
      );
    }
  }

  /// Narrowest the table stays readable at. Below this the columns would be
  /// squeezed until badges and buttons clipped, so the row scrolls instead.
  static const double _minTableWidth = 900;

  /// Lets [table] scroll sideways when the card is narrower than
  /// [_minTableWidth], and fill the width normally when it is wider.
  ///
  /// Without this the Actions column's fixed 200px eats an ever larger share of
  /// a shrinking card until the flexible columns collapse and clip.
  Widget _horizontallyScrollable(Widget table) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < _minTableWidth
            ? _minTableWidth
            : constraints.maxWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: width, child: table),
        );
      },
    );
  }

  /// A compact icon button for the Actions column.
  ///
  /// IconButton's default 48px tap target is what overran the cell once the
  /// availability pill joined the row; this keeps a comfortable 34px target
  /// with no surrounding slack.
  Widget _iconAction({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }

  /// Green/red availability pill in the Actions column.
  ///
  /// A tappable indicator rather than a plain dot: the status and the control
  /// that changes it are the same thing, so there is nothing to hunt for when
  /// a dish sells out mid-service.
  Widget _buildStockToggle(ProductModel product) {
    final isBusy = _togglingStockIds.contains(product.id);
    final inStock = product.isInStock;
    final color = inStock ? AppConstants.posGreen : AppConstants.posRed;

    return Tooltip(
      message: inStock
          ? 'In stock — tap to mark out of stock'
          : 'Out of stock — tap to restore',
      child: MouseRegion(
        cursor: isBusy ? SystemMouseCursors.wait : SystemMouseCursors.click,
        child: GestureDetector(
          onTap: isBusy ? null : () => _toggleStockStatus(product),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isBusy)
                  SizedBox(
                    width: 9,
                    height: 9,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: color,
                    ),
                  )
                else
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                const SizedBox(width: 6),
                // Flexible so the label gives way on a narrow window instead
                // of forcing the row wider than the cell.
                Flexible(
                  child: Text(
                    inStock ? 'In Stock' : 'Out of Stock',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDeleteProduct(ProductModel product) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Product',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: AppConstants.posTextDark,
          ),
        ),
        content: Text(
          'Are you sure you want to delete "${product.name}"? This product will be permanently removed from the database.',
          style: GoogleFonts.inter(color: AppConstants.posTextMedium),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: AppConstants.posTextMedium),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isLoading = true);

              final res = await ProductService.instance.deleteProduct(
                product.id,
              );
              if (res['success'] == true) {
                // Otherwise a scan would keep resolving to the product that
                // has just been removed from the catalogue — and the ordering
                // screens would keep offering it for sale.
                ProductLookupService.instance.clearCache();
                ProductCatalog.instance.removeProduct(product.id);
                _showSnackBar('Product deleted successfully');
                _fetchData(page: _currentPage);
              } else {
                setState(() => _isLoading = false);
                _showSnackBar(
                  res['message'] ?? 'Failed to delete product',
                  isError: true,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posRed,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Delete',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: Stack(
        children: [
          // ── MAIN INVENTORY CONTENT ──
          Column(
            children: [
              _buildHeader(),
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppConstants.posGreen,
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildStatCardsRow(),
                            const SizedBox(height: 24),
                            _buildTableCard(),
                          ],
                        ),
                      ),
              ),
            ],
          ),

          // ── DIM OVERLAY WHEN RIGHT DRAWER IS OPEN ──
          if (_isDrawerOpen)
            GestureDetector(
              onTap: _closeProductDrawer,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                color: Colors.black.withValues(alpha: 0.3),
              ),
            ),

          // ── RIGHT SIDE SLIDE-OUT DRAWER FOR ADD / EDIT PRODUCT ──
          Align(
            alignment: Alignment.centerRight,
            child: SlideTransition(
              position: _drawerSlideAnim,
              child: _buildRightSideDrawer(),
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
          // Flexible: the title block had no flex, so on a narrower window the
          // long subtitle pushed the filter and Add button off the page.
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Product Management',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Manage your menu items, modifiers, combos, categories, and pricing.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: AppConstants.posTextMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),

          // Status Filter Dropdown
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              children: [
                Text(
                  'Show: ',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedStatusFilter.isEmpty
                        ? 'All'
                        : _selectedStatusFilter,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextDark,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'All', child: Text('All Items')),
                      DropdownMenuItem(
                        value: 'Active',
                        child: Text('Active Items'),
                      ),
                      DropdownMenuItem(
                        value: 'Inactive',
                        child: Text('Inactive Items'),
                      ),
                    ],
                    onChanged: (val) {
                      setState(() {
                        _selectedStatusFilter = (val == 'All' || val == null)
                            ? ''
                            : val;
                      });
                      _fetchData(page: 1);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),

          // Add Product Button (Triggers Product Type Selection Dialog)
          ElevatedButton.icon(
            onPressed: _showProductTypeSelectionDialog,
            icon: const Icon(Icons.add_rounded, size: 20, color: Colors.white),
            label: Text(
              'Add Product',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  // ── STAT CARDS ROW ──
  Widget _buildStatCardsRow() {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            title: 'TOTAL PRODUCTS',
            value: '${_stats.totalProducts}',
            icon: Icons.restaurant_menu_rounded,
            iconBg: const Color(0xFFEFF6FF),
            iconColor: const Color(0xFF3B82F6),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _statCard(
            title: 'CATEGORIES',
            value: '${_stats.totalCategories}',
            icon: Icons.category_rounded,
            iconBg: const Color(0xFFFDF4FF),
            iconColor: const Color(0xFFC084FC),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _statCard(
            title: 'ACTIVE ITEMS',
            value: '${_stats.activeItems}',
            icon: Icons.check_circle_rounded,
            iconBg: AppConstants.posGreenLight,
            iconColor: AppConstants.posGreen,
          ),
        ),
      ],
    );
  }

  Widget _statCard({
    required String title,
    required String value,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF0F0F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(width: 16),
          // Flexible so a narrow card ellipsises its label instead of
          // overflowing the tile.
          Flexible(
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextMedium,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.posTextDark,
                ),
              ),
            ],
          ),
          ),
        ],
      ),
    );
  }

  // ── INVENTORY TABLE CARD ──
  Widget _buildTableCard() {
    final startItem = _products.isEmpty ? 0 : (_currentPage - 1) * _limit + 1;
    final endItem = (_currentPage * _limit) > _totalCount
        ? _totalCount
        : (_currentPage * _limit);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF0F0F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x05000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Table Filter Controls Bar
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Text(
                  'All Items',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppConstants.posGreenLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$_totalCount items',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posGreen,
                    ),
                  ),
                ),
                const Spacer(),
                // Search Field
                SizedBox(
                  width: 260,
                  height: 40,
                  child: TextField(
                    controller: _searchCtrl,
                    style: GoogleFonts.inter(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Search product or SKU...',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 13,
                        color: AppConstants.posTextLight,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: Color(0xFF9CA3AF),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF9FAFB),
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                      ),
                    ),
                    onSubmitted: (val) {
                      _searchQuery = val;
                      _fetchData(page: 1);
                    },
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),

          // Product List Data Table
          _products.isEmpty
              ? Container(
                  padding: const EdgeInsets.all(40),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.search_off_rounded,
                        size: 48,
                        color: AppConstants.posTextLight,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No products found',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                )
              : _horizontallyScrollable(
                  Table(
                    // SKU column is hidden for now. Its width entry and both of
                    // its cells are commented out below rather than deleted;
                    // restoring it means uncommenting the three blocks and
                    // shifting these indices back up by one.
                    // Actions is fixed because its contents cannot shrink: the
                    // availability pill plus two icon buttons need ~200px, and
                    // anything less pushed the Delete button off the right edge.
                    // The product name column gives up the space instead — a long
                    // name wraps onto a second line rather than shoving the row.
                    //
                    // Below _minTableWidth the row scrolls sideways rather than
                    // squeezing cells until their contents clip.
                    columnWidths: const {
                      0: FlexColumnWidth(1.8), // Product Name
                      1: FlexColumnWidth(1.1), // Type
                      2: FlexColumnWidth(1.1), // Category
                      // 3: FlexColumnWidth(1.0), // SKU
                      3: FlexColumnWidth(0.9), // Price
                      4: FlexColumnWidth(0.9), // Status
                      5: FixedColumnWidth(200), // Actions
                    },
                    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                    children: [
                      TableRow(
                        decoration: const BoxDecoration(
                          color: Color(0xFFFAFAFA),
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                            child: _tableHeader('PRODUCT'),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 14,
                            ),
                            child: _tableHeader('TYPE'),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 14,
                            ),
                            child: _tableHeader('CATEGORY'),
                          ),
                          // SKU column hidden for now — restore with the matching
                          // data cell and the width entry above.
                          // Padding(
                          //   padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                          //   child: _tableHeader('SKU'),
                          // ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 14,
                            ),
                            child: _tableHeader('PRICE'),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 14,
                            ),
                            child: _tableHeader('STATUS'),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 14,
                            ),
                            child: _tableHeader(
                              'ACTIONS',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                      for (var product in _products)
                        TableRow(
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: Color(0xFFF0F0F0)),
                            ),
                          ),
                          children: [
                            // Product Info
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      _getEmojiForProduct(product.name),
                                      style: const TextStyle(fontSize: 20),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          product.name,
                                          // Wraps onto a second line and only
                                          // then ellipsises. Left unbounded, a
                                          // long name widened the whole row and
                                          // clipped the Actions column.
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          softWrap: true,
                                          style: GoogleFonts.inter(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            height: 1.25,
                                            color: AppConstants.posTextDark,
                                          ),
                                        ),
                                        if (product.subtitle != null &&
                                            product.subtitle!.isNotEmpty)
                                          Text(
                                            product.subtitle!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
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
                            ),

                            // Product Type Badge
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 18,
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: _buildProductTypeBadge(product),
                              ),
                            ),

                            // Category
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 18,
                              ),
                              child: Text(
                                product.categoryName ?? 'Uncategorized',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  color: AppConstants.posTextMedium,
                                ),
                              ),
                            ),

                            // SKU column hidden for now — restore with the
                            // matching header cell and the width entry above.
                            // Padding(
                            //   padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
                            //   child: Text(
                            //     product.sku ?? '—',
                            //     style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                            //   ),
                            // ),

                            // Price
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 18,
                              ),
                              child: Text(
                                '\$${product.price.toStringAsFixed(2)}',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppConstants.posTextDark,
                                ),
                              ),
                            ),

                            // Status Tag
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 18,
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: product.isActive
                                        ? AppConstants.posGreenLight
                                        : const Color(0xFFF3F4F6),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    product.status,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: product.isActive
                                          ? AppConstants.posGreen
                                          : const Color(0xFF6B7280),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Actions (Availability, Edit & Delete)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                              child: Row(
                                // Right-aligned and tight: the icon buttons keep
                                // their fixed footprint and the pill takes the
                                // slack, so Delete always sits inside the cell.
                                mainAxisAlignment: MainAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(child: _buildStockToggle(product)),
                                  const SizedBox(width: 2),
                                  _iconAction(
                                    icon: Icons.edit_outlined,
                                    color: const Color(0xFF3B82F6),
                                    tooltip: 'Edit',
                                    onPressed: () =>
                                        _openProductDrawer(product: product),
                                  ),
                                  _iconAction(
                                    icon: Icons.delete_outline_rounded,
                                    color: AppConstants.posRed,
                                    tooltip: 'Delete',
                                    onPressed: () =>
                                        _confirmDeleteProduct(product),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),

          // Pagination Footer
          const Divider(height: 1, color: Color(0xFFF0F0F0)),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Text(
                  'Showing $startItem-$endItem of $_totalCount products',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const Spacer(),
                _buildPaginationControls(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductTypeBadge(ProductModel product) {
    if (product.isModifier) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF3E8FF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.tune_rounded, size: 12, color: Color(0xFF8B5CF6)),
            const SizedBox(width: 4),
            Text(
              'Modifier (${product.modifiers.length})',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF8B5CF6),
              ),
            ),
          ],
        ),
      );
    } else if (product.isCombo) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.fastfood_rounded,
              size: 12,
              color: Color(0xFFD97706),
            ),
            const SizedBox(width: 4),
            Text(
              'Combo (${product.comboItems.length})',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: const Color(0xFFD97706),
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFE0F2FE),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          'Normal',
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0284C7),
          ),
        ),
      );
    }
  }

  Widget _tableHeader(String label, {TextAlign textAlign = TextAlign.left}) {
    return Text(
      label,
      textAlign: textAlign,
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: AppConstants.posTextMedium,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildPaginationControls() {
    return Row(
      children: [
        IconButton(
          onPressed: _currentPage > 1
              ? () => _fetchData(page: _currentPage - 1)
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
          iconSize: 20,
        ),
        for (int p = 1; p <= _totalPages; p++) ...[
          if (p == 1 ||
              p == _totalPages ||
              (p >= _currentPage - 1 && p <= _currentPage + 1))
            GestureDetector(
              onTap: () => _fetchData(page: p),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: p == _currentPage
                      ? AppConstants.posGreen
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: p == _currentPage
                        ? AppConstants.posGreen
                        : const Color(0xFFE5E7EB),
                  ),
                ),
                child: Text(
                  '$p',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: p == _currentPage
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: p == _currentPage
                        ? Colors.white
                        : AppConstants.posTextDark,
                  ),
                ),
              ),
            ),
        ],
        IconButton(
          onPressed: _currentPage < _totalPages
              ? () => _fetchData(page: _currentPage + 1)
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
          iconSize: 20,
        ),
      ],
    );
  }

  // ── RIGHT SIDE SLIDE-OUT DRAWER PANEL ──
  Widget _buildRightSideDrawer() {
    final isEditing = _editingProduct != null;

    String typeTitle = 'Normal Product';
    Color typeColor = AppConstants.posGreen;
    if (_currentProductType == 'modifier') {
      typeTitle = 'Product with Modifiers';
      typeColor = const Color(0xFF8B5CF6);
    } else if (_currentProductType == 'combo') {
      typeTitle = 'Combo Product';
      typeColor = const Color(0xFFF59E0B);
    }

    return Container(
      width: 520,
      height: double.infinity,
      color: Colors.white,
      child: Column(
        children: [
          // Drawer Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFF0F0F0))),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    isEditing ? Icons.edit_rounded : Icons.add_box_rounded,
                    color: typeColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEditing ? 'Edit $typeTitle' : 'Add $typeTitle',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: typeColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        typeTitle.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: typeColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                IconButton(
                  onPressed: _closeProductDrawer,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),

          // Drawer Form Body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Product image — uploaded from device storage
                    ImageUploadField(
                      imageUrl: _productImageUrl,
                      onChanged: (url) =>
                          setState(() => _productImageUrl = url),
                    ),
                    const SizedBox(height: 18),

                    // Product Name (Required)
                    _drawerLabel('Product Name *'),
                    TextFormField(
                      controller: _nameCtrl,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: AppConstants.posTextDark,
                      ),
                      decoration: _drawerInputDeco('e.g. Deluxe Burger Combo'),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Product name is required';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 18),

                    // Subtitle / Description
                    _drawerLabel('Subtitle / Collection Name'),
                    TextFormField(
                      controller: _subtitleCtrl,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: AppConstants.posTextDark,
                      ),
                      decoration: _drawerInputDeco(
                        'e.g. Premium Artisan Collection',
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Category (searchable — a shop can carry dozens, and
                    // scrolling to one by eye is slower than typing it)
                    _drawerLabel('Category *'),
                    AppDropdown<int>(
                      value: _selectedCategoryId,
                      hint: 'Select category',
                      icon: Icons.category_rounded,
                      searchable: true,
                      searchHint: 'Search categories…',
                      emptyText: 'No category matches',
                      items: _allCategories
                          .map(
                            (cat) => AppDropdownItem<int>(
                              value: cat.id,
                              label: cat.name,
                            ),
                          )
                          .toList(),
                      onChanged: (val) =>
                          setState(() => _selectedCategoryId = val),
                    ),
                    const SizedBox(height: 18),

                    // Base Price
                    _drawerLabel('Base Price (\$) *'),
                    TextFormField(
                      controller: _priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: AppConstants.posTextDark,
                      ),
                      decoration: _drawerInputDeco('0.00'),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Price required';
                        }
                        if (double.tryParse(v.trim()) == null) {
                          return 'Invalid price';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 18),

                    // ── PRODUCT TYPE SPECIFIC SECTIONS ──

                    // IF PRODUCT WITH MODIFIERS
                    if (_currentProductType == 'modifier') ...[
                      const Divider(height: 32, color: Color(0xFFE5E7EB)),
                      Row(
                        children: [
                          Text(
                            'Product Modifiers *',
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8B5CF6),
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => _addModifierRow(),
                            icon: const Icon(
                              Icons.add_rounded,
                              size: 16,
                              color: Color(0xFF8B5CF6),
                            ),
                            label: Text(
                              'Add Modifier',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF8B5CF6),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Each modifier will be associated with this product and can have its own price.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      const SizedBox(height: 14),

                      for (int i = 0; i < _modNameCtrls.length; i++) ...[
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _modNameCtrls[i],
                                style: GoogleFonts.inter(fontSize: 13),
                                decoration: _drawerInputDeco(
                                  'Modifier Name (e.g. Extra Cheese)',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _modPriceCtrls[i],
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: GoogleFonts.inter(fontSize: 13),
                                decoration: _drawerInputDeco(
                                  'Price \$ (e.g. 1.50)',
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              onPressed: () => _removeModifierRow(i),
                              icon: const Icon(
                                Icons.remove_circle_outline_rounded,
                                color: AppConstants.posRed,
                              ),
                              tooltip: 'Remove',
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],

                    // IF COMBO PRODUCT
                    if (_currentProductType == 'combo') ...[
                      const Divider(height: 32, color: Color(0xFFE5E7EB)),
                      Text(
                        'Combo Product Items *',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFF59E0B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Select Normal Products and Modifier Products that belong to this combo.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Section 1: Normal Products
                      Text(
                        'NORMAL PRODUCTS',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildComboNormalProductsSelector(),

                      const SizedBox(height: 18),

                      // Section 2: Modifier Products
                      Text(
                        'MODIFIER PRODUCTS',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.posTextMedium,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildComboModifierProductsSelector(),
                    ],

                    const SizedBox(height: 18),

                    // SKU & Brand Row
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _drawerLabel('SKU / Barcode (Optional)'),
                              TextFormField(
                                controller: _skuCtrl,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  color: AppConstants.posTextDark,
                                ),
                                decoration: _drawerInputDeco('CHK-BUR-001'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _drawerLabel('Brand (Optional)'),
                              TextFormField(
                                controller: _brandCtrl,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  color: AppConstants.posTextDark,
                                ),
                                decoration: _drawerInputDeco('Chili POS'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),

                    // No separate barcode field: the SKU is the barcode. The
                    // note is here rather than under the field so it sits below
                    // the whole row and does not squeeze the two inputs.
                    Text(
                      'The SKU is this product\'s barcode — the printed label '
                      'carries it and a scan reads it back. It must be unique. '
                      'A product with no SKU can still be sold, it just cannot '
                      'be scanned.',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: AppConstants.posTextLight,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Status — two options, so no search box.
                    _drawerLabel('Status'),
                    AppDropdown<String>(
                      value: _productStatus,
                      hint: 'Select status',
                      icon: Icons.toggle_on_rounded,
                      items: const [
                        AppDropdownItem(value: 'Active', label: 'Active'),
                        AppDropdownItem(value: 'Inactive', label: 'Inactive'),
                      ],
                      onChanged: (val) => setState(() => _productStatus = val),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Drawer Footer Actions
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFF0F0F0))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _closeProductDrawer,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.inter(color: AppConstants.posTextDark),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isSavingProduct ? null : _saveProduct,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: typeColor,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: _isSavingProduct
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            isEditing ? 'Update Product' : 'Save Product',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComboNormalProductsSelector() {
    final normalProds = _allAvailableProducts
        .where((p) => p.isNormal && p.id != _editingProduct?.id)
        .toList();

    if (normalProds.isEmpty) {
      return Text(
        'No normal products available',
        style: GoogleFonts.inter(
          fontSize: 12,
          color: AppConstants.posTextMedium,
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: normalProds.map((p) {
          final isSelected = _selectedComboItemIds.contains(p.id);
          return CheckboxListTile(
            value: isSelected,
            title: Text(
              p.name,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppConstants.posTextDark,
              ),
            ),
            subtitle: Text(
              '\$${p.price.toStringAsFixed(2)} • ${p.categoryName ?? "General"}',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: AppConstants.posTextMedium,
              ),
            ),
            activeColor: AppConstants.posGreen,
            dense: true,
            onChanged: (val) {
              setState(() {
                if (val == true) {
                  if (!_selectedComboItemIds.contains(p.id)) {
                    _selectedComboItemIds.add(p.id);
                  }
                } else {
                  _selectedComboItemIds.remove(p.id);
                }
              });
            },
          );
        }).toList(),
      ),
    );
  }

  Widget _buildComboModifierProductsSelector() {
    final modProds = _allAvailableProducts
        .where((p) => p.isModifier && p.id != _editingProduct?.id)
        .toList();

    if (modProds.isEmpty) {
      return Text(
        'No modifier products available. Create a Product with Modifiers first.',
        style: GoogleFonts.inter(
          fontSize: 12,
          color: AppConstants.posTextMedium,
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: modProds.map((p) {
          final isSelected = _selectedComboItemIds.contains(p.id);
          return Column(
            children: [
              CheckboxListTile(
                value: isSelected,
                title: Row(
                  children: [
                    Text(
                      p.name,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3E8FF),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Modifier Product',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF8B5CF6),
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  'Base: \$${p.price.toStringAsFixed(2)} • ${p.modifiers.length} modifiers available',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                activeColor: const Color(0xFF8B5CF6),
                dense: true,
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      if (!_selectedComboItemIds.contains(p.id)) {
                        _selectedComboItemIds.add(p.id);
                      }
                    } else {
                      _selectedComboItemIds.remove(p.id);
                    }
                  });
                },
              ),
              // Show auto-selected modifiers box if selected
              if (isSelected && p.modifiers.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(
                    left: 48,
                    right: 16,
                    bottom: 12,
                  ),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3E8FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFDDD6FE)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 14,
                            color: Color(0xFF8B5CF6),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'All associated modifiers automatically selected:',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF6B21A8),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: p.modifiers.map((m) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFFC4B5FD),
                              ),
                            ),
                            child: Text(
                              '${m.name} (+\$${m.price.toStringAsFixed(2)})',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF581C87),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _drawerLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppConstants.posTextDark,
        ),
      ),
    );
  }

  InputDecoration _drawerInputDeco(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(
        fontSize: 13,
        color: AppConstants.posTextLight,
      ),
      filled: true,
      fillColor: const Color(0xFFF9FAFB),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppConstants.posGreen, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  String _getEmojiForProduct(String name) {
    final n = name.toLowerCase();
    if (n.contains('burger')) return '🍔';
    if (n.contains('juice') || n.contains('drink') || n.contains('cola')) {
      return '🧃';
    }
    if (n.contains('fries') || n.contains('fry')) return '🍟';
    if (n.contains('combo') || n.contains('meal')) return '🍱';
    if (n.contains('salad')) return '🥗';
    if (n.contains('soup')) return '🍜';
    if (n.contains('pasta')) return '🍝';
    if (n.contains('taco')) return '🌮';
    if (n.contains('sushi')) return '🍣';
    return '🍔';
  }
}
