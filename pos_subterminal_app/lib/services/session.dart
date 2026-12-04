import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';
import 'auth_service.dart';
import 'pos_service.dart';
import 'settings_service.dart';

/// Clears every part of a session.
///
/// The terminal has to go with the token: leaving it behind would let the next
/// person to sign in on this handset place orders stamped with a station they
/// never chose. The loaded catalogue goes with them, so nobody sees the
/// previous user's menu.
///
/// What stays is the catalogue on *disk*. Every cached row carries the business
/// it belongs to, so the next sign-in decides for itself: the same restaurant
/// reads its own menu straight off storage, a different one has these rows
/// dropped before it reads. Wiping here would only make the common case — the
/// same restaurant's staff signing in tomorrow — pay for a download.
Future<void> signOut() async {
  ProductCatalog.instance.endSession();
  FloorPlanState.instance.endSession();
  SettingsService.instance.endSession();
  await PosService.instance.clearTerminal();
  await AuthService.instance.logout();
}
