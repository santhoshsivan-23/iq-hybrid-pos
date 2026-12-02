import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../utils/api_error_helper.dart';

/// Displays a consistent, user-friendly modal popup for connectivity and API
/// errors across Settings, Category Management, and Product Inventory screens.
Future<void> showApiErrorDialog(
  BuildContext context, {
  required ApiErrorKind kind,
  String? title,
  String? message,
}) {
  if (!context.mounted) return Future.value();

  final isOffline = kind == ApiErrorKind.offline;
  final resolvedTitle = title ??
      (isOffline
          ? ApiErrorHelper.internetUnavailableTitle
          : ApiErrorHelper.somethingWentWrongTitle);
  final resolvedMessage = message ??
      (isOffline
          ? ApiErrorHelper.internetUnavailableMessage
          : ApiErrorHelper.somethingWentWrongMessage);

  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ApiErrorDialog(
      isOffline: isOffline,
      title: resolvedTitle,
      message: resolvedMessage,
    ),
  );
}

/// Classifies [result] using [ApiErrorHelper] and displays the appropriate
/// user-friendly error popup without exposing raw `ClientException` or
/// technical API error details.
Future<void> showApiErrorPopupFromResult(
  BuildContext context,
  Map<String, dynamic> result,
) {
  final kind = ApiErrorHelper.classifyResult(result);
  return showApiErrorDialog(context, kind: kind);
}

class _ApiErrorDialog extends StatelessWidget {
  final bool isOffline;
  final String title;
  final String message;

  const _ApiErrorDialog({
    required this.isOffline,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final accentColor =
        isOffline ? const Color(0xFFD97706) : AppConstants.posRed;
    final badgeBg =
        isOffline ? const Color(0xFFFEF3C7) : const Color(0xFFFEE2E2);
    final badgeBorder =
        isOffline ? const Color(0xFFFDE68A) : const Color(0xFFFECACA);
    final icon =
        isOffline ? Icons.wifi_off_rounded : Icons.error_outline_rounded;

    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      title: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: badgeBorder),
            ),
            child: Icon(icon, color: accentColor, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 16.5,
                color: AppConstants.posTextDark,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppConstants.posBorder),
          ),
          child: Text(
            message,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: AppConstants.posTextMedium,
              height: 1.45,
            ),
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.posGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'OK',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
