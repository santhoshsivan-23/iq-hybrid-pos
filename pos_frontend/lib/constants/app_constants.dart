import 'package:flutter/material.dart';

/// Centralized constants for the POS Flutter app.
class AppConstants {
  AppConstants._();

  // ── API (offline mode — baseUrl not used for data; kept for legacy stub) ──
  /// Not used in offline mode. Retained so any remaining compile-time
  /// references (e.g. product_lookup_service, table_qr_pdf_service) do not
  /// break. No HTTP requests are made to this address at runtime.
  static const String baseUrl = 'http://localhost:5000';
  static const String registerEndpoint = '/api/auth/register';
  static const String loginEndpoint = '/api/auth/login';

  /// Not used in offline mode.
  static const String renewLicenseEndpoint = '/api/auth/renew-license';

  /// Not used in offline mode.
  static const String registrationEndpoint = '/api/auth/registration';
  static const String accountEndpoint = '/api/account';
  static const String changePasswordEndpoint = '/api/account/password';

  /// Standard JSON content-type header (ngrok bypass headers removed).
  static const Map<String, String> apiHeaders = {};

  /// [apiHeaders] plus a JSON content type.
  static const Map<String, String> jsonHeaders = {
    'Content-Type': 'application/json',
  };

  static const String terminalsEndpoint = '/api/terminals';

  // ── SharedPreferences Keys ───────────────────────
  static const String prefToken = 'auth_token';
  static const String prefUser = 'auth_user';

  /// The terminal this device is acting as. Stored per device, not per user:
  /// the same login on the counter till and on a tablet is two terminals.
  static const String prefTerminal = 'selected_terminal';

  // ── Color Palette ────────────────────────────────
  static const Color backgroundDark = Color(0xFF0D1B2A);
  static const Color surfaceDark = Color(0xFF1A2B3C);
  static const Color cardDark = Color(0xFF1E3448);
  static const Color primary = Color(0xFF6366F1);      // Indigo
  static const Color primaryLight = Color(0xFF818CF8);
  static const Color accent = Color(0xFF14B8A6);       // Teal
  static const Color accentLight = Color(0xFF2DD4BF);
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textHint = Color(0xFF64748B);
  static const Color error = Color(0xFFEF4444);
  static const Color success = Color(0xFF22C55E);
  static const Color borderColor = Color(0xFF2D4A6B);
  static const Color inputFill = Color(0xFF162032);

  // ── Gradients ────────────────────────────────────
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
  );

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF14B8A6), Color(0xFF06B6D4)],
  );

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0D1B2A), Color(0xFF0A1628)],
  );

  // ── POS Light Theme ──────────────────────────
  static const Color posGreen = Color(0xFF3DB83A);
  static const Color posGreenDark = Color(0xFF2A8328);
  static const Color posGreenLight = Color(0xFFEFF9EF);
  static const Color posGreenBorder = Color(0xFFBEF2BC);
  static const Color posBackground = Color(0xFFF5F7FA);
  static const Color posSurface = Color(0xFFFFFFFF);
  static const Color posBorder = Color(0xFFF0F0F0);
  static const Color posBorderMedium = Color(0xFFE0E0E0);
  static const Color posTextDark = Color(0xFF1C1C1E);
  static const Color posTextMedium = Color(0xFF6B7280);
  static const Color posTextLight = Color(0xFF9CA3AF);
  static const Color posRed = Color(0xFFEF4444);
  static const Color posRedLight = Color(0xFFFFF1F1);
  static const Color posOrange = Color(0xFFF59E0B);

  // ── Currency ─────────────────────────────────────
  static const String currencySymbol = '₹';

  // ── Helper Utilities ─────────────────────────────
  static double parseDouble(dynamic val, [double defaultValue = 0.0]) {
    if (val == null) return defaultValue;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? defaultValue;
  }

  static int parseInt(dynamic val, [int defaultValue = 0]) {
    if (val == null) return defaultValue;
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse(val.toString()) ?? defaultValue;
  }

  /// Resolves an image path into a displayable URI.
  ///
  /// In offline mode all images are saved locally by [UploadService] as absolute
  /// file-system paths. This method returns them unchanged. Legacy `/uploads/` or
  /// `uploads/` prefixed paths are kept as-is (they will not render, but they will
  /// not crash). Absolute http/https URLs (e.g. external CDN images) are also
  /// returned unchanged.
  static String? resolveImageUrl(String? url) {
    if (url == null) return null;
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    // Absolute local file path (saved by UploadService)
    if (trimmed.startsWith('/') || trimmed.contains(':\\') || trimmed.contains(':/')) {
      return trimmed;
    }

    // Absolute HTTP/HTTPS URL (e.g. externally hosted image)
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    // Legacy /uploads/ or uploads/ relative paths — return as-is
    return trimmed;
  }
}
