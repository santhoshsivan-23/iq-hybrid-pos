import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/pos_service.dart';
import '../services/session.dart';
import '../state/menu_layout_preference.dart';
import '../widgets/refresh_products_button.dart';

/// Who is signed in, which terminal this is, and the way out.
///
/// Intentionally thin. Profile editing, printing and terminal management all
/// live on the main POS and the portal — a waiter's handset does not need them.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  UserModel? _user;

  @override
  void initState() {
    super.initState();
    MenuLayoutPreference.instance.ensureLoaded();
    _load();
  }

  Future<void> _load() async {
    final user = await AuthService.instance.getStoredUser();
    if (!mounted) return;
    setState(() => _user = user);
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppConstants.surface,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Sign out?',
            style: GoogleFonts.inter(
                fontWeight: FontWeight.w700, color: AppConstants.textDark)),
        content: Text(
          'This clears your session and the selected terminal. You will pick '
          'a terminal again next time you sign in.',
          style: GoogleFonts.inter(
              fontSize: 13.5, color: AppConstants.textMedium, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel',
                style: GoogleFonts.inter(color: AppConstants.textMedium)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Sign Out',
                style: GoogleFonts.inter(
                    color: AppConstants.red, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final terminal = PosService.instance.terminal;

    return Scaffold(
      backgroundColor: AppConstants.background,
      appBar: AppBar(
        title: Text('Account',
            style:
                GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800)),
        actions: const [RefreshProductsButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _buildProfileCard(),
          const SizedBox(height: 14),
          _buildProductSyncCard(),
          const SizedBox(height: 14),
          _buildMenuLayoutCard(),
          const SizedBox(height: 14),
          if (terminal != null) _buildTerminalCard(terminal),
          const SizedBox(height: 14),
          _buildLogoutButton(),
        ],
      ),
    );
  }

  Widget _buildProfileCard() {
    final name = _user?.username ?? 'Signed in';
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppConstants.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: AppConstants.green,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Text(
                initial,
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.textDark),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                if ((_user?.email ?? '').isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(_user!.email,
                      style: GoogleFonts.inter(
                          fontSize: 13, color: AppConstants.textMedium),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
                if ((_user?.businessId ?? '').isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('Business ${_user!.businessId}',
                      style: GoogleFonts.inter(
                          fontSize: 11.5, color: AppConstants.textLight)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductSyncCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppConstants.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppConstants.green.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.restaurant_menu_rounded,
              color: AppConstants.green,
              size: 20,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Product Catalogue',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'Sync products & categories with main POS',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.textMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const RefreshProductsButton(),
        ],
      ),
    );
  }

  Widget _buildMenuLayoutCard() {
    return ListenableBuilder(
      listenable: MenuLayoutPreference.instance,
      builder: (context, _) {
        final mode = MenuLayoutPreference.instance.mode;
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppConstants.surface,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppConstants.green.withValues(alpha: 0.11),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      mode == MenuLayoutMode.grid
                          ? Icons.grid_view_rounded
                          : Icons.view_list_rounded,
                      color: AppConstants.green,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Menu Layout',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.textDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Choose Grid View (3 columns) or List View',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.textMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _buildLayoutOption(
                      key: const Key('account_layout_grid_btn'),
                      label: 'Grid View',
                      icon: Icons.grid_view_rounded,
                      selected: mode == MenuLayoutMode.grid,
                      onTap: () => MenuLayoutPreference.instance
                          .setMode(MenuLayoutMode.grid),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildLayoutOption(
                      key: const Key('account_layout_list_btn'),
                      label: 'List View',
                      icon: Icons.view_list_rounded,
                      selected: mode == MenuLayoutMode.list,
                      onTap: () => MenuLayoutPreference.instance
                          .setMode(MenuLayoutMode.list),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLayoutOption({
    required Key key,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? AppConstants.greenLight : AppConstants.background,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? AppConstants.green : const Color(0xFFE5E7EB),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? AppConstants.greenDark : AppConstants.textMedium,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color:
                      selected ? AppConstants.greenDark : AppConstants.textDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTerminalCard(TerminalModel terminal) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppConstants.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppConstants.indigo.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.tablet_mac_rounded,
                color: AppConstants.indigo, size: 20),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Terminal',
                    style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textLight,
                        letterSpacing: 0.3)),
                const SizedBox(height: 2),
                Text(terminal.terminalName,
                    style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.textDark),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('${terminal.terminalCode} · Sub terminal',
                    style: GoogleFonts.inter(
                        fontSize: 12, color: AppConstants.textMedium)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogoutButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: _confirmLogout,
        icon: const Icon(Icons.logout_rounded, size: 19),
        label: Text('Logout',
            style:
                GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppConstants.red,
          backgroundColor: AppConstants.redLight,
          side: BorderSide(color: AppConstants.red.withValues(alpha: 0.3)),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
