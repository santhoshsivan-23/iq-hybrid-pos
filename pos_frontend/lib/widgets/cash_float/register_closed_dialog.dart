import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_constants.dart';
import '../../services/cash_float_service.dart';
import '../../services/terminal_service.dart';
import 'open_shift_dialog.dart';

/// Informational modal displayed on Subterminals when an active Cash Register shift
/// has not yet been opened on the Primary Terminal.
///
/// Enforces Business Rule 6:
/// "If a Subterminal logs in and no active Cash Register exists for the current business day,
/// display a message instructing the user to open the Cash Register from the Primary Terminal
/// before proceeding with cash sales."
class RegisterClosedDialog extends StatelessWidget {
  final String? customMessage;

  const RegisterClosedDialog({super.key, this.customMessage});

  /// Displays the register closed dialog.
  static Future<void> show(BuildContext context, {String? customMessage}) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => RegisterClosedDialog(customMessage: customMessage),
    );
  }

  /// Convenience helper to guard cash transactions.
  ///
  /// Returns `true` if the transaction is allowed to proceed:
  /// - Non-cash transactions are always allowed.
  /// - Requires [CashFloatService.isOpen.value == true] for cash transactions.
  ///   - On Subterminals, displays [RegisterClosedDialog].
  ///   - On Primary Terminal (e.g. after closing Shift 1), prompts [OpenShiftDialog].
  static bool checkCanTransact({
    required BuildContext context,
    String paymentMethod = 'Cash',
  }) {
    final isCash = paymentMethod.trim().toLowerCase() == 'cash';
    if (!isCash) return true;

    final terminal = TerminalService.instance.current;
    final isSub = terminal?.isSub ?? false;
    final isOpen = CashFloatService.instance.isOpen.value;

    if (!isOpen) {
      if (isSub) {
        show(context);
      } else {
        OpenShiftDialog.show(context);
      }
      return false;
    }

    return true;
  }

  /// Handles a backend `{ "register_closed": true }` error payload on POS terminals.
  ///
  /// Syncs local register state (`isOpen = false`, `currentShift = null`), then:
  /// - On Subterminals: opens [RegisterClosedDialog] directing staff to Primary.
  /// - On Primary Terminal: opens [OpenShiftDialog] so the cashier can open a
  ///   new shift without losing the current cart.
  static Future<void> handleRegisterClosedResponse(
    BuildContext context, {
    String? customMessage,
  }) {
    CashFloatService.instance.isOpen.value = false;
    CashFloatService.instance.currentShift.value = null;

    final terminal = TerminalService.instance.current;
    final isSub = terminal?.isSub ?? false;

    if (isSub) {
      return show(context, customMessage: customMessage);
    }
    return OpenShiftDialog.show(context);
  }

  @override
  Widget build(BuildContext context) {
    const defaultMsg =
        'Cash Register is not opened for today. Please open the Cash Register '
        'from the Primary Terminal before proceeding with cash sales.';

    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      title: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: const Icon(
              Icons.lock_outline_rounded,
              color: Color(0xFFD97706),
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cash Register Closed',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 16.5,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Action required on Primary Terminal',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextLight,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF9FAFB),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: Color(0xFFB45309),
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  customMessage ?? defaultMsg,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppConstants.posTextDark,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppConstants.posGreen,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            'Understood',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
        ),
      ],
      ),
    );
  }
}

