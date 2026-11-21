import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_constants.dart';
import '../main.dart';
import '../services/auth_service.dart';
import '../services/barcode_scanner_service.dart';
import '../services/business_module_service.dart';
import '../services/image_sync_service.dart';
import '../services/kitchen_auto_print.dart';
import '../services/notification_center.dart';
import '../services/product_lookup_service.dart';
import '../services/receipt_auto_print.dart';
import '../services/settings_service.dart';
import '../services/socket_service.dart';
import '../services/terminal_service.dart';
import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';
import 'login_screen.dart';

/// Full-screen white restart loading screen.
///
/// Displayed when the user taps "Restart" in the Settings & POS Configuration screen.
/// Completely restarts the application lifecycle from the beginning:
/// 1. Tears down active runtime sessions, background listeners, and sockets.
/// 2. Calls the unified Sync Settings API and POS Modules API as part of startup.
/// 3. Reinitializes storage, image sync directories, and system UI mode.
/// 4. Clears authentication credentials and navigates back to [LoginScreen].
class AppRestartLoadingScreen extends StatefulWidget {
  /// Minimum time the white splash screen remains visible for visual stability.
  final Duration minDisplayDuration;

  /// Optional override for the restart sequence in unit and widget tests.
  final Future<void> Function()? onRestartSequence;

  /// Optional callback invoked upon completing the restart sequence.
  final VoidCallback? onComplete;

  const AppRestartLoadingScreen({
    super.key,
    this.minDisplayDuration = const Duration(milliseconds: 1400),
    this.onRestartSequence,
    this.onComplete,
  });

  @override
  State<AppRestartLoadingScreen> createState() => _AppRestartLoadingScreenState();
}

class _AppRestartLoadingScreenState extends State<AppRestartLoadingScreen> {
  String _statusMessage = 'Restarting application...';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _executeAppRestart();
    });
  }

  Future<void> _executeAppRestart() async {
    final startTime = DateTime.now();

    if (widget.onRestartSequence != null) {
      await widget.onRestartSequence!();
    } else {
      try {
        // 1. Capture current business ID while still authenticated
        final user = await AuthService.instance.getStoredUser();
        var businessId = user?.businessId ?? '';
        if (businessId.isEmpty) {
          businessId = BusinessModuleService.instance.currentConfig.businessId;
        }

        // 2. Teardown active background tasks, hardware listeners, and socket connection
        if (mounted) setState(() => _statusMessage = 'Stopping active services...');
        await KitchenAutoPrint.instance.stop();
        ReceiptAutoPrint.instance.stop();
        await NotificationCenter.instance.stop();
        await BarcodeScannerService.instance.stop();
        ProductLookupService.instance.clearCache();
        ProductCatalog.instance.endSession();
        FloorPlanState.instance.endSession();
        await SocketService.instance.disconnect();
        await TerminalService.instance.clearTerminal();

        // 3. Call Sync Settings API & POS Modules API as part of the startup flow
        if (mounted) setState(() => _statusMessage = 'Synchronizing settings & POS modules...');
        try {
          await SettingsService.instance.syncSettings().timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('[AppRestart] syncSettings warning: $e');
        }

        if (businessId.isNotEmpty) {
          try {
            await BusinessModuleService.instance.refreshFromBackend(businessId).timeout(const Duration(seconds: 5));
          } catch (e) {
            debugPrint('[AppRestart] refreshFromBackend warning: $e');
            await BusinessModuleService.instance.initializeForSession(businessId);
          }
        }

        // 4. Reinitialize application storage and system UI mode from the beginning
        if (mounted) setState(() => _statusMessage = 'Reinitializing system components...');
        try {
          await ImageSyncService.instance.initialize().timeout(const Duration(seconds: 5));
          if (Platform.isAndroid || Platform.isIOS) {
            await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
          }
        } catch (e) {
          debugPrint('[AppRestart] reinit storage/UI warning: $e');
        }

        // 5. Clear stored session so startup terminates at the Login screen
        try {
          await AuthService.instance.logout();
        } catch (e) {
          debugPrint('[AppRestart] logout warning: $e');
        }
      } catch (err, stack) {
        debugPrint('[AppRestart] Unexpected error during restart lifecycle: $err\n$stack');
      }
    }

    // 6. Ensure smooth minimum duration so loading screen is visible and non-jarring
    final elapsed = DateTime.now().difference(startTime);
    if (elapsed < widget.minDisplayDuration) {
      await Future.delayed(widget.minDisplayDuration - elapsed);
    }

    if (!mounted) return;

    if (widget.onComplete != null) {
      widget.onComplete!();
      return;
    }

    // 7. Complete restart: Trigger full widget tree rebuild and navigate to LoginScreen
    RestartWidget.restartApp(context, nextRoute: '/login');
    if (mounted) {
      // In case the widget tree is awaiting the next frame or not wrapped in RestartWidget,
      // explicitly navigate to LoginScreen so it is impossible to stay stuck on this screen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          try {
            Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
          } catch (_) {
            try {
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
            } catch (_) {}
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Application Logo
              Container(
                key: const ValueKey('restart_app_logo'),
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(16),
                child: Image.asset(
                  'assets/images/IQ.png',
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 32),

              // Loader below the logo
              const SizedBox(
                key: ValueKey('restart_app_loader'),
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                  strokeWidth: 3.2,
                  valueColor: AlwaysStoppedAnimation<Color>(AppConstants.posGreenDark),
                ),
              ),
              const SizedBox(height: 20),

              // Status indicator text below loader
              Text(
                _statusMessage,
                key: const ValueKey('restart_app_status'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4B5563),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
