import '../models/product_model.dart';
import '../models/product_modifier_model.dart';

/// Identity used to decide whether adding a product tops up an existing cart
/// line or starts a new one.
///
/// Product alone is not enough: the same dish with different extras is two
/// different things to the kitchen, and merging them would send the wrong
/// ticket. Unit price is in the key as well, so a line whose total was manually
/// overridden is never silently merged back into one at the standard price.
/// A combo's contents are fixed by the product, so its id already covers them.
///
/// Shared by Quick Sale and Dine-In — and mirrored by `cartSignature` in the
/// Sub-Terminal app, which must group lines the same way or the same order
/// would arrive differently depending on which app rang it.
String cartSignature(
  ProductModel product,
  List<ProductModifierModel> modifiers,
  double unitPrice,
) {
  // Sorted: the same two extras chosen in a different order are the same line.
  final names = modifiers.map((m) => m.name).toList()..sort();
  return '${product.id}|${names.join(',')}|${unitPrice.toStringAsFixed(2)}';
}
