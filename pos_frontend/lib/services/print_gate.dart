import 'package:flutter/material.dart';
import '../constants/app_constants.dart';
import 'terminal_service.dart';

/// The one place that decides whether this device may print.
///
/// Receipt and kitchen printing belong to the Primary terminal. It owns the
/// printers, and if Sub terminals printed as well the kitchen would get a
/// duplicate ticket for every order a waiter sent from a tablet.
///
/// Both the receipt preview and [ReceiptService] route through here, so a print
/// path added later inherits the rule instead of having to remember it.
class PrintGate {
  PrintGate._();

  /// True only on the Primary terminal. False when no terminal has been
  /// selected — printing is never assumed.
  static bool get allowed => TerminalService.instance.canPrint;

  /// Which terminal this device is acting as, or null when none is chosen.
  ///
  /// Lets a print path tell "this order came from here" apart from "this order
  /// came from a handheld", which is the difference between a screen having
  /// already printed it and nobody having printed it at all.
  static int? get terminalId => TerminalService.instance.current?.id;

  /// Why printing is unavailable, phrased for the person holding the device.
  static String get reason {
    final terminal = TerminalService.instance.current;
    if (terminal == null) {
      return 'No terminal is selected on this device. '
          'Receipts print from the Primary terminal.';
    }
    return '${terminal.terminalName} is a Sub terminal. '
        'Receipts print from the Primary terminal.';
  }

  /// Shows [reason] as a snackbar. Call when something reached a print action
  /// that should not have been offered — a dead tap with no feedback reads as
  /// a broken app.
  static void explain(BuildContext context) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.print_disabled_rounded,
                color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(reason,
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
            ),
          ],
        ),
        backgroundColor: AppConstants.posTextDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
      ),
    );
  }
}
