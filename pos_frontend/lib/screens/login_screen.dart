import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/business_module_service.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/license_expired_dialog.dart';
import '../widgets/primary_button.dart';
import 'registration_pending_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  bool _isLicenseExpired = false;
  String? _expirationDate;
  UserModel? _storedUser;

  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOut));
    _animController.forward();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLicenseState();
    });
  }

  Future<void> _checkLicenseState() async {
    final user = await AuthService.instance.getStoredUser();
    final expDate = user?.expirationDate;
    final expired = AuthService.instance.isLicenseExpired(expDate);

    if (expired && mounted) {
      setState(() {
        _isLicenseExpired = true;
        _expirationDate = expDate;
        _storedUser = user;
      });
      await _showLicenseExpiredDialog();
    }
  }

  Future<void> _showLicenseExpiredDialog() async {
    if (!mounted) return;
    await LicenseExpiredDialog.show(
      context,
      response: {
        'expiration_date': _expirationDate,
        'business_name': _storedUser?.companyName,
        'customer_id': _storedUser?.customerId,
        'can_renew': _storedUser?.isAdmin == true,
        'renewal_token': null,
        'renewal_status': 'None',
      },
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_isLicenseExpired) {
      await _showLicenseExpiredDialog();
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await AuthService.instance.login(
      emailOrUsername: _identifierCtrl.text.trim(),
      password: _passwordCtrl.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (result['success'] == true) {
      final userMap = result['user'] as Map<String, dynamic>?;
      final bizId = userMap?['business_id']?.toString() ?? '';
      if (bizId.isNotEmpty) {
        await BusinessModuleService.instance.initializeForSession(bizId);
      }
      if (!mounted) return;
      // Terminal selection, not the dashboard: the device has to say which
      // station it is before it can print or place an attributable order.
      Navigator.of(context).pushReplacementNamed('/terminal');
      return;
    }

    // A refusal can mean four different things, and only one of them is worth
    // showing as a red line under the password box.
    switch (result['code']) {
      // The license lapsed. Nobody gets in; only the Admin is offered the
      // renewal button, and the server decides which of them this is.
      case 'LICENSE_EXPIRED':
        await LicenseExpiredDialog.show(context, response: result);
        return;

      // Registered but not yet decided on — there is no account to sign in to,
      // so send them to the screen that tracks the decision.
      case 'REGISTRATION_PENDING':
      case 'REGISTRATION_REJECTED':
        final customerId = result['customer_id']?.toString();
        if (customerId != null && customerId.isNotEmpty) {
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => RegistrationPendingScreen(
                customerId: customerId,
                initialStatus: result['code'] == 'REGISTRATION_REJECTED'
                    ? 'Rejected'
                    : 'Pending',
              ),
            ),
          );
          return;
        }
        setState(() => _errorMessage = result['message'] as String?);
        return;

      default:
        setState(() => _errorMessage = result['message'] as String?);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.posBackground,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: FadeTransition(
              opacity: _fadeAnim,
              child: SlideTransition(
                position: _slideAnim,
                child: ConstrainedBox(
                  // Keeps the form a comfortable reading width on a desktop
                  // display while still filling a phone screen.
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildHeader(),
                      const SizedBox(height: 32),
                      _buildCard(),
                      const SizedBox(height: 24),
                      _buildRegisterLink(),
                    ],
                  ),
                ),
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
          'Welcome Back',
          style: GoogleFonts.inter(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: AppConstants.posTextDark,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Sign in to your POS account',
          style: GoogleFonts.inter(
            fontSize: 14.5,
            color: AppConstants.posTextMedium,
          ),
        ),
      ],
    );
  }

  Widget _buildCard() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppConstants.posSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isLicenseExpired) ...[
              _buildLicenseExpiredCardBanner(),
              const SizedBox(height: 20),
            ],
            if (_errorMessage != null) ...[
              _buildErrorBanner(_errorMessage!),
              const SizedBox(height: 20),
            ],
            CustomTextField(
              label: 'Email or Username',
              hint: 'Enter your email or username',
              controller: _identifierCtrl,
              keyboardType: TextInputType.emailAddress,
              prefixIcon: Icons.person_outline_rounded,
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return 'Email or username is required';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            CustomTextField(
              label: 'Password',
              hint: 'Enter your password',
              controller: _passwordCtrl,
              isPassword: true,
              prefixIcon: Icons.lock_outline_rounded,
              validator: (v) {
                if (v == null || v.isEmpty) return 'Password is required';
                return null;
              },
            ),
            const SizedBox(height: 28),
            PrimaryButton(
              text: _isLicenseExpired ? 'License Expired' : 'Sign In',
              icon: _isLicenseExpired ? Icons.lock_clock_rounded : Icons.login_rounded,
              isLoading: _isLoading,
              onPressed: _isLicenseExpired ? _showLicenseExpiredDialog : _handleLogin,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLicenseExpiredCardBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: Color(0xFFDC2626), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'License Expired',
                  style: GoogleFonts.inter(
                    color: const Color(0xFF991B1B),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Your POS license expired on ${_expirationDate ?? 'N/A'}. '
                  'Login is prevented until the license is renewed by an administrator.',
                  style: GoogleFonts.inter(
                    color: const Color(0xFFB91C1C),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppConstants.posRedLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppConstants.posRed.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded,
              color: AppConstants.posRed, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                color: AppConstants.posRed,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterLink() {
    // Wraps rather than a Row: on a narrow screen the prompt and the link move
    // onto two lines instead of overflowing.
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          "Don't have an account? ",
          style: GoogleFonts.inter(
            color: AppConstants.posTextMedium,
            fontSize: 14,
          ),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => Navigator.of(context).pushNamed('/register'),
            child: Text(
              'Create Account',
              style: GoogleFonts.inter(
                color: AppConstants.posGreen,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
