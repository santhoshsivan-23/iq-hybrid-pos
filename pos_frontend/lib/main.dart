import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'constants/app_constants.dart';
import 'data/business_details_sqlite.dart';
import 'data/user_sqlite.dart';
import 'screens/app_restart_loading_screen.dart';
import 'screens/app_update_screen.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/main_screen.dart';
import 'screens/terminal_selection_screen.dart';
import 'screens/user_selection_screen.dart';
import 'printing/inbuilt_printer.dart';
import 'services/auth_service.dart';
import 'services/business_module_service.dart';
import 'services/license_reminder_service.dart';
import 'services/image_sync_service.dart';
import 'services/session.dart';
import 'services/startup_license_service.dart';
import 'services/terminal_service.dart';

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

  // Always open onto the App Update Check screen first before any login/home screen.
  // Existing startup license validation and session restoration run when continuing
  // into the resolved POS route.
  runApp(
    RestartWidget(
      initialRoute: '/update-check',
      builder: (route) => POSApp(
        initialRoute: route,
        onResolveNextRoute: resolvePostUpdateStartupRoute,
      ),
    ),
  );
}

/// Executes the existing startup session restoration, license check, route
/// resolution, and terminal service initialization once the update screen continues.
Future<String> resolvePostUpdateStartupRoute() async {
  // Restore any active SQLite user credentials before validating license on startup.
  if (!await AuthService.instance.isLoggedIn()) {
    final activeRecord = await UserSqlite.instance.getActiveUser();
    if (activeRecord != null && activeRecord.sessionToken.trim().isNotEmpty) {
      await AuthService.instance.restoreActiveUserSession(activeRecord);
    }
  }

  // Validate license on startup (calls POS Modules API, updates locally stored expiration date)
  final licenseResult =
      await StartupLicenseService.instance.validateStartupLicense();
  final nextRoute = await resolveStartupRoute(
    licenseExpired: licenseResult.isExpired,
  );

  if (nextRoute == '/main') {
    unawaited(startActiveTerminalServices());
  }

  return nextRoute;
}

/// Resolves which screen the app opens onto on normal startup or reopen.
///
/// If an active user (`is_active = 1`) exists in local SQLite, restores their
/// session directly into `/main` (when a terminal is saved) or `/terminal`
/// without forcing `/user-selection`. Opens `/user-selection` only after logout
/// (when stored users exist with `is_active = 0`), or `/login` on first launch
/// or license expiry.
Future<String> resolveStartupRoute({required bool licenseExpired}) async {
  final isLoggedIn = await AuthService.instance.isLoggedIn();
  var hasStoredUsers = await UserSqlite.instance.hasUsers();

  // Backfill any pre-existing active user into SQLite on first upgrade.
  if (!hasStoredUsers && isLoggedIn) {
    final storedUser = await AuthService.instance.getStoredUser();
    final storedToken = await AuthService.instance.getToken();
    if (storedUser != null && storedToken != null && storedToken.isNotEmpty) {
      final savedTerminal = await TerminalService.instance.loadStoredTerminal();
      await UserSqlite.instance.upsertUser(
        storedUser,
        sessionToken: storedToken,
        isActive: savedTerminal != null,
      );
      hasStoredUsers = true;
    }
  }

  if (licenseExpired) {
    if (isLoggedIn || await UserSqlite.instance.getActiveUser() != null) {
      await signOut();
    }
    return '/login';
  }

  final activeRecord = await UserSqlite.instance.getActiveUser();
  if (activeRecord != null && activeRecord.sessionToken.trim().isNotEmpty) {
    await AuthService.instance.restoreActiveUserSession(activeRecord);
    final bizId = activeRecord.user.businessId;
    if (bizId.isNotEmpty) {
      final localConfig =
          await BusinessDetailsSqlite.instance.getBusinessDetails(bizId);
      final fallbackConfig = activeRecord.moduleConfig;
      if (localConfig != null) {
        BusinessModuleService.instance.configNotifier.value = localConfig;
      } else if (fallbackConfig != null) {
        BusinessModuleService.instance.configNotifier.value = fallbackConfig;
      }
    }
    final savedTerminal = await TerminalService.instance.loadStoredTerminal();
    return savedTerminal != null ? '/main' : '/terminal';
  }

  if (hasStoredUsers) {
    await signOut();
    return '/user-selection';
  }

  return '/login';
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
  final Future<String> Function()? onResolveNextRoute;

  const POSApp({
    super.key,
    required this.initialRoute,
    this.onResolveNextRoute,
  });

  @override
  State<POSApp> createState() => _POSAppState();
}

class _POSAppState extends State<POSApp> {
  Timer? _licenseReminderTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initialRoute != '/update-check') {
      _scheduleLicenseReminder();
    }
  }

  void _scheduleLicenseReminder() {
    _licenseReminderTimer?.cancel();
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
        '/update-check': (_) => AppUpdateScreen(
              resolveNextRoute:
                  widget.onResolveNextRoute ?? resolvePostUpdateStartupRoute,
              onNavigateNext: (nextRoute) {
                _scheduleLicenseReminder();
                POSApp.navigatorKey.currentState?.pushNamedAndRemoveUntil(
                  nextRoute,
                  (_) => false,
                );
              },
            ),
        '/login': (_) => const LoginScreen(),
        '/user-selection': (_) => const UserSelectionScreen(),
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
