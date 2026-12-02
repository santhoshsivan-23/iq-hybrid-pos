import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/models.dart';

/// Result returned when configuring a Combo product and its included items'
/// modifiers in [ComboModifierSelectionDialog].
class ComboSelectionResult {
  final List<SelectedComboItemConfig> comboSelections;
  final int quantity;

  const ComboSelectionResult({
    required this.comboSelections,
    this.quantity = 1,
  });
}

/// Interactive popup for selecting centralized Modifier Sets attached to a
/// normal [ProductModel], enforcing `minSelection` / `maxSelection` constraints
/// and single vs multi-select with optional modifier quantities.
class ProductModifierSelectionDialog extends StatefulWidget {
  final ProductModel product;
  final List<ResolvedModifierSet> modifierSets;
  final String confirmLabel;

  const ProductModifierSelectionDialog({
    super.key,
    required this.product,
    required this.modifierSets,
    this.confirmLabel = 'Add to Cart',
  });

  static Future<List<SelectedModifierEntry>?> show(
    BuildContext context, {
    required ProductModel product,
    required List<ResolvedModifierSet> modifierSets,
    String confirmLabel = 'Add to Cart',
  }) {
    return showDialog<List<SelectedModifierEntry>>(
      context: context,
      barrierDismissible: true,
      builder: (_) => ProductModifierSelectionDialog(
        product: product,
        modifierSets: modifierSets,
        confirmLabel: confirmLabel,
      ),
    );
  }

  @override
  State<ProductModifierSelectionDialog> createState() =>
      _ProductModifierSelectionDialogState();
}

