import 'auth_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';

/// Tears down everything a signed-in session owns.
///
/// Signing out has three parts now — the token, the selected terminal and the
/// live socket — and leaving any one behind causes a real bug: a stale terminal
/// would let the next user print from a station they did not choose, and a live
/// socket would keep delivering another business's orders after the switch.
/// Every logout button calls this rather than clearing the token alone.
Future<void> signOut() async {
  // Socket first: it reads the token and the terminal, so closing it before
  // they are cleared avoids a reconnect racing the teardown.
  await SocketService.instance.disconnect();
  await TerminalService.instance.clearTerminal();
  await AuthService.instance.logout();
}
