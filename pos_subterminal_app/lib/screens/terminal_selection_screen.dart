import 'dart:async';
import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../state/floor_plan_state.dart';
import '../state/product_catalog.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/pos_service.dart';
import '../services/session.dart';

/// Sub terminal picker, shown after sign-in.
///
/// Only Sub terminals are listed. The Primary terminal owns receipt and kitchen
/// printing, which this app cannot do — letting a handset claim that role would
/// mean tickets silently never printed.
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
    final result = await PosService.instance.fetchSubTerminals();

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

    final cashStatus =
        await PosService.instance.checkCashRegisterStatus(terminalId: terminal.id);
    if (!mounted) return;

    if (cashStatus['requestSucceeded'] != true) {
      setState(() {
        _isSelecting = false;
        _pendingId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cashStatus['message']?.toString() ??
                'Unable to verify Cash Register status. Check your connection.',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: AppConstants.red,
        ),
      );
      return;
    }

    if (cashStatus['isOpen'] != true) {
      await PosService.instance.clearTerminal();
      if (!mounted) return;
      setState(() {
        _isSelecting = false;
        _pendingId = null;
      });
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, color: Color(0xFFD97706)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Cash Register Closed',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
              ],
            ),
            content: Text(
              'Cash Register is not opened for today. Please open the Cash Register from the Primary Terminal before proceeding.',
              style: GoogleFonts.inter(fontSize: 13.5, height: 1.45),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text('Understood', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      );
      return;
    }

    await PosService.instance.selectTerminal(terminal);
    unawaited(SettingsService.instance.syncSettings());
    unawaited(FloorPlanState.instance.syncTableStatusesOnLaunch());
    unawaited(ProductCatalog.instance.syncPendingUpdates());
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/home');
  }

  Future<void> _logout() async {
    await signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: AppConstants.green,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(Icons.tablet_mac_rounded,
                        color: Colors.white, size: 29),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Select Terminal',
                    style: GoogleFonts.inter(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: AppConstants.textDark,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Choose the sub terminal you are working from',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: AppConstants.textMedium,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody()),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: AppConstants.green));
    }

    if (_error != null) {
      return _buildMessage(
        icon: Icons.wifi_off_rounded,
        color: AppConstants.red,
        title: 'Could not load terminals',
        message: _error!,
      );
    }

    if (_terminals.isEmpty) {
      return _buildMessage(
        icon: Icons.tablet_rounded,
        color: AppConstants.orange,
        title: 'No sub terminals',
        message:
            'This business has no active Sub terminals. An administrator can add '
            'one in the Terminal Management portal, then reload.',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      color: AppConstants.green,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        itemCount: _terminals.length,
        separatorBuilder: (_, _) => const SizedBox(height: 11),
        itemBuilder: (_, index) => _buildCard(_terminals[index]),
      ),
    );
  }

  Widget _buildCard(TerminalModel terminal) {
    final isPending = _isSelecting && _pendingId == terminal.id;

    return InkWell(
      // Guarded so a double tap cannot push /home twice.
      onTap: _isSelecting ? null : () => _select(terminal),
      borderRadius: BorderRadius.circular(15),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppConstants.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: isPending ? AppConstants.green : const Color(0xFFE5E7EB),
            width: isPending ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppConstants.indigo.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.tablet_mac_rounded,
                  color: AppConstants.indigo, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    terminal.terminalName,
                    style: GoogleFonts.inter(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textDark,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppConstants.indigo.withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Sub',
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.indigo,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          terminal.terminalCode,
                          style: GoogleFonts.robotoMono(
                            fontSize: 11.5,
                            color: AppConstants.textLight,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (isPending)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppConstants.green),
              )
            else
              const Icon(Icons.arrow_forward_ios_rounded,
                  size: 15, color: AppConstants.textLight),
          ],
        ),
      ),
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required Color color,
    required String title,
    required String message,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: color),
            const SizedBox(height: 14),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppConstants.textDark,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppConstants.textMedium,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Reload'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppConstants.green,
                side: const BorderSide(color: AppConstants.green),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter() {
    // Otherwise a waiter who signed in as the wrong person is stuck here.
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              _user == null ? 'Signed in' : 'Signed in as ${_user!.username}',
              style: GoogleFonts.inter(
                  fontSize: 13, color: AppConstants.textMedium),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: _logout,
            child: Text(
              'Sign out',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppConstants.green,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