class _ProductModifierSelectionDialogState
    extends State<ProductModifierSelectionDialog> {
  // modifierSet.id -> {modifier.id -> quantity}
  final Map<int, Map<int, int>> _qtyBySet = {};

  @override
  void initState() {
    super.initState();
    for (final s in widget.modifierSets) {
      _qtyBySet[s.id] = <int, int>{};
    }
  }

  int _selectedCount(int setId) {
    final map = _qtyBySet[setId];
    if (map == null) return 0;
    return map.values.fold<int>(0, (sum, q) => sum + q);
  }

  String? get _validationError {
    for (final resolved in widget.modifierSets) {
      final count = _selectedCount(resolved.id);
      if (count < resolved.minSelection) {
        return 'Select at least ${resolved.minSelection} option(s) in "${resolved.name}".';
      }
      if (count > resolved.maxSelection) {
        return 'You can select at most ${resolved.maxSelection} option(s) in "${resolved.name}".';
      }
    }
    return null;
  }

  double get _extrasTotal {
    var total = 0.0;
    for (final resolved in widget.modifierSets) {
      final map = _qtyBySet[resolved.id] ?? const {};
      for (final mod in resolved.modifiers) {
        final q = map[mod.id] ?? 0;
        if (q > 0) {
          total += mod.price * q;
        }
      }
    }
    return total;
  }

  List<SelectedModifierEntry> _buildEntries() {
    final result = <SelectedModifierEntry>[];
    for (final resolved in widget.modifierSets) {
      final map = _qtyBySet[resolved.id] ?? const {};
      for (final mod in resolved.modifiers) {
        final q = map[mod.id] ?? 0;
        if (q > 0) {
          result.add(
            SelectedModifierEntry(
              modifierSetId: resolved.id,
              modifierSetName: resolved.name,
              modifierId: mod.id,
              modifierName: mod.name,
              unitPrice: mod.price,
              quantity: q,
            ),
          );
        }
      }
    }
    return result;
  }

  void _toggleSingle(ResolvedModifierSet resolved, ModifierModel mod) {
    setState(() {
      final map = _qtyBySet.putIfAbsent(resolved.id, () => <int, int>{});
      final current = map[mod.id] ?? 0;
      if (current > 0) {
        if (resolved.minSelection == 0) {
          map.remove(mod.id);
        }
      } else {
        map.clear();
        map[mod.id] = 1;
      }
    });
  }

  void _changeQty(ResolvedModifierSet resolved, ModifierModel mod, int delta) {
    setState(() {
      final map = _qtyBySet.putIfAbsent(resolved.id, () => <int, int>{});
      final current = map[mod.id] ?? 0;
      final setTotal = _selectedCount(resolved.id);

      if (delta > 0) {
        if (setTotal + delta > resolved.maxSelection) return;
        map[mod.id] = current + delta;
      } else if (delta < 0 && current > 0) {
        final next = current + delta;
        if (next <= 0) {
          map.remove(mod.id);
        } else {
          map[mod.id] = next;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final err = _validationError;
    final totalUnit = widget.product.price + _extrasTotal;
    final screenH = MediaQuery.sizeOf(context).height;

    return Dialog(
      backgroundColor: AppConstants.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: screenH * 0.84),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppConstants.violetLight,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.tune_rounded,
                      color: AppConstants.violet,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.product.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.textDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Base ${AppConstants.money(widget.product.price)} · Customize options',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppConstants.textMedium,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppConstants.border),

            // Modifier Sets list
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final resolved in widget.modifierSets) ...[
                      _ModifierSetSectionCard(
                        resolved: resolved,
                        selectedMap: _qtyBySet[resolved.id] ?? const {},
                        selectedCount: _selectedCount(resolved.id),
                        onToggleSingle: (m) => _toggleSingle(resolved, m),
                        onChangeQty: (m, d) => _changeQty(resolved, m, d),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),

            if (err != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppConstants.redLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 15,
                      color: AppConstants.red,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        err,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppConstants.red,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            const Divider(height: 1, color: AppConstants.border),

            // Footer with running total & confirm CTA
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Item Total',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: AppConstants.textMedium,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          AppConstants.money(totalUnit),
                          style: GoogleFonts.inter(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.violet,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.inter(color: AppConstants.textMedium),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: err == null
                        ? () => Navigator.of(context).pop(_buildEntries())
                        : null,
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
                    label: Text(
                      widget.confirmLabel,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.violet,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppConstants.borderMedium,
                      disabledForegroundColor: AppConstants.textMedium,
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive popup for configuring a Combo [ProductModel], letting the
/// waiter customize each included item's attached Modifier Sets and pick a
/// bundle quantity before adding to the cart.
class ComboModifierSelectionDialog extends StatefulWidget {
  final ProductModel comboProduct;
  final List<ResolvedModifierSet> Function(ProductModel includedItem)
      resolveModifierSets;
  final String confirmLabel;

  const ComboModifierSelectionDialog({
    super.key,
    required this.comboProduct,
    required this.resolveModifierSets,
    this.confirmLabel = 'Add Combo',
  });

  static Future<ComboSelectionResult?> show(
    BuildContext context, {
    required ProductModel comboProduct,
    required List<ResolvedModifierSet> Function(ProductModel includedItem)
        resolveModifierSets,
    String confirmLabel = 'Add Combo',
  }) {
    return showDialog<ComboSelectionResult>(
      context: context,
      barrierDismissible: true,
      builder: (_) => ComboModifierSelectionDialog(
        comboProduct: comboProduct,
        resolveModifierSets: resolveModifierSets,
        confirmLabel: confirmLabel,
      ),
    );
  }

  @override
  State<ComboModifierSelectionDialog> createState() =>
      _ComboModifierSelectionDialogState();
}

class _ComboModifierSelectionDialogState
    extends State<ComboModifierSelectionDialog> {
  // comboIndex -> {modifierSetId -> {modifierId -> qty}}
  final Map<int, Map<int, Map<int, int>>> _qtyByItem = {};
  late final List<List<ResolvedModifierSet>> _setsPerItem;
  int _quantity = 1;

  @override
  void initState() {
    super.initState();
    _setsPerItem = widget.comboProduct.comboItems
        .map((item) => widget.resolveModifierSets(item))
        .toList(growable: false);

    for (var i = 0; i < widget.comboProduct.comboItems.length; i++) {
      _qtyByItem[i] = {
        for (final s in _setsPerItem[i]) s.id: <int, int>{},
      };
    }
  }

  int _selectedCount(int itemIndex, int setId) {
    final map = _qtyByItem[itemIndex]?[setId];
    if (map == null) return 0;
    return map.values.fold<int>(0, (sum, q) => sum + q);
  }

  String? get _validationError {
    for (var i = 0; i < widget.comboProduct.comboItems.length; i++) {
      final item = widget.comboProduct.comboItems[i];
      for (final resolved in _setsPerItem[i]) {
        final count = _selectedCount(i, resolved.id);
        if (count < resolved.minSelection) {
          return 'Select at least ${resolved.minSelection} option(s) in "${resolved.name}" for ${item.name}.';
        }
        if (count > resolved.maxSelection) {
          return 'You can select at most ${resolved.maxSelection} option(s) in "${resolved.name}" for ${item.name}.';
        }
      }
    }
    return null;
  }

  double get _extrasPerCombo {
    var total = 0.0;
    for (var i = 0; i < widget.comboProduct.comboItems.length; i++) {
      for (final resolved in _setsPerItem[i]) {
        final map = _qtyByItem[i]?[resolved.id] ?? const {};
        for (final mod in resolved.modifiers) {
          final q = map[mod.id] ?? 0;
          if (q > 0) {
            total += mod.price * q;
          }
        }
      }
    }
    return total;
  }

  List<SelectedComboItemConfig> _buildSelections() {
    final out = <SelectedComboItemConfig>[];
    for (var i = 0; i < widget.comboProduct.comboItems.length; i++) {
      final included = widget.comboProduct.comboItems[i];
      final mods = <SelectedModifierEntry>[];
      for (final resolved in _setsPerItem[i]) {
        final map = _qtyByItem[i]?[resolved.id] ?? const {};
        for (final mod in resolved.modifiers) {
          final q = map[mod.id] ?? 0;
          if (q > 0) {
            mods.add(
              SelectedModifierEntry(
                modifierSetId: resolved.id,
                modifierSetName: resolved.name,
                modifierId: mod.id,
                modifierName: mod.name,
                unitPrice: mod.price,
                quantity: q,
                includedProductId: included.id,
                includedProductName: included.name,
                includedProductPrice: included.price,
              ),
            );
          }
        }
      }
      out.add(
        SelectedComboItemConfig(
          includedProduct: included,
          selectedModifiers: mods,
        ),
      );
    }
    return out;
  }

  void _toggleSingle(
    int itemIndex,
    ResolvedModifierSet resolved,
    ModifierModel mod,
  ) {
    setState(() {
      final itemMap = _qtyByItem.putIfAbsent(itemIndex, () => {});
      final setMap = itemMap.putIfAbsent(resolved.id, () => <int, int>{});
      final current = setMap[mod.id] ?? 0;
      if (current > 0) {
        if (resolved.minSelection == 0) {
          setMap.remove(mod.id);
        }
      } else {
        setMap.clear();
        setMap[mod.id] = 1;
      }
    });
  }

  void _changeQty(
    int itemIndex,
    ResolvedModifierSet resolved,
    ModifierModel mod,
    int delta,
  ) {
    setState(() {
      final itemMap = _qtyByItem.putIfAbsent(itemIndex, () => {});
      final setMap = itemMap.putIfAbsent(resolved.id, () => <int, int>{});
      final current = setMap[mod.id] ?? 0;
      final setTotal = _selectedCount(itemIndex, resolved.id);
      if (delta > 0) {
        if (setTotal + delta > resolved.maxSelection) return;
        setMap[mod.id] = current + delta;
      } else if (delta < 0 && current > 0) {
        final next = current + delta;
        if (next <= 0) {
          setMap.remove(mod.id);
        } else {
          setMap[mod.id] = next;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final err = _validationError;
    final unitTotal = widget.comboProduct.price + _extrasPerCombo;
    final grandTotal = unitTotal * _quantity;
    final screenH = MediaQuery.sizeOf(context).height;

    return Dialog(
      backgroundColor: AppConstants.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: screenH * 0.86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppConstants.amberLight,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.layers_rounded,
                      color: AppConstants.amber,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.comboProduct.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.textDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Combo ${AppConstants.money(widget.comboProduct.price)} · ${widget.comboProduct.comboItems.length} item(s)',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppConstants.textMedium,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppConstants.border),

            // Included items + their modifier sets
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.comboProduct.comboItems.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppConstants.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'No included items configured for this combo.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: AppConstants.textMedium,
                          ),
                        ),
                      )
                    else
                      for (var i = 0;
                          i < widget.comboProduct.comboItems.length;
                          i++) ...[
                        _buildIncludedItemBlock(
                          i,
                          widget.comboProduct.comboItems[i],
                          _setsPerItem[i],
                        ),
                        const SizedBox(height: 12),
                      ],
                  ],
                ),
              ),
            ),

            if (err != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppConstants.redLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 15,
                      color: AppConstants.red,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        err,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppConstants.red,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            const Divider(height: 1, color: AppConstants.border),

            // Footer with qty + running total + Add Combo button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Combo Qty',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppConstants.textMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _MiniStepBtn(
                        icon: Icons.remove_rounded,
                        onTap: _quantity > 1
                            ? () => setState(() => _quantity--)
                            : null,
                      ),
                      SizedBox(
                        width: 28,
                        child: Text(
                          '$_quantity',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.textDark,
                          ),
                        ),
                      ),
                      _MiniStepBtn(
                        icon: Icons.add_rounded,
                        onTap: () => setState(() => _quantity++),
                      ),
                      const Spacer(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Total',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: AppConstants.textMedium,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            AppConstants.money(grandTotal),
                            style: GoogleFonts.inter(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppConstants.amber,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          'Cancel',
                          style:
                              GoogleFonts.inter(color: AppConstants.textMedium),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: err == null
                            ? () => Navigator.of(context).pop(
                                  ComboSelectionResult(
                                    comboSelections: _buildSelections(),
                                    quantity: _quantity,
                                  ),
                                )
                            : null,
                        icon: const Icon(
                          Icons.add_shopping_cart_rounded,
                          size: 17,
                        ),
                        label: Text(
                          widget.confirmLabel,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppConstants.amber,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: AppConstants.borderMedium,
                          disabledForegroundColor: AppConstants.textMedium,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncludedItemBlock(
    int itemIndex,
    ProductModel item,
    List<ResolvedModifierSet> sets,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppConstants.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppConstants.borderMedium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppConstants.amberLight,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '${itemIndex + 1}',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.amber,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  item.name,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textDark,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppConstants.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppConstants.borderMedium),
                ),
                child: Text(
                  sets.isEmpty ? 'Included' : '${sets.length} option group(s)',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textMedium,
                  ),
                ),
              ),
            ],
          ),
          if (sets.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final resolved in sets) ...[
              _ModifierSetSectionCard(
                resolved: resolved,
                selectedMap: _qtyByItem[itemIndex]?[resolved.id] ?? const {},
                selectedCount: _selectedCount(itemIndex, resolved.id),
                onToggleSingle: (m) => _toggleSingle(itemIndex, resolved, m),
                onChangeQty: (m, d) => _changeQty(itemIndex, resolved, m, d),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

class _ModifierSetSectionCard extends StatelessWidget {
  final ResolvedModifierSet resolved;
  final Map<int, int> selectedMap;
  final int selectedCount;
  final void Function(ModifierModel mod) onToggleSingle;
  final void Function(ModifierModel mod, int delta) onChangeQty;

  const _ModifierSetSectionCard({
    required this.resolved,
    required this.selectedMap,
    required this.selectedCount,
    required this.onToggleSingle,
    required this.onChangeQty,
  });

  @override
  Widget build(BuildContext context) {
    final isSingle = resolved.maxSelection == 1;
    final satisfied = selectedCount >= resolved.minSelection &&
        selectedCount <= resolved.maxSelection;

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppConstants.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: satisfied && resolved.minSelection > 0
              ? AppConstants.greenBorder
              : AppConstants.borderMedium,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  resolved.name,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textDark,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: satisfied && resolved.minSelection > 0
                      ? AppConstants.greenLight
                      : (resolved.minSelection > 0
                          ? AppConstants.amberLight
                          : AppConstants.background),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  resolved.rulesSummary,
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: satisfied && resolved.minSelection > 0
                        ? AppConstants.greenDark
                        : (resolved.minSelection > 0
                            ? AppConstants.amber
                            : AppConstants.textMedium),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final mod in resolved.modifiers) ...[
            _buildOptionRow(
              mod: mod,
              qty: selectedMap[mod.id] ?? 0,
              isSingle: isSingle,
              canIncrement: selectedCount < resolved.maxSelection,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionRow({
    required ModifierModel mod,
    required int qty,
    required bool isSingle,
    required bool canIncrement,
  }) {
    final chosen = qty > 0;
    final priceLabel =
        mod.price > 0 ? '+${AppConstants.money(mod.price)}' : 'Included';

    return InkWell(
      onTap: isSingle
          ? () => onToggleSingle(mod)
          : () => onChangeQty(mod, chosen ? -qty : (canIncrement ? 1 : 0)),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: chosen
              ? AppConstants.violetLight.withValues(alpha: 0.55)
              : AppConstants.background,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: chosen
                ? AppConstants.violet.withValues(alpha: 0.45)
                : AppConstants.border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSingle
                  ? (chosen
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded)
                  : (chosen
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded),
              size: 19,
              color: chosen ? AppConstants.violet : AppConstants.textLight,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                mod.name,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                  color: AppConstants.textDark,
                ),
              ),
            ),
            Text(
              priceLabel,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: mod.price > 0
                    ? (chosen ? AppConstants.violet : AppConstants.textMedium)
                    : AppConstants.textLight,
              ),
            ),
            if (!isSingle && chosen) ...[
              const SizedBox(width: 8),
              _MiniStepBtn(
                icon: Icons.remove_rounded,
                onTap: () => onChangeQty(mod, -1),
              ),
              SizedBox(
                width: 24,
                child: Text(
                  '$qty',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textDark,
                  ),
                ),
              ),
              _MiniStepBtn(
                icon: Icons.add_rounded,
                onTap: canIncrement ? () => onChangeQty(mod, 1) : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniStepBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _MiniStepBtn({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: enabled ? AppConstants.surface : AppConstants.border,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppConstants.borderMedium),
        ),
        child: Icon(
          icon,
          size: 15,
          color: enabled ? AppConstants.textDark : AppConstants.textLight,
        ),
      ),
    );
  }
}

/// Compact cart sub-line renderer showing selected Combo included items,
/// centralized Modifier Sets, or legacy per-product modifiers inside Cart cards.
class CartCustomizationLinesView extends StatelessWidget {
  final CartItem item;
  final bool dense;

  const CartCustomizationLinesView({
    super.key,
    required this.item,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = dense ? 11.0 : 11.5;

    if (item.product.isCombo &&
        (item.comboSelections.isNotEmpty ||
            item.product.comboItems.isNotEmpty)) {
      if (item.comboSelections.isNotEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final ci in item.comboSelections) ...[
              Text(
                '> ${ci.includedProduct.name}',
                style: GoogleFonts.inter(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.amber,
                ),
              ),
              for (final m in ci.selectedModifiers)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    '• ${m.formattedLabel}${m.unitPrice > 0 ? ' (+${AppConstants.money(m.totalPerParentUnit)})' : ''}',
                    style: GoogleFonts.inter(
                      fontSize: fontSize - 0.5,
                      color: AppConstants.violet,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final ci in item.product.comboItems)
            Text(
              '> ${ci.name}',
              style: GoogleFonts.inter(
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                color: AppConstants.amber,
              ),
            ),
        ],
      );
    }

    if (item.modifierEntries.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in item.modifierEntries)
            Text(
              '• ${m.modifierName}${m.quantity > 1 ? ' (x${m.quantity})' : ''}${m.unitPrice > 0 ? ' (+${AppConstants.money(m.totalPerParentUnit)})' : ''}',
              style: GoogleFonts.inter(
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                color: AppConstants.violet,
              ),
            ),
        ],
      );
    }

    if (item.selectedModifiers.isNotEmpty) {
      final counts = <String, int>{};
      for (final m in item.selectedModifiers) {
        counts[m.name] = (counts[m.name] ?? 0) + 1;
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in counts.entries)
            Text(
              entry.value > 1
                  ? '• ${entry.key} (x${entry.value})'
                  : '• ${entry.key}',
              style: GoogleFonts.inter(
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                color: AppConstants.violet,
              ),
            ),
        ],
      );
    }

    return const SizedBox.shrink();
  }
}
