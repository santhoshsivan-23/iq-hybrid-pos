import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/terminal_model.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/session.dart';
import '../services/kitchen_auto_print.dart';
import '../services/notification_center.dart';
import '../services/receipt_auto_print.dart';
import '../services/socket_service.dart';
import '../services/terminal_service.dart';
import '../services/cash_float_service.dart';
import '../widgets/cash_float/open_shift_dialog.dart';
import '../widgets/cash_float/register_closed_dialog.dart';
import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';

/// Sits between sign-in and the POS: the cashier says which station this
/// device is before any order can be rung up.
///
/// The choice is not cosmetic. Picking the Primary terminal enables live order
/// auto-printing for orders coming from external devices (pos_subterminal_app and
/// Smart Ordering); picking a Sub terminal allows direct printing of local orders
/// while preventing external auto-printing duplicates. That is why there is no "skip"
/// — an unidentified device would be able to place orders that no report could
/// attribute.
class TerminalSelectionScreen extends StatefulWidget {
  const TerminalSelectionScreen({super.key});

  @override
  State<TerminalSelectionScreen> createState() =>
      _TerminalSelectionScreenState();
}

class _TerminalSelectionScreenState extends State<TerminalSelectionScreen> {
  List<TerminalModel> _terminals = [];
  UserModel? _user;
  bool _isLoading = true;
  bool _isSelecting = false;
  String? _error;
  int? _pendingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final user = await AuthService.instance.getStoredUser();
    final result = await TerminalService.instance.fetchTerminals();

