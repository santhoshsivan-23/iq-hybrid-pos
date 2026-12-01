import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'constants/app_constants.dart';
import 'screens/app_restart_loading_screen.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/main_screen.dart';
import 'screens/terminal_selection_screen.dart';
import 'printing/inbuilt_printer.dart';
import 'services/auth_service.dart';
import 'services/business_module_service.dart';
import 'services/cash_float_service.dart';
import 'services/kitchen_auto_print.dart';
import 'services/license_reminder_service.dart';
import 'services/notification_center.dart';
import 'services/receipt_auto_print.dart';
import 'services/image_sync_service.dart';
import 'services/socket_service.dart';
import 'services/startup_license_service.dart';
import 'services/terminal_service.dart';
import 'state/floor_plan_state.dart';
import 'state/product_catalog.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize local image storage directory before rendering the first frame
  // so cached product images load directly from Android storage with zero network calls.
  await ImageSyncService.instance.initialize();

  // Automatically detect and initialize supported built-in printers (SUNMI, iMin, PAX)
  // on Android without blocking startup or requiring manual setup.
  unawaited(InbuiltPrinterManager.instance.autoDetectAndInitialize());

  // Enable immersive sticky full-screen mode when the app launches:
  // Hides the Android status bar and navigation bar by default, while allowing
  // them to temporarily appear via system edge-swipe gestures and auto-hide afterward.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  // Validate license on startup (calls POS Modules API, updates locally stored expiration date)
  final licenseResult = await StartupLicenseService.instance.validateStartupLicense();

  final isLoggedIn = await AuthService.instance.isLoggedIn();
  if (licenseResult.isExpired && isLoggedIn) {
    // Prevent access to POS if license has expired
    await AuthService.instance.logout();
  } else if (isLoggedIn) {
    final user = await AuthService.instance.getStoredUser();
    if (user != null && user.businessId.isNotEmpty) {
      await BusinessModuleService.instance.initializeForSession(user.businessId);
    }
  }

  // Restore the terminal before the first frame: printing and the live order
  // feed both read it, and a screen that renders before it is loaded would
  // briefly behave like an unidentified device.
  final terminal = await TerminalService.instance.loadStoredTerminal();

  // A signed-in session that has not picked a terminal resumes at the picker,
  // not the dashboard — the POS is unusable until the device knows what it is.
  final String initialRoute;
  if (licenseResult.isExpired || !isLoggedIn) {
    initialRoute = '/login';
  } else if (terminal == null) {
    initialRoute = '/terminal';
  } else {
    final cashStatus = await CashFloatService.instance.checkStatus(terminalId: terminal.id);
    if (cashStatus.requestSucceeded && !cashStatus.isOpen) {
      // Neither Primary nor Subterminals may enter /main without an open Cash Register.
      await TerminalService.instance.clearTerminal();
      initialRoute = '/terminal';
    } else {
      initialRoute = '/main';
      if (cashStatus.isOpen) {
        unawaited(CashFloatService.instance.fetchCurrentShift());
      }
      await SocketService.instance.connect();
      // Started alongside the socket, not from a screen: an order arriving from
      // a handheld has to reach the kitchen printer whatever section the cashier
      // happens to have open.
      KitchenAutoPrint.instance.start();
      // Companion receipt auto-print: prints customer receipts on this device
      // when Sub terminals complete orders (Primary Terminal only; the service
      // checks PrintGate.allowed on every event and skips silently otherwise).
      ReceiptAutoPrint.instance.start();
      // Same reason, for the header's bell: an order landing while the cashier
      // is in Inventory still has to show up in the list when they come back.
      await NotificationCenter.instance.start();

      // Deliberately not awaited. The stored catalogue is read while the first
      // frame is drawn, so Quick Sale opens onto a menu instead of a spinner —
      // but a slow disk, or an empty cache that has to download 5,000 products,
      // must never be the thing standing between the cashier and a running till.
      unawaited(ProductCatalog.instance.ensureLoaded());

      // Same pattern for the floor plan. Dine-In opens onto the cached floor
      // map rather than showing a spinner while tables are fetched.
      unawaited(FloorPlanState.instance.ensureLoaded());
    }
  }

  runApp(
    RestartWidget(
      initialRoute: initialRoute,
      builder: (route) => POSApp(initialRoute: route),
    ),
  );
}

