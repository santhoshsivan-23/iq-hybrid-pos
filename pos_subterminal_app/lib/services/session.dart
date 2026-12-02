import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';
import 'auth_service.dart';
import 'pos_service.dart';
import 'settings_service.dart';

/// Everything that tears down a Sub-Terminal session, in one place.
Future<void> signOut() async {
  ProductCatalog.instance.endSession();
  FloorPlanState.instance.endSession();
  await SettingsService.instance.resetForTests();
  await PosService.instance.clearTerminal();
  await AuthService.instance.logout();
}
