import 'dart:math';
import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../models/category_model.dart';
import '../models/product_model.dart';
import '../state/product_catalog.dart';
import '../utils/currency.dart';
import '../widgets/custom_on_screen_keyboard.dart';
import '../widgets/product_image.dart';
import '../widgets/stock_analytics_view.dart';
import '../widgets/stock_update_dialog.dart';

enum StockViewMode {
  analytics, // Left: Summary / Analytics view
  grid,      // Right: Stock Items / Products grid view
}

/// Stock Management screen displaying product inventory in a grid,
/// summary statistics, status/category popup filters, and stock update popups.
/// Features a 2-button toggle between Analytics/Summary view (Left)
/// and Stock Items Grid view (Right).
/// All product information is read directly from SQLite without product API calls.
class StockManagementScreen extends StatefulWidget {
  final StockViewMode initialViewMode;

  const StockManagementScreen({
    super.key,
    this.initialViewMode = StockViewMode.analytics,
  });

  @override
  State<StockManagementScreen> createState() => _StockManagementScreenState();
}

class _StockManagementScreenState extends State<StockManagementScreen> {
  late StockViewMode _viewMode;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _showKeyboard = false;

  String _selectedCategory = 'All';
  String _selectedStatus = 'All';
  int _currentPage = 1;
  static const int _pageSize = 15;
  static const int _lowStockLimit = 10;

  @override
  void initState() {
    super.initState();
    _viewMode = widget.initialViewMode;
    _searchController.addListener(_onSearchQueryChanged);
    ProductCatalog.instance.addListener(_onCatalogChanged);
    // Ensure SQLite cache is loaded without issuing network product requests
    ProductCatalog.instance.ensureLoaded();
  }

