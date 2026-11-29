import '../models/modifier_model.dart';
import '../models/product_model.dart';
import '../models/product_modifier_model.dart';

/// Canonical key identifying a product + its customization & unit price.
///
/// Legacy signature kept for existing modifier-product callers & tests.
String cartSignature(
  ProductModel product,
  List<ProductModifierModel> modifiers,
  double unitPrice,
) {
  final names = modifiers.map((m) => m.name).toList()..sort();
  return '${product.id}|${names.join(',')}|${unitPrice.toStringAsFixed(2)}';
}

/// Extended cart signature supporting centralized Modifier Sets (including
/// duplicate modifier quantities) and per-included-item Combo selections.
String cartSignatureV2({
  required ProductModel product,
  required double unitPrice,
  List<ProductModifierModel> legacyModifiers = const [],
  List<SelectedModifierEntry> modifierEntries = const [],
  List<SelectedComboItemConfig> comboSelections = const [],
}) {
  if (modifierEntries.isEmpty && comboSelections.isEmpty) {
    return cartSignature(product, legacyModifiers, unitPrice);
  }

  final parts = <String>[];
  if (comboSelections.isNotEmpty) {
    for (var i = 0; i < comboSelections.length; i++) {
      final ci = comboSelections[i];
      final modParts = ci.selectedModifiers
          .map(
            (m) =>
                '${m.includedProductId ?? ci.includedProduct.id}:${m.modifierSetId ?? 0}:${m.modifierId ?? 0}:${m.modifierName}x${m.quantity}@${m.unitPrice.toStringAsFixed(2)}',
          )
          .toList()
        ..sort();
      parts.add('C$i:${ci.includedProduct.id}[${modParts.join(',')}]');
    }
  } else {
    final modParts = modifierEntries
        .map(
          (m) =>
              '${m.modifierSetId ?? 0}:${m.modifierId ?? 0}:${m.modifierName}x${m.quantity}@${m.unitPrice.toStringAsFixed(2)}',
        )
        .toList()
      ..sort();
    parts.add('M[${modParts.join(',')}]');
  }

  return '${product.id}|${parts.join(';')}|${unitPrice.toStringAsFixed(2)}';
}
