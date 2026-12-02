import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';
import 'auth_service.dart';
import 'barcode_scanner_service.dart';
import 'cash_float_service.dart';
import 'kitchen_auto_print.dart';
import 'notification_center.dart';
import 'product_lookup_service.dart';
import 'receipt_auto_print.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Tears down terminal-scoped services and clears the stored terminal selection
/// while keeping the user signed in so they can select a terminal on `/terminal`.
Future<void> leaveTerminalSession() async {
  await KitchenAutoPrint.instance.stop();
  ReceiptAutoPrint.instance.stop();
  await NotificationCenter.instance.stop();
  await BarcodeScannerService.instance.stop();
  ProductLookupService.instance.clearCache();
  await SocketService.instance.disconnect();
  await TerminalService.instance.clearTerminal();
  CashFloatService.instance.isOpen.value = false;
  CashFloatService.instance.currentShift.value = null;
}

/// Tears down everything a signed-in session owns.
///
/// Signing out has seven parts now — the two auto-printers, the scanner, the
/// loaded product catalogue, the token, the selected terminal and the live
/// socket — and leaving any one behind causes a real bug: a stale terminal
/// would let the next user print from a station they did not choose, a live
/// socket would keep delivering another business's orders after the switch, a
/// listener left running would print another restaurant's tickets on this
/// counter's printer, and a catalogue left in memory would show the next user
/// the previous one's menu. Every logout button calls this rather than
/// clearing the token alone.
Future<void> signOut() async {
  // Auto-print services first: they are the only ones that put ink on paper,
  // so they must stop before anything else has a chance to deliver one more
  // event.
  await KitchenAutoPrint.instance.stop();
  ReceiptAutoPrint.instance.stop();

  // The scanner owns a global keyboard handler. Left installed it would read
  // the login screen the next user types their password into, and its cached
  // lookups belong to a catalogue this device is about to stop being signed in
  // to.
  await BarcodeScannerService.instance.stop();
  ProductLookupService.instance.clearCache();

  // The loaded catalogue goes; the stored one stays. Every cached row carries
  // the business it belongs to, so the next sign-in decides for itself: the
  // same restaurant reads its own menu straight off disk, a different one has
  // these rows dropped before it reads. Wiping here would only make the common
  // case — the same shop opening again tomorrow — pay for a download.
  ProductCatalog.instance.endSession();

  // Floor plan state follows the same logic as the product catalogue: the
  // in-memory floors and tables go, but the SQLite rows stay on disk so the
  // same restaurant opens instantly next time. A different business has its
  // rows dropped by retainOnly() during the next ensureLoaded().
  FloorPlanState.instance.endSession();

  // Socket next: it reads the token and the terminal, so closing it before
  // they are cleared avoids a reconnect racing the teardown.
  await SocketService.instance.disconnect();
  await TerminalService.instance.clearTerminal();
  await AuthService.instance.logout();
}
