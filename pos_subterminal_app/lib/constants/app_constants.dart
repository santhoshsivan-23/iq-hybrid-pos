import 'package:flutter/material.dart';

/// Constants for the Mobile POS.
///
/// Deliberately mirrors the tablet app's palette and preference keys so the two
/// look like one product, but the apps stay separate packages — the mobile
/// build has no printing stack and no admin screens to carry.
class AppConstants {
  AppConstants._();

  // ── API ──────────────────────────────────────────
  /// Point this at the machine running pos_backend.
  ///
  /// `localhost` only works for an emulator sharing the host's loopback. On a
  /// real handset over wifi this must be the server's LAN address, e.g.
  /// `http://192.168.1.20:5000` — a phone's localhost is the phone itself.
  // static const String baseUrl = 'http://localhost:5000';
  static const String baseUrl = 'https://unissued-facecloth-stole.ngrok-free.dev';

  static const String loginEndpoint = '/api/auth/login';
  static const String terminalsEndpoint = '/api/terminals';
  static const String syncSettingsEndpoint = '/api/settings/sync';

  static const String currencySymbol = '₹';

  static const Map<String, String> apiHeaders = {
    'ngrok-skip-browser-warning': 'true',
  };

  static const Map<String, String> jsonHeaders = {
    'Content-Type': 'application/json',
    'ngrok-skip-browser-warning': 'true',
  };

  // ── SharedPreferences Keys ───────────────────────
  static const String prefToken = 'auth_token';
  static const String prefUser = 'auth_user';
  static const String prefTerminal = 'selected_terminal';

  // ── Palette (matches the tablet POS light theme) ──
  static const Color green = Color(0xFF3DB83A);
  static const Color greenDark = Color(0xFF2A8328);
  static const Color greenLight = Color(0xFFEFF9EF);
  static const Color greenBorder = Color(0xFFBEF2BC);
  static const Color background = Color(0xFFF5F7FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFF0F0F0);
  static const Color borderMedium = Color(0xFFE0E0E0);
  static const Color textDark = Color(0xFF1C1C1E);
  static const Color textMedium = Color(0xFF6B7280);
  static const Color textLight = Color(0xFF9CA3AF);
  static const Color red = Color(0xFFEF4444);
  static const Color redLight = Color(0xFFFFF1F1);
  static const Color orange = Color(0xFFF59E0B);
  static const Color indigo = Color(0xFF6366F1);

  /// Modifier products and their chosen extras, matching the tablet POS.
  static const Color violet = Color(0xFF8B5CF6);
  static const Color violetLight = Color(0xFFF3E8FF);

  /// Combo products and the items bundled inside them.
  static const Color amber = Color(0xFFD97706);
  static const Color amberLight = Color(0xFFFEF3C7);

  // Aliases matching POS Front-End naming for shared widgets/utilities.
  static const Color posGreen = green;
  static const Color posGreenDark = greenDark;
  static const Color posGreenLight = greenLight;
  static const Color posGreenBorder = greenBorder;
  static const Color posBackground = background;
  static const Color posSurface = surface;
  static const Color posBorder = border;
  static const Color posBorderMedium = borderMedium;
  static const Color posTextDark = textDark;
  static const Color posTextMedium = textMedium;
  static const Color posTextLight = textLight;
  static const Color posRed = red;
  static const Color posRedLight = redLight;
  static const Color posOrange = orange;

  // ── Helpers ──────────────────────────────────────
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

  /// Resolves an image path or URL into a reachable network URL using [baseUrl].
  /// Matches POS Front-End's AppConstants.resolveImageUrl behavior cleanly.
  static String? resolveImageUrl(String? url) {
    if (url == null) return null;
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    final uploadsIdx = trimmed.indexOf('/uploads/');
    if (uploadsIdx != -1) {
      final uploadPath = trimmed.substring(uploadsIdx);
      final cleanBase = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      return '$cleanBase$uploadPath';
    }

    if (trimmed.startsWith('uploads/')) {
      final cleanBase = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      return '$cleanBase/$trimmed';
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final cleanPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$cleanBase$cleanPath';
  }

  /// Money, formatted the way the receipts and the tablet POS do.
  static String money(num? amount) =>
      '₹${(amount ?? 0).toDouble().toStringAsFixed(2)}';
}
