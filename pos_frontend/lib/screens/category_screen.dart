import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/category_model.dart';
import '../services/category_service.dart';
import '../state/product_catalog.dart';
import '../widgets/app_dropdown.dart';

class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  bool _isLoading = true;
  List<CategoryModel> _categories = [];
  int _currentPage = 1;
  int _totalPages = 1;
  int _totalCount = 0;
  final int _limit = 40;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchCategories();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchCategories({int page = 1}) async {
    setState(() => _isLoading = true);

    final res = await CategoryService.instance.getCategories(
      page: page,
      limit: _limit,
      search: _searchQuery,
    );

    if (!mounted) return;

    if (res['success'] == true) {
      final pagination = res['pagination'] as Map<String, dynamic>? ?? {};
      setState(() {
        _categories = res['categories'] as List<CategoryModel>;
        _currentPage = pagination['page'] as int? ?? page;
        _totalPages = pagination['totalPages'] as int? ?? 1;
        _totalCount = pagination['total'] as int? ?? _categories.length;
        _isLoading = false;
      });
    } else {
      setState(() => _isLoading = false);
      _showSnackBar(res['message'] ?? 'Failed to load categories', isError: true);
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

  // ── POPUP DIALOG for Add & Edit Category ──
  void _openCategoryDialog({CategoryModel? category}) {
    final isEditing = category != null;
    final nameCtrl = TextEditingController(text: category?.name ?? '');
    final descCtrl = TextEditingController(text: category?.description ?? '');
    String status = category?.status ?? 'Active';
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isEditing ? Icons.edit_rounded : Icons.add_rounded,
                  color: AppConstants.posGreen,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                isEditing ? 'Edit Category' : 'Add New Category',
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.posTextDark,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Category Name (Required)
                  Text(
                    'Category Name *',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: nameCtrl,
                    style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark),
                    decoration: InputDecoration(
                      hintText: 'e.g. Main Course, Beverages',
                      hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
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
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Category name is required';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Description (Optional)
                  Text(
                    'Description (Optional)',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: descCtrl,
                    maxLines: 3,
                    style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark),
                    decoration: InputDecoration(
                      hintText: 'Brief description of category...',
                      hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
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
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Status
                  Text(
                    'Status',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  AppDropdown<String>(
                    value: status,
                    hint: 'Select status',
                    icon: Icons.toggle_on_rounded,
                    items: const [
                      AppDropdownItem(value: 'Active', label: 'Active'),
                      AppDropdownItem(value: 'Inactive', label: 'Inactive'),
                    ],
                    onChanged: (val) => setModalState(() => status = val),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: AppConstants.posTextMedium),
              ),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setModalState(() => isSaving = true);

                      final Map<String, dynamic> res;
                      if (isEditing) {
                        res = await CategoryService.instance.updateCategory(
                          id: category.id,
                          name: nameCtrl.text.trim(),
                          description: descCtrl.text.trim(),
                          status: status,
                        );
                      } else {
                        res = await CategoryService.instance.addCategory(
                          name: nameCtrl.text.trim(),
                          description: descCtrl.text.trim(),
                          status: status,
                        );
                      }

                      if (ctx.mounted) Navigator.pop(ctx);

                      if (res['success'] == true) {
                        // Straight through to SQLite and the shared state, from
                        // the row the server returned. The ordering screens'
                        // category tabs pick it up without a request — and a
                        // rename also re-files the products under it.
                        final saved = res['category'];
                        if (saved is Map) {
                          ProductCatalog.instance.saveCategory(
                            CategoryModel.fromJson(
                              Map<String, dynamic>.from(saved),
                            ),
                          );
                        } else {
                          ProductCatalog.instance.markStale();
                        }

                        _showSnackBar(
                          res['message'] ??
                              (isEditing ? 'Category updated!' : 'Category added successfully!'),
                        );
                        _fetchCategories(page: _currentPage);
                      } else {
                        _showSnackBar(res['message'] ?? 'Failed to save category', isError: true);
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              ),
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      isEditing ? 'Update Category' : 'Save Category',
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

  // ── DELETE CONFIRMATION DIALOG ──
  void _confirmDeleteCategory(CategoryModel category) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Category',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: AppConstants.posTextDark),
        ),
        content: Text(
          'Are you sure you want to delete category "${category.name}"? This action cannot be undone.',
          style: GoogleFonts.inter(color: AppConstants.posTextMedium),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.inter(color: AppConstants.posTextMedium)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isLoading = true);

              final res = await CategoryService.instance.deleteCategory(category.id);
              if (res['success'] == true) {
                // The server sets `products.category_id` to NULL for anything
                // filed here; the catalogue applies the same rule locally, so
                // those dishes stay sellable and the tab stops offering a
                // filter that would match nothing.
                ProductCatalog.instance.removeCategory(category.id);
                _showSnackBar('Category deleted successfully');
                _fetchCategories(page: _currentPage);
              } else {
                setState(() => _isLoading = false);
                _showSnackBar(res['message'] ?? 'Failed to delete category', isError: true);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posRed,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Delete', style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppConstants.posBackground,
      child: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppConstants.posGreen),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildTableCard(),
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
                'Category Management',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.posTextDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Organize menu categories and display statuses.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: AppConstants.posTextMedium,
                ),
              ),
            ],
          ),
          const Spacer(),
          // Add Category Button (Triggers Popup Modal)
          ElevatedButton.icon(
            onPressed: () => _openCategoryDialog(),
            icon: const Icon(Icons.add_rounded, size: 20, color: Colors.white),
            label: Text(
              'Add Category',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  // ── TABLE CARD ──
  Widget _buildTableCard() {
    final startItem = _totalCount == 0 ? 0 : ((_currentPage - 1) * _limit) + 1;
    final endItem = (_currentPage * _limit) > _totalCount ? _totalCount : (_currentPage * _limit);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Filter Bar
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                SizedBox(
                  width: 300,
                  height: 42,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) {
                      _searchQuery = v;
                      _fetchCategories(page: 1);
                    },
                    style: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextDark),
                    decoration: InputDecoration(
                      hintText: 'Search categories...',
                      hintStyle: GoogleFonts.inter(fontSize: 14, color: AppConstants.posTextLight),
                      prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF9CA3AF)),
                      filled: true,
                      fillColor: const Color(0xFFF9FAFB),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Showing 40 categories per page',
                  style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),

          // Table Header
          Container(
            color: const Color(0xFFF9FAFB),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Expanded(flex: 3, child: _tableHeader('CATEGORY NAME')),
                Expanded(flex: 4, child: _tableHeader('DESCRIPTION')),
                Expanded(flex: 2, child: _tableHeader('STATUS')),
                Expanded(flex: 2, child: _tableHeader('ACTIONS', textAlign: TextAlign.right)),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF0F0F0)),

          // Table Body
          _categories.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(40),
                  child: Center(
                    child: Column(
                      children: [
                        const Icon(Icons.category_outlined, size: 48, color: Color(0xFF9CA3AF)),
                        const SizedBox(height: 12),
                        Text(
                          'No categories found',
                          style: GoogleFonts.inter(fontSize: 15, color: AppConstants.posTextMedium),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _categories.length,
                  separatorBuilder: (context, index) => const Divider(height: 1, color: Color(0xFFF3F4F6)),
                  itemBuilder: (_, i) {
                    final cat = _categories[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      child: Row(
                        children: [
                          // Category Name
                          Expanded(
                            flex: 3,
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: AppConstants.posGreenLight,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text(
                                      cat.name.substring(0, 1).toUpperCase(),
                                      style: GoogleFonts.inter(
                                        fontWeight: FontWeight.w700,
                                        color: AppConstants.posGreen,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  cat.name,
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: AppConstants.posTextDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Description
                          Expanded(
                            flex: 4,
                            child: Text(
                              cat.description ?? '—',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: AppConstants.posTextMedium,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          // Status Badge
                          Expanded(
                            flex: 2,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: cat.isActive
                                      ? AppConstants.posGreenLight
                                      : const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: cat.isActive
                                            ? AppConstants.posGreen
                                            : AppConstants.posTextMedium,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      cat.status,
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: cat.isActive
                                            ? AppConstants.posGreen
                                            : AppConstants.posTextMedium,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Actions
                          Expanded(
                            flex: 2,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, size: 18, color: Color(0xFF6B7280)),
                                  onPressed: () => _openCategoryDialog(category: cat),
                                  tooltip: 'Edit Category',
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppConstants.posRed),
                                  onPressed: () => _confirmDeleteCategory(cat),
                                  tooltip: 'Delete Category',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

          // Pagination Footer
          const Divider(height: 1, color: Color(0xFFF0F0F0)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(
                  'Showing $startItem-$endItem of $_totalCount categories',
                  style: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextMedium),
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
          onPressed: _currentPage > 1 ? () => _fetchCategories(page: _currentPage - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
          iconSize: 20,
        ),
        for (int p = 1; p <= _totalPages; p++) ...[
          if (p == 1 || p == _totalPages || (p >= _currentPage - 1 && p <= _currentPage + 1))
            GestureDetector(
              onTap: () => _fetchCategories(page: p),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: p == _currentPage ? AppConstants.posGreen : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: p == _currentPage ? AppConstants.posGreen : const Color(0xFFE5E7EB),
                  ),
                ),
                child: Text(
                  '$p',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: p == _currentPage ? FontWeight.w700 : FontWeight.w500,
                    color: p == _currentPage ? Colors.white : AppConstants.posTextDark,
                  ),
                ),
              ),
            ),
        ],
        IconButton(
          onPressed:
              _currentPage < _totalPages ? () => _fetchCategories(page: _currentPage + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
          iconSize: 20,
        ),
      ],
    );
  }
}