  @override
  void dispose() {
    ProductCatalog.instance.removeListener(_onCatalogChanged);
    _searchController.removeListener(_onSearchQueryChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onCatalogChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  static String getStatus(ProductModel product) {
    if (!product.trackStock) {
      return 'Untrackable';
    }
    final stock = product.stock ?? 0;
    if (stock == 0) return 'Out of Stock';
    if (stock <= _lowStockLimit) return 'Low Stock';
    return 'In Stock';
  }

  void _onSearchQueryChanged() {
    if (mounted) {
      setState(() {
        _currentPage = 1;
      });
    }
  }

  void _refresh() {
    setState(() {
      _currentPage = 1;
      if (_showKeyboard) {
        _showKeyboard = false;
        _searchFocusNode.unfocus();
      }
      // Re-trigger ensureLoaded which reads from SQLite cache if already populated
      ProductCatalog.instance.ensureLoaded();
    });
  }

  void _openStockModal(ProductModel product) {
    if (_showKeyboard) {
      setState(() => _showKeyboard = false);
      _searchFocusNode.unfocus();
    }
    StockUpdateDialog.show(
      context,
      product,
      onUpdated: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final allProducts = ProductCatalog.instance.products;
    final categories = ProductCatalog.instance.categories;

    // Summary calculations (distinguishing tracked vs untrackable)
    final trackedProducts = allProducts.where((p) => p.trackStock).toList();
    final untrackedCount = allProducts.where((p) => !p.trackStock).length;
    final inStockCount = trackedProducts.where((p) => getStatus(p) == 'In Stock').length;
    final lowStockCount = trackedProducts.where((p) => getStatus(p) == 'Low Stock').length;
    final outStockCount = trackedProducts.where((p) => getStatus(p) == 'Out of Stock').length;

    // Filter products for grid view
    final query = _searchController.text.trim().toLowerCase();
    final filtered = allProducts.where((p) {
      if (query.isNotEmpty && !p.name.toLowerCase().contains(query)) {
        return false;
      }
      if (_selectedCategory != 'All' && p.categoryName != _selectedCategory) {
        return false;
      }
      if (_selectedStatus != 'All' && getStatus(p) != _selectedStatus) {
        return false;
      }
      return true;
    }).toList();

    // Sort products dynamically: Tracked products ordered descending by stock quantity (highest stock first),
    // followed by unlimited stock (untracked) products
    filtered.sort((a, b) {
      if (a.trackStock && b.trackStock) {
        final cmp = (b.stock ?? 0).compareTo(a.stock ?? 0);
        if (cmp != 0) return cmp;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      } else if (a.trackStock && !b.trackStock) {
        return -1; // Finite stock first (descending)
      } else if (!a.trackStock && b.trackStock) {
        return 1; // Unlimited stock separated at the end
      } else {
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });

    // Pagination calculations
    final totalPages = max(1, (filtered.length / _pageSize).ceil());
    if (_currentPage > totalPages) {
      _currentPage = totalPages;
    }
    final startIndex = (_currentPage - 1) * _pageSize;
    final pagedProducts = filtered.skip(startIndex).take(_pageSize).toList();

    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: SafeArea(
        child: Stack(
          children: [
            // ── Main Scrollable Page Content ───────────────────
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  if (_showKeyboard) {
                    setState(() => _showKeyboard = false);
                    _searchFocusNode.unfocus();
                  }
                },
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 14,
                    bottom: _showKeyboard ? 380 : 24,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1500),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. Top Header with Title & 2-Button Mode Toggle
                          _buildHeaderBar(),
                          const SizedBox(height: 16),

                          // 2. View Mode Content:
                          // Left Toggle: Summary / Analytics Dashboard
                          // Right Toggle: Existing Stock Items Grid & Filters
                          if (_viewMode == StockViewMode.analytics)
                            StockAnalyticsView(
                              products: allProducts,
                              categories: categories,
                              onProductTap: _openStockModal,
                              onViewAllStock: () {
                                setState(() => _viewMode = StockViewMode.grid);
                              },
                            )
                          else ...[
                            // Summary Cards
                            _buildSummaryCards(
                              totalTracked: trackedProducts.length,
                              inStock: inStockCount,
                              lowStock: lowStockCount,
                              outStock: outStockCount,
                              untracked: untrackedCount,
                            ),
                            const SizedBox(height: 14),

                            // Search & Dropdown Popup Filters Bar
                            _buildFiltersBar(categories: categories),
                            const SizedBox(height: 14),

                            // Product Grid
                            if (filtered.isEmpty)
                              _buildEmptyState()
                            else
                              _buildProductGrid(pagedProducts),

                            const SizedBox(height: 14),

                            // Pagination
                            _buildPagination(
                              totalFiltered: filtered.length,
                              startIndex: startIndex,
                              totalPages: totalPages,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // ── On-Screen Common Keyboard (Bottom-Center, 5% Margin) ──
            if (_showKeyboard)
              Positioned(
                left: 16,
                right: 16,
                bottom: MediaQuery.of(context).size.height * 0.05,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 780,
                      maxHeight: 400,
                    ),
                    child: Material(
                      elevation: 16,
                      shadowColor: Colors.black26,
                      borderRadius: BorderRadius.circular(16),
                      color: Colors.white,
                      clipBehavior: Clip.antiAlias,
                      child: CustomOnScreenKeyboard(
                        controller: _searchController,
                        fieldLabel: 'Product Search',
                        isNumeric: false,
                        keyHeight: 44.0,
                        onClose: () {
                          setState(() => _showKeyboard = false);
                          _searchFocusNode.unfocus();
                        },
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Top Header Bar with Mode Toggle ────────────────────────

  Widget _buildHeaderBar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 750;

        final titleWidget = Row(
          children: [
            const Icon(Icons.inventory_2_rounded, size: 28, color: AppConstants.posGreen),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _viewMode == StockViewMode.analytics
                    ? 'Stock Management - Analytics'
                    : 'Stock Management - Products',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.posTextDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );

        final controlsWidget = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 2-Button Toggle (Left: Summary / Analytics, Right: Stock Items Grid)
            _buildViewToggle(),
          ],
        );

        if (isNarrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleWidget,
              const SizedBox(height: 12),
              controlsWidget,
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: titleWidget),
            const SizedBox(width: 8),
            controlsWidget,
          ],
        );
      },
    );
  }

  Widget _buildViewToggle() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppConstants.posBorderMedium),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.04),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Left Toggle: Summary / Analytics View
          _buildToggleSegment(
            title: 'Summary',
            icon: Icons.bar_chart_rounded,
            isActive: _viewMode == StockViewMode.analytics,
            onTap: () {
              if (_showKeyboard) {
                setState(() => _showKeyboard = false);
                _searchFocusNode.unfocus();
              }
              setState(() => _viewMode = StockViewMode.analytics);
            },
          ),
          // Right Toggle: Stock Items Grid View
          _buildToggleSegment(
            title: 'Stock Items',
            icon: Icons.grid_view_rounded,
            isActive: _viewMode == StockViewMode.grid,
            onTap: () => setState(() => _viewMode = StockViewMode.grid),
          ),
        ],
      ),
    );
  }

  Widget _buildToggleSegment({
    required String title,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isActive ? AppConstants.posGreen : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          boxShadow: isActive
              ? const [
                  BoxShadow(
                    color: Color.fromRGBO(61, 184, 58, 0.25),
                    blurRadius: 5,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isActive ? Colors.white : AppConstants.posTextMedium,
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                color: isActive ? Colors.white : AppConstants.posTextDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Grid View Components ───────────────────────────────────

  Widget _buildSummaryCards({
    required int totalTracked,
    required int inStock,
    required int lowStock,
    required int outStock,
    required int untracked,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 950;
        final cardWidth = isCompact
            ? (constraints.maxWidth - 12) / 2
            : (constraints.maxWidth - 48) / 5;

        final cards = [
          _buildSummaryCard(
            title: 'Total Products',
            count: totalTracked,
            icon: Icons.inventory_2_outlined,
            iconColor: AppConstants.posGreen,
            iconBg: AppConstants.posGreenLight,
            width: cardWidth,
          ),
          _buildSummaryCard(
            title: 'In Stock',
            count: inStock,
            icon: Icons.check_circle_outline_rounded,
            iconColor: const Color(0xFF149B70),
            iconBg: const Color(0xFFD9F6E9),
            width: cardWidth,
          ),
          _buildSummaryCard(
            title: 'Low Stock',
            count: lowStock,
            icon: Icons.warning_amber_rounded,
            iconColor: const Color(0xFFFF8700),
            iconBg: const Color(0xFFFFEAD6),
            width: cardWidth,
          ),
          _buildSummaryCard(
            title: 'Out of Stock',
            count: outStock,
            icon: Icons.error_outline_rounded,
            iconColor: const Color(0xFFE83C4A),
            iconBg: const Color(0xFFFFE1E5),
            width: cardWidth,
          ),
          _buildSummaryCard(
            title: 'Untrackable',
            count: untracked,
            icon: Icons.all_inclusive_rounded,
            iconColor: AppConstants.posTextMedium,
            iconBg: const Color(0xFFF0F1F5),
            width: cardWidth,
          ),
        ];

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: cards,
        );
      },
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required int count,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required double width,
  }) {
    return Container(
      width: width,
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppConstants.posBorderMedium),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, 0.03),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: iconBg,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              color: iconColor,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppConstants.posTextMedium,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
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

  Widget _buildFiltersBar({required List<CategoryModel> categories}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 750;

        final categoryNames = categories.map((c) => c.name).toSet().toList();

        // 4. Product Search Input - Clean POS Styling without dark fill
        final searchBox = Container(
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _showKeyboard ? AppConstants.posGreen : AppConstants.posBorderMedium,
              width: _showKeyboard ? 1.5 : 1.0,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color.fromRGBO(0, 0, 0, 0.03),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 20,
                color: _showKeyboard ? AppConstants.posGreen : AppConstants.posTextMedium,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  keyboardType: TextInputType.none,
                  showCursor: true,
                  cursorColor: AppConstants.posGreen,
                  onTap: () {
                    setState(() => _showKeyboard = true);
                  },
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppConstants.posTextDark,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Search product name...',
                    hintStyle: TextStyle(
                      color: AppConstants.posTextLight,
                      fontSize: 13,
                      fontWeight: FontWeight.normal,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    fillColor: Colors.transparent,
                    isDense: true,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              if (_searchController.text.isNotEmpty)
                InkWell(
                  onTap: () {
                    setState(() {
                      _searchController.clear();
                      _currentPage = 1;
                    });
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: AppConstants.posBackground,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppConstants.posBorderMedium),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.close_rounded, size: 14, color: AppConstants.posTextDark),
                        SizedBox(width: 4),
                        Text(
                          'Clear',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );

        // 6. Category Dropdown Popup Filter
        final categoryPopup = PopupMenuButton<String>(
          tooltip: 'Filter by category',
          offset: const Offset(0, 46),
          color: Colors.white,
          elevation: 8,
          shadowColor: Colors.black.withValues(alpha: 0.16),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 200, maxWidth: 280, maxHeight: 380),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppConstants.posBorderMedium),
          ),
          onSelected: (val) {
            setState(() {
              _selectedCategory = val;
              _currentPage = 1;
              _showKeyboard = false;
            });
          },
          itemBuilder: (context) => [
            _buildFilterPopupItem(
              value: 'All',
              label: 'All Categories',
              icon: Icons.apps_rounded,
              isActive: _selectedCategory == 'All',
            ),
            for (final cat in categoryNames)
              _buildFilterPopupItem(
                value: cat,
                label: cat,
                icon: Icons.local_offer_outlined,
                isActive: _selectedCategory == cat,
              ),
          ],
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _selectedCategory != 'All'
                    ? AppConstants.posGreen
                    : AppConstants.posBorderMedium,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color.fromRGBO(0, 0, 0, 0.03),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.category_outlined,
                  size: 18,
                  color: _selectedCategory != 'All'
                      ? AppConstants.posGreen
                      : AppConstants.posTextMedium,
                ),
                const SizedBox(width: 8),
                Text(
                  _selectedCategory == 'All' ? 'All Categories' : _selectedCategory,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _selectedCategory != 'All'
                        ? AppConstants.posGreenDark
                        : AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: _selectedCategory != 'All'
                      ? AppConstants.posGreen
                      : AppConstants.posTextMedium,
                ),
              ],
            ),
          ),
        );

        // 6. Stock Type Dropdown Popup Filter
        final statusPopup = PopupMenuButton<String>(
          tooltip: 'Filter by stock status',
          offset: const Offset(0, 46),
          color: Colors.white,
          elevation: 8,
          shadowColor: Colors.black.withValues(alpha: 0.16),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 190, maxWidth: 240, maxHeight: 300),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppConstants.posBorderMedium),
          ),
          onSelected: (val) {
            setState(() {
              _selectedStatus = val;
              _currentPage = 1;
              _showKeyboard = false;
            });
          },
          itemBuilder: (context) => [
            _buildFilterPopupItem(
              value: 'All',
              label: 'All Stock Status',
              icon: Icons.filter_list_rounded,
              isActive: _selectedStatus == 'All',
            ),
            _buildFilterPopupItem(
              value: 'In Stock',
              label: 'In Stock',
              icon: Icons.check_circle_outline_rounded,
              isActive: _selectedStatus == 'In Stock',
              iconColor: const Color(0xFF149B70),
            ),
            _buildFilterPopupItem(
              value: 'Low Stock',
              label: 'Low Stock',
              icon: Icons.warning_amber_rounded,
              isActive: _selectedStatus == 'Low Stock',
              iconColor: const Color(0xFFFF8700),
            ),
            _buildFilterPopupItem(
              value: 'Out of Stock',
              label: 'Out of Stock',
              icon: Icons.error_outline_rounded,
              isActive: _selectedStatus == 'Out of Stock',
              iconColor: const Color(0xFFE83C4A),
            ),
            _buildFilterPopupItem(
              value: 'Untrackable',
              label: 'Untrackable',
              icon: Icons.all_inclusive_rounded,
              isActive: _selectedStatus == 'Untrackable',
              iconColor: AppConstants.posTextMedium,
            ),
          ],
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _selectedStatus != 'All'
                    ? AppConstants.posGreen
                    : AppConstants.posBorderMedium,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color.fromRGBO(0, 0, 0, 0.03),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.filter_alt_outlined,
                  size: 18,
                  color: _selectedStatus != 'All'
                      ? AppConstants.posGreen
                      : AppConstants.posTextMedium,
                ),
                const SizedBox(width: 8),
                Text(
                  _selectedStatus == 'All' ? 'All Stock Status' : _selectedStatus,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _selectedStatus != 'All'
                        ? AppConstants.posGreenDark
                        : AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: _selectedStatus != 'All'
                      ? AppConstants.posGreen
                      : AppConstants.posTextMedium,
                ),
              ],
            ),
          ),
        );

        final refreshBtn = SizedBox(
          height: 40,
          child: ElevatedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 16, color: Colors.white),
            label: const Text(
              'Refresh',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        );

        if (isNarrow) {
          return Column(
            children: [
              searchBox,
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: categoryPopup),
                  const SizedBox(width: 8),
                  Expanded(child: statusPopup),
                  const SizedBox(width: 8),
                  refreshBtn,
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: searchBox),
            const SizedBox(width: 10),
            categoryPopup,
            const SizedBox(width: 10),
            statusPopup,
            const SizedBox(width: 10),
            refreshBtn,
          ],
        );
      },
    );
  }

  PopupMenuItem<String> _buildFilterPopupItem({
    required String value,
    required String label,
    required IconData icon,
    required bool isActive,
    Color? iconColor,
  }) {
    return PopupMenuItem<String>(
      value: value,
      padding: EdgeInsets.zero,
      height: 42,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? AppConstants.posGreenLight : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? AppConstants.posGreenBorder : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 17,
              color: isActive
                  ? AppConstants.posGreenDark
                  : (iconColor ?? AppConstants.posTextMedium),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive ? AppConstants.posGreenDark : AppConstants.posTextDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isActive) ...[
              const SizedBox(width: 6),
              const Icon(Icons.check_rounded, size: 16, color: AppConstants.posGreen),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProductGrid(List<ProductModel> products) {
    return LayoutBuilder(
      builder: (context, constraints) {
        int crossAxisCount = 5;
        if (constraints.maxWidth < 700) {
          crossAxisCount = 2;
        } else if (constraints.maxWidth < 1050) {
          crossAxisCount = 4;
        }

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: products.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 0.88,
          ),
          itemBuilder: (context, index) {
            return _buildProductCard(products[index]);
          },
        );
      },
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final status = getStatus(product);

    final Color badgeBg;
    final Color badgeText;
    final Color badgeBorder;
    final String badgePrefix;

    if (status == 'Untrackable') {
      badgeBg = const Color(0xFFF3F4F6);
      badgeText = const Color(0xFF4B5563);
      badgeBorder = const Color(0xFFE5E7EB);
      badgePrefix = '∞ ';
    } else if (status == 'Out of Stock') {
      badgeBg = const Color(0xFFFFE0E4);
      badgeText = const Color(0xFFD60018);
      badgeBorder = const Color(0xFFFF9CA7);
      badgePrefix = '! ';
    } else if (status == 'Low Stock') {
      badgeBg = const Color(0xFFFFEDC9);
      badgeText = const Color(0xFFB53B00);
      badgeBorder = const Color(0xFFFFD16B);
      badgePrefix = '⚠ ';
    } else {
      badgeBg = const Color(0xFFD9FBE8);
      badgeText = const Color(0xFF006A37);
      badgeBorder = const Color(0xFF55DFA0);
      badgePrefix = '';
    }

    final Color stockColor;
    final String stockText;
    if (!product.trackStock) {
      stockColor = AppConstants.posTextMedium;
      stockText = 'Stock: Unlimited (∞)';
    } else {
      final s = product.stock ?? 0;
      stockColor = (s == 0)
          ? const Color(0xFFDC3545)
          : (s <= _lowStockLimit)
              ? const Color(0xFFE65C16)
              : const Color(0xFF08734E);
      stockText = 'Stock: $s';
    }

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => _openStockModal(product),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: AppConstants.posBorderMedium),
            boxShadow: const [
              BoxShadow(
                color: Color.fromRGBO(0, 0, 0, 0.04),
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Section: Image & Badge
              Expanded(
                child: Stack(
                  children: [
                    Center(
                      child: ProductImage(
                        product: product,
                        fit: BoxFit.contain,
                        fallback: const Center(
                          child: Icon(
                            Icons.inventory_2_outlined,
                            size: 34,
                            color: AppConstants.posTextLight,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: badgeBorder),
                        ),
                        child: Text(
                          '$badgePrefix$status',
                          style: TextStyle(
                            color: badgeText,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 6),

              // Product Name
              Text(
                product.name,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),

              const SizedBox(height: 3),

              // Product Price
              Text(
                formatCurrency(product.price),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextDark,
                ),
              ),

              const SizedBox(height: 3),

              // Stock Count
              Row(
                children: [
                  Icon(
                    product.trackStock
                        ? Icons.inventory_2_outlined
                        : Icons.all_inclusive_rounded,
                    size: 13,
                    color: stockColor,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      stockText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: stockColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            size: 56,
            color: AppConstants.posTextLight,
          ),
          const SizedBox(height: 12),
          const Text(
            'No products found matching filters',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppConstants.posTextDark,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Try clearing your search query or changing category and stock filters.',
            style: TextStyle(fontSize: 12, color: AppConstants.posTextMedium),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: () {
              setState(() {
                _searchController.clear();
                _selectedCategory = 'All';
                _selectedStatus = 'All';
                _currentPage = 1;
              });
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppConstants.posGreen,
              side: const BorderSide(color: AppConstants.posGreen),
            ),
            child: const Text('Clear Filters'),
          ),
        ],
      ),
    );
  }

  Widget _buildPagination({
    required int totalFiltered,
    required int startIndex,
    required int totalPages,
  }) {
    final infoText = totalFiltered == 0
        ? 'No products found'
        : 'Showing ${startIndex + 1} – ${min(startIndex + _pageSize, totalFiltered)} of $totalFiltered products';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          infoText,
          style: const TextStyle(
            fontSize: 11,
            color: AppConstants.posTextMedium,
            fontWeight: FontWeight.w500,
          ),
        ),
        Row(
          children: [
            // Previous Button
            if (totalPages > 1)
              _buildPageBtn(
                label: '‹',
                isActive: false,
                onTap: _currentPage > 1
                    ? () => setState(() => _currentPage--)
                    : null,
              ),

            // Numbered Buttons
            for (int i = 1; i <= totalPages; i++)
              if (i == 1 ||
                  i == totalPages ||
                  (i >= _currentPage - 2 && i <= _currentPage + 2))
                _buildPageBtn(
                  label: '$i',
                  isActive: _currentPage == i,
                  onTap: () => setState(() => _currentPage = i),
                ),

            // Next Button
            if (totalPages > 1)
              _buildPageBtn(
                label: '›',
                isActive: false,
                onTap: _currentPage < totalPages
                    ? () => setState(() => _currentPage++)
                    : null,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPageBtn({
    required String label,
    required bool isActive,
    required VoidCallback? onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(left: 4),
      width: 28,
      height: 28,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: isActive ? AppConstants.posGreen : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: BorderSide(
              color: isActive ? AppConstants.posGreen : AppConstants.posBorderMedium,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isActive ? Colors.white : AppConstants.posTextDark,
          ),
        ),
      ),
    );
  }
}
