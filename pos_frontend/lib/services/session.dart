import 'auth_service.dart';
import 'barcode_scanner_service.dart';
import 'kitchen_auto_print.dart';
import 'product_lookup_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Tears down everything a signed-in session owns.
///
/// Signing out has five parts now — the auto-printer, the scanner, the token,
/// the selected terminal and the live socket — and leaving any one behind
/// causes a real bug: a stale terminal would let the next user print from a
/// station they did not choose, a live socket would keep delivering another
/// business's orders after the switch, and a listener left running would print
/// another restaurant's tickets on this counter's printer. Every logout button
/// calls this rather than clearing the token alone.
Future<void> signOut() async {
  // Auto-print first: it is the only one of these that puts ink on paper, so
  // it must stop before anything else has a chance to deliver one more event.
  await KitchenAutoPrint.instance.stop();

  // The scanner owns a global keyboard handler. Left installed it would read
  // the login screen the next user types their password into, and its cached
  // lookups belong to a catalogue this device is about to stop being signed in
  // to.
  await BarcodeScannerService.instance.stop();
  ProductLookupService.instance.clearCache();

  // Socket next: it reads the token and the terminal, so closing it before
  // they are cleared avoids a reconnect racing the teardown.
  await SocketService.instance.disconnect();
  await TerminalService.instance.clearTerminal();
  await AuthService.instance.logout();
}
