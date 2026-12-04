import 'dart:async';

import '../models/user_model.dart';
import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';
import 'auth_service.dart';
import 'barcode_scanner_service.dart';
import 'business_module_service.dart';
import 'cash_float_service.dart';
import 'kitchen_auto_print.dart';
import 'notification_center.dart';
import 'printer_service.dart';
import 'product_lookup_service.dart';
import 'receipt_auto_print.dart';
import 'settings_service.dart';
import 'socket_service.dart';
import 'terminal_service.dart';
import 'today_report_background_service.dart';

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

/// Clears every in-memory and runtime binding (auto-printers, scanner,
/// lookup caches, in-memory catalog/floors, notifications, socket, terminal,
/// cash shift state, printer group cache) without touching stored credentials.
Future<void> resetRuntimeServices() async {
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
  // the business it belongs to, so the next sign-in decides for itself.
  ProductCatalog.instance.endSession();
  FloorPlanState.instance.endSession();

  // Socket & notifications before clearing token/terminal so reconnects cannot
  // race teardown.
  await NotificationCenter.instance.stop();
  TodayReportBackgroundService.instance.reset();
  await SocketService.instance.disconnect();
  await TerminalService.instance.clearTerminal();
  CashFloatService.instance.isOpen.value = false;
  CashFloatService.instance.currentShift.value = null;
  PrinterService.instance.clearSessionCache();
}

/// Starts background/local services bound to an authenticated POS terminal
/// without triggering automatic Product API or Product Image API network syncs.
Future<void> startActiveTerminalServices() async {
  // Connect now so the terminal joins its business room for live events.
  await SocketService.instance.connect();
  KitchenAutoPrint.instance.start();
  // Companion service: silently prints customer receipts for Sub-terminal
  // orders on the Primary Terminal. Checks PrintGate.allowed internally.
  ReceiptAutoPrint.instance.start();
  unawaited(NotificationCenter.instance.start());

  // Pre-load the floor plan, product catalogue, and local label settings from SQLite / local storage,
  // while syncing latest floor/table statuses once at launch/terminal entry.
  unawaited(FloorPlanState.instance.syncTableStatusesOnLaunch());
  unawaited(ProductCatalog.instance.ensureLoaded());
  unawaited(SettingsService.instance.getLabelPrintingSettings());
  unawaited(SettingsService.instance.getBarcodeLabelPrintingSettings());
}

/// Tears down everything a signed-in session owns while keeping previously
/// authenticated users saved in SQLite `users` with `is_active = 0`.
Future<void> signOut() async {
  await resetRuntimeServices();
  await AuthService.instance.logout();
}

/// Switches the POS application cleanly to [user] after login or session
/// validation, clearing any lingering runtime state from a previous user first.
Future<void> activateAuthenticatedUser({
  required UserModel user,
  required String token,
  Map<String, dynamic>? rawUserJson,
}) async {
  await signOut();
  await AuthService.instance.activateSession(
    user: user,
    token: token,
    rawUserJson: rawUserJson,
  );
  if (user.businessId.isNotEmpty) {
    await BusinessModuleService.instance.initializeForSession(user.businessId);
  }
}
