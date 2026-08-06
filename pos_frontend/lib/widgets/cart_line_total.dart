import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../utils/currency.dart';

/// The tappable line total shown at the right of a cart row, plus the popup it
/// opens for editing that total directly.
///
/// Dine-In and Quick Sale render the same cart row, so both drive this widget
/// rather than keeping two copies of the dialog in step.

/// Fixed width of the total. The cart row must not reflow when a value grows,
/// so the slot is a constant and the text scales down inside it instead.
const double kCartLineTotalWidth = 92;

/// Fixed width of the quantity readout, for the same reason: 1 and 99 have to
/// occupy the same space or every row jitters as staff tap +/-.
const double kCartQtyWidth = 30;

class CartLineTotal extends StatelessWidget {
  /// Current line total — unit price times quantity.
  final double total;

  /// Called with the new line total once the user confirms the popup.
  final ValueChanged<double> onTotalChanged;

  /// Shown in the popup so the user knows which line they are editing.
  final String productName;

  /// Drives the popup's "x xx = yy" readout and the derived unit price.
  final int quantity;

  final double fontSize;

  const CartLineTotal({
    super.key,
    required this.total,
    required this.onTotalChanged,
    required this.productName,
    required this.quantity,
    this.fontSize = 13,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: kCartLineTotalWidth,
      child: InkWell(
        onTap: () async {
          final updated = await showPriceUpdateDialog(
            context,
            productName: productName,
            quantity: quantity,
            currentTotal: total,
          );
          if (updated != null) onTotalChanged(updated);
        },
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              // scaleDown rather than ellipsis: a long total stays readable
              // and, more importantly, never widens the row.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatCurrency(total),
                    maxLines: 1,
                    style: GoogleFonts.inter(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.posTextDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              // A small pencil is the only affordance that this figure is
              // editable — without it the total reads as plain output.
              Icon(
                Icons.edit_outlined,
                size: 11,
                color: AppConstants.posTextLight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the Price Update popup for one cart line.
///
/// Returns the new **line total**, or null if the user cancelled. The caller
/// converts that back into a unit price; this dialog deliberately knows nothing
/// about how the line is stored.
Future<double?> showPriceUpdateDialog(
  BuildContext context, {
  required String productName,
  required int quantity,
  required double currentTotal,
}) {
  final controller = TextEditingController(
    text: currentTotal.toStringAsFixed(2),
  );
  // Preselected so a tap-and-type overwrites, which is how this gets used at
  // the counter — staff retype the figure rather than editing digits.
  controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: controller.text.length,
  );

  String? error;

  return showDialog<double>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDlgState) {
        final parsed = double.tryParse(controller.text.trim());
        final derivedUnit = (parsed != null && quantity > 0)
            ? parsed / quantity
            : null;

        void submit() {
          final value = double.tryParse(controller.text.trim());
          if (value == null) {
            setDlgState(() => error = 'Enter a valid amount');
            return;
          }
          if (value < 0) {
            setDlgState(() => error = 'Amount cannot be negative');
            return;
          }
          Navigator.pop(ctx, value);
        }

        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.sell_outlined,
                  color: AppConstants.posGreen,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Update Price',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    Text(
                      productName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total for $quantity ${quantity == 1 ? 'item' : 'items'}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.posTextMedium,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onChanged: (_) => setDlgState(() => error = null),
                  onSubmitted: (_) => submit(),
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.posTextDark,
                  ),
                  decoration: InputDecoration(
                    prefixText: '₹ ',
                    prefixStyle: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppConstants.posTextMedium,
                    ),
                    errorText: error,
                    filled: true,
                    fillColor: const Color(0xFFF9FAFB),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppConstants.posGreen,
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Editing the total is really a unit-price override, so show
                // what each item will cost before the user commits to it.
                Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: AppConstants.posTextLight,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        derivedUnit == null
                            ? 'Enter the new total for this line.'
                            : '${formatCurrency(derivedUnit)} each × $quantity',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppConstants.posTextMedium,
                        ),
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
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posTextMedium,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                'Update',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    ),
  );
}
