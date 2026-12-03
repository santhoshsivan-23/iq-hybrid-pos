import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../utils/api_error_helper.dart';
import '../utils/currency.dart';
import 'api_error_toaster.dart';

/// Shows the Order Completed popup immediately while completion API request processes.
///
/// Initially displays only the loader inside the popup.
/// Once the response is received successfully, displays the order completion details.
/// If the request fails, displays an appropriate error message with Retry and Close options.
Future<void> showOrderCompletedDialog({
  required BuildContext context,
  required String orderNum,
  String? tableName,
  String? floorName,
  String orderType = 'Dine-In',
  required String selectedPaymentMethod,
  required double initialPaidTotal,
  required Future<Map<String, dynamic>> Function() onCompleteOrder,
  required VoidCallback onFinish,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => OrderCompletedDialog(
      orderNum: orderNum,
      tableName: tableName,
      floorName: floorName,
      orderType: orderType,
      selectedPaymentMethod: selectedPaymentMethod,
      initialPaidTotal: initialPaidTotal,
      onCompleteOrder: onCompleteOrder,
      onFinish: onFinish,
    ),
  );
}

class OrderCompletedDialog extends StatefulWidget {
  final String orderNum;
  final String? tableName;
  final String? floorName;
  final String orderType;
  final String selectedPaymentMethod;
  final double initialPaidTotal;
  final Future<Map<String, dynamic>> Function() onCompleteOrder;
  final VoidCallback onFinish;

  const OrderCompletedDialog({
    super.key,
    required this.orderNum,
    this.tableName,
    this.floorName,
    this.orderType = 'Dine-In',
    required this.selectedPaymentMethod,
    required this.initialPaidTotal,
    required this.onCompleteOrder,
    required this.onFinish,
  });

  @override
  State<OrderCompletedDialog> createState() => _OrderCompletedDialogState();
}

class _OrderCompletedDialogState extends State<OrderCompletedDialog> {
  bool _isLoading = true;
  String? _errorMessage;
  String? _completedOrderNum;
  double? _paidTotal;

  @override
  void initState() {
    super.initState();
    _runCompletion();
  }

  Future<void> _runCompletion() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await widget.onCompleteOrder();
      if (!mounted) return;

      if (res['success'] == true) {
        setState(() {
          _isLoading = false;
          _errorMessage = null;
          _completedOrderNum = res['order_number'] as String? ?? widget.orderNum;
          _paidTotal = res['grand_total'] != null
              ? AppConstants.parseDouble(res['grand_total'])
              : (res['payable_amount'] != null
                  ? AppConstants.parseDouble(res['payable_amount'])
                  : widget.initialPaidTotal);
        });
      } else {
        final msg = ApiErrorHelper.sanitizeFailureMessage(
          res['message']?.toString(),
        );
        ApiErrorToaster.showIfStandardFailure(context, message: msg);
        setState(() {
          _isLoading = false;
          _errorMessage = msg;
        });
      }
    } catch (err) {
      if (!mounted) return;
      final raw = err.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      final msg = ApiErrorHelper.sanitizeFailureMessage(raw);
      ApiErrorToaster.showIfStandardFailure(context, message: msg);
      setState(() {
        _isLoading = false;
        _errorMessage = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 360,
          maxWidth: 360,
          minHeight: 290,
        ),
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const SizedBox(
        height: 290,
        child: Center(
          child: SizedBox(
            width: 38,
            height: 38,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: AppConstants.posGreen,
            ),
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppConstants.posRedLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.error_outline_rounded,
                    color: AppConstants.posRed,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Order Completion Error',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: AppConstants.posRed,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              _errorMessage!,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppConstants.posRed,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Could not save order completion status. Tap Retry to try again.',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: AppConstants.posTextMedium,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Close',
                    style: GoogleFonts.inter(
                      color: AppConstants.posTextMedium,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _runCompletion,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.posGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    elevation: 0,
                  ),
                  child: Text(
                    'Retry',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Success State
    final isQuickSale = widget.orderType == 'Quick Sale';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: AppConstants.posGreen,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Order Completed!',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: AppConstants.posTextDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Order: ${_completedOrderNum ?? widget.orderNum}',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 4),
          if (isQuickSale)
            Text(
              'Type: Quick Sale  •  Status: Completed',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Colors.black87,
              ),
            )
          else
            Text(
              'Floor: ${widget.floorName ?? "—"}  •  Table: ${widget.tableName ?? "—"}',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Colors.black87,
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'Payment: ${widget.selectedPaymentMethod}',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppConstants.posTextDark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Total: ${formatCurrency(_paidTotal ?? widget.initialPaidTotal)}',
            style: GoogleFonts.inter(
              color: AppConstants.posGreenDark,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isQuickSale
                ? 'Order saved. Kitchen ticket and order receipt sent to the printer.'
                : 'Table is now Available. Order moved to history.',
            style: GoogleFonts.inter(
              color: Colors.black87,
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                widget.onFinish();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppConstants.posGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                elevation: 0,
              ),
              child: Text(
                'Done',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