    if (!mounted) return;
    setState(() {
      _user = user;
      _isLoading = false;
      if (result['success'] == true) {
        _terminals = (result['terminals'] as List).cast<TerminalModel>();
      } else {
        _error = result['message'] as String?;
      }
    });
  }

  Future<void> _select(TerminalModel terminal) async {
    setState(() {
      _isSelecting = true;
      _pendingId = terminal.id;
    });

    // Check Cash Register status BEFORE finalizing terminal session / sockets.
    // Primary Terminal requires an active (or newly opened) Cash Register before
    // allowing access to /main.
    final cashStatus = await CashFloatService.instance.checkStatus(terminalId: terminal.id);
    if (!mounted) return;

    if (!cashStatus.requestSucceeded) {
      setState(() {
        _isSelecting = false;
        _pendingId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cashStatus.errorMessage ?? 'Unable to verify Cash Register status. Please check your connection.',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: AppConstants.posRed,
        ),
      );
      return;
    }

    if (terminal.isSub && !cashStatus.isOpen) {
      await TerminalService.instance.clearTerminal();
      if (!mounted) return;
      setState(() {
        _isSelecting = false;
        _pendingId = null;
      });
      await RegisterClosedDialog.show(context);
      return;
    }

    await TerminalService.instance.selectTerminal(terminal);
    if (!mounted) return;

    if (terminal.isPrimary && !cashStatus.isOpen) {
      setState(() {
        _isSelecting = false;
        _pendingId = null;
      });
      final opened = await OpenShiftDialog.show(context, barrierDismissible: false);
      if (opened != true || !CashFloatService.instance.isOpen.value) {
        // User canceled or failed to open the Cash Register: roll back terminal
        // selection and block login into the POS app.
        await TerminalService.instance.clearTerminal();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cash Register must be opened before logging into the POS.',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
            backgroundColor: AppConstants.posOrange,
          ),
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _isSelecting = true;
        _pendingId = terminal.id;
      });
    }

    // Connect now rather than on the dashboard, so a Primary terminal is
    // already in the business room before the first order can arrive.
    await SocketService.instance.connect();
    KitchenAutoPrint.instance.start();
    // Companion service: silently prints customer receipts for Sub-terminal
    // orders on the Primary Terminal. Checks PrintGate.allowed internally.
    ReceiptAutoPrint.instance.start();
    unawaited(NotificationCenter.instance.start());

    // Pre-load the floor plan from SQLite and synchronize latest table statuses
    // once for this session so Dine-In reflects live table states immediately.
    unawaited(FloorPlanState.instance.syncTableStatusesOnLaunch());

    // When connecting to the POS terminal, check product_sync_tracking for pending updates
    unawaited(ProductCatalog.instance.syncPendingUpdates());

    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/main');
  }

  Future<void> _logout() async {
    await signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(),
                  const SizedBox(height: 32),
                  _buildBody(),
                  const SizedBox(height: 24),
                  _buildFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            color: AppConstants.posGreenLight,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppConstants.posGreen, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: AppConstants.posGreen.withValues(alpha: 0.15),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.8,
              heightFactor: 0.8,
              child: Image.asset(
                'assets/images/IQ.png',
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Select Your Terminal',
          style: GoogleFonts.inter(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: AppConstants.posTextDark,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Choose the station this device is running as',
          style: GoogleFonts.inter(
            fontSize: 14.5,
            color: AppConstants.posTextMedium,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 60),
        child: CircularProgressIndicator(color: AppConstants.posGreen),
      );
    }

    if (_error != null) {
      return _buildMessageCard(
        icon: Icons.wifi_off_rounded,
        color: AppConstants.posRed,
        title: 'Could not load terminals',
        message: _error!,
        actionLabel: 'Try Again',
        onAction: _load,
      );
    }

    if (_terminals.isEmpty) {
      return _buildMessageCard(
        icon: Icons.desktop_access_disabled_rounded,
        color: AppConstants.posOrange,
        title: 'No active terminals',
        message:
            'No terminals have been set up for this business yet. An administrator '
            'can add them in the Terminal Management portal, then reload this page.',
        actionLabel: 'Reload',
        onAction: _load,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // One card per row on a phone-width window, two side by side once
        // there is room — the cards stay legible instead of stretching.
        final columns = constraints.maxWidth < 560 ? 1 : 2;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          alignment: WrapAlignment.center,
          children: _terminals.map((terminal) {
            final width = columns == 1
                ? constraints.maxWidth
                : (constraints.maxWidth - 16) / 2;
            return SizedBox(
              width: width,
              child: _buildTerminalCard(terminal),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildTerminalCard(TerminalModel terminal) {
    final isPrimary = terminal.isPrimary;
    final accent = isPrimary ? AppConstants.posGreen : const Color(0xFF6366F1);
    final isPending = _isSelecting && _pendingId == terminal.id;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        // Guarded rather than hidden: a second tap while the first is still
        // saving would push two routes onto the navigator.
        onTap: _isSelecting ? null : () => _select(terminal),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppConstants.posSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isPending ? accent : const Color(0xFFE5E7EB),
              width: isPending ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isPrimary
                      ? Icons.point_of_sale_rounded
                      : Icons.tablet_mac_rounded,
                  color: accent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      terminal.terminalName,
                      style: GoogleFonts.inter(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _buildTypeChip(terminal.terminalType, accent),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            terminal.terminalCode,
                            style: GoogleFonts.robotoMono(
                              fontSize: 12,
                              color: AppConstants.posTextLight,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isPrimary
                          ? 'Printing, kitchen tickets and live order alerts'
                          : 'Order entry station with direct receipt and kitchen printing',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppConstants.posTextMedium,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isPending)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: AppConstants.posGreen),
                )
              else
                Icon(Icons.arrow_forward_ios_rounded,
                    size: 16, color: AppConstants.posTextLight),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeChip(String type, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        type == TerminalModel.typePrimary ? 'Primary' : 'Sub',
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );
  }

  Widget _buildMessageCard({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppConstants.posSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: color),
          const SizedBox(height: 14),
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppConstants.posTextDark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: AppConstants.posTextMedium,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(actionLabel),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              foregroundColor: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    // Without this the screen is a dead end for anyone who signed in as the
    // wrong user — there is nothing else to navigate to from here.
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          _user == null ? 'Signed in' : 'Signed in as ${_user!.username} · ',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: AppConstants.posTextMedium,
          ),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: _logout,
            child: Text(
              'Sign out',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppConstants.posGreen,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
