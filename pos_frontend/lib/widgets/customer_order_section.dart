import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import 'add_customer_dialog.dart';
import 'dotted_divider.dart';

/// Customer Details section in Dine-In and QuickSale cart footer.
/// Includes:
/// - Top Dotted Divider
/// - Add Customer / Customer Details button on the left
/// - Customer Name & Phone Number (or "Walk-in") on the right
class CustomerOrderSection extends StatelessWidget {
  final String? customerName;
  final String? customerPhone;
  final ValueChanged<CustomerDialogResult> onCustomerChanged;

  const CustomerOrderSection({
    super.key,
    required this.customerName,
    required this.customerPhone,
    required this.onCustomerChanged,
  });

  bool get hasCustomer =>
      (customerPhone != null && customerPhone!.trim().isNotEmpty) ||
      (customerName != null &&
          customerName!.trim().isNotEmpty &&
          customerName!.trim().toLowerCase() != 'walk-in');

  Future<void> _openDialog(BuildContext context) async {
    final result = await showAddCustomerDialog(
      context,
      currentName: customerName,
      currentPhone: customerPhone,
    );
    if (result != null) {
      onCustomerChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Dotted divider below Discount & Coupon buttons
        const DottedDivider(
          height: 1.0,
          color: Color(0xFFD1D5DB),
          dotRadius: 1.5,
          spacing: 4.0,
        ),
        const SizedBox(height: 10),

        // 2. Customer Action Row: Button on Left, Customer info or "Walk-in" on Right
        Row(
          children: [
            // Left: Add Customer / Customer Details Button
            GestureDetector(
              onTap: () => _openDialog(context),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: hasCustomer
                      ? AppConstants.posGreenLight
                      : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hasCustomer
                        ? AppConstants.posGreenBorder
                        : const Color(0xFFE5E7EB),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hasCustomer
                          ? Icons.person_rounded
                          : Icons.person_add_alt_1_outlined,
                      size: 16,
                      color: hasCustomer
                          ? AppConstants.posGreenDark
                          : AppConstants.posTextDark,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      hasCustomer ? 'Customer Details' : 'Add Customer',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: hasCustomer
                            ? AppConstants.posGreenDark
                            : AppConstants.posTextDark,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),

            // Right: Customer Name & Phone OR "Walk-in"
            Expanded(
              child: GestureDetector(
                onTap: () => _openDialog(context),
                behavior: HitTestBehavior.opaque,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: hasCustomer
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              customerName?.isNotEmpty == true
                                  ? customerName!
                                  : 'Customer',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppConstants.posTextDark,
                              ),
                            ),
                            if (customerPhone?.isNotEmpty == true) ...[
                              const SizedBox(height: 1),
                              Text(
                                customerPhone!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppConstants.posTextMedium,
                                ),
                              ),
                            ],
                          ],
                        )
                      : Text(
                          'Walk-in',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.posTextMedium,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
