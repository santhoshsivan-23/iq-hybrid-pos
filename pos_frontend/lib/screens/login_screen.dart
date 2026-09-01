import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/auth_service.dart';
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
  String? _loadingStatus;
  String? _errorMessage;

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
  }

  @override
  void dispose() {
    _animController.dispose();
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _loadingStatus = 'Authenticating...';
      _errorMessage = null;
    });

    final result = await AuthService.instance.login(
      emailOrUsername: _identifierCtrl.text.trim(),
      password: _passwordCtrl.text,
      onProgress: (status) {
        if (mounted) {
          setState(() => _loadingStatus = status);
        }
      },
    );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _loadingStatus = null;
    });

    if (result['success'] == true) {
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
              text: 'Sign In',
              icon: Icons.login_rounded,
              isLoading: _isLoading,
              onPressed: _handleLogin,
            ),
            if (_isLoading && _loadingStatus != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppConstants.posGreen.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppConstants.posGreen,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _loadingStatus!,
                        style: GoogleFonts.inter(
                          color: AppConstants.posGreenDark,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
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
