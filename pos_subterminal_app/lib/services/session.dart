import 'auth_service.dart';
import 'pos_service.dart';

/// Clears both halves of a session.
///
/// The terminal has to go with the token: leaving it behind would let the next
/// person to sign in on this handset place orders stamped with a station they
/// never chose.
Future<void> signOut() async {
  await PosService.instance.clearTerminal();
  await AuthService.instance.logout();
}