/// Root application widget that enables completely restarting the app lifecycle
/// and reconstructing the entire widget tree from scratch with a fresh route.
class RestartWidget extends StatefulWidget {
  final Widget Function(String route) builder;
  final String initialRoute;

  const RestartWidget({
    super.key,
    required this.builder,
    required this.initialRoute,
  });

  /// Triggers a complete application restart from the root widget.
  static void restartApp(BuildContext context, {String nextRoute = '/login'}) {
    POSApp.resetNavigatorKey();
    final state = context.findAncestorStateOfType<_RestartWidgetState>();
    if (state != null) {
      state.restartApp(nextRoute: nextRoute);
    } else {
      try {
        Navigator.of(context).pushNamedAndRemoveUntil(nextRoute, (route) => false);
      } catch (_) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    }
  }

  @override
  State<RestartWidget> createState() => _RestartWidgetState();
}

class _RestartWidgetState extends State<RestartWidget> {
  Key _key = UniqueKey();
  late String _currentRoute;

  @override
  void initState() {
    super.initState();
    _currentRoute = widget.initialRoute;
  }

  void restartApp({String nextRoute = '/login'}) {
    POSApp.resetNavigatorKey();
    setState(() {
      _currentRoute = nextRoute;
      _key = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: _key,
      child: widget.builder(_currentRoute),
    );
  }
}

class POSApp extends StatefulWidget {
  static GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Resets the navigator key so that subsequent application rebuilds create a
  /// completely fresh [NavigatorState] starting at the new initialRoute instead of
  /// retaining the previous route stack.
  static void resetNavigatorKey() {
    navigatorKey = GlobalKey<NavigatorState>();
  }

  final String initialRoute;
  const POSApp({super.key, required this.initialRoute});

  @override
  State<POSApp> createState() => _POSAppState();
}

class _POSAppState extends State<POSApp> {
  Timer? _licenseReminderTimer;

  @override
  void initState() {
    super.initState();
    _licenseReminderTimer = Timer(
      LicenseReminderService.instance.startupDelay,
      () {
        if (!mounted) return;
        LicenseReminderService.instance.checkAndShowIfNeeded(
          () => POSApp.navigatorKey.currentState?.overlay?.context ??
              POSApp.navigatorKey.currentContext,
        );
      },
    );
  }

  @override
  void dispose() {
    _licenseReminderTimer?.cancel();
    _licenseReminderTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: POSApp.navigatorKey,
      title: 'IQ Pos',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      initialRoute: widget.initialRoute,
      routes: {
        '/login': (_) => const LoginScreen(),
        '/register': (_) => const RegisterScreen(),
        '/terminal': (_) => const TerminalSelectionScreen(),
        '/main': (_) => const MainScreen(),
        '/restart': (_) => const AppRestartLoadingScreen(),
      },
    );
  }

  ThemeData _buildTheme() {
    final base = ThemeData.dark();
    return base.copyWith(
      scaffoldBackgroundColor: AppConstants.backgroundDark,
      colorScheme: const ColorScheme.dark(
        primary: AppConstants.primary,
        secondary: AppConstants.accent,
        surface: AppConstants.surfaceDark,
        error: AppConstants.error,
      ),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: AppConstants.textPrimary,
        displayColor: AppConstants.textPrimary,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppConstants.inputFill,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: AppConstants.surfaceDark,
        contentTextStyle: TextStyle(color: AppConstants.textPrimary),
      ),
    );
  }
}
