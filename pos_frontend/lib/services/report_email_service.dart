import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

class ReportEmailResult {
  final bool success;
  final String message;

  const ReportEmailResult({
    required this.success,
    required this.message,
  });

  const ReportEmailResult.success(this.message) : success = true;
  const ReportEmailResult.failure(this.message) : success = false;
}

/// Service for configuring report recipient email and sending PDF reports via backend Gmail API.
class ReportEmailService {
  ReportEmailService._();
  static final ReportEmailService instance = ReportEmailService._();

  /// Retrieve the saved destination report recipient email address.
  Future<String?> getRecipientEmail() async {
    final prefs = await SharedPreferences.getInstance();
    final email = prefs.getString(AppConstants.prefReportRecipientEmail);
    return (email != null && email.trim().isNotEmpty) ? email.trim() : null;
  }

  /// Store the report recipient email address locally in SharedPreferences.
  Future<bool> saveRecipientEmail(String email) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(AppConstants.prefReportRecipientEmail, email.trim());
  }

  /// Send a generated PDF report or order receipt to the configured recipient email via Cloud Functions / Firestore mail queue or backend API.
  Future<ReportEmailResult> sendReportPdf({
    required File pdfFile,
    String? recipientEmail,
    String? businessId,
    String? subject,
    String? message,
    String? jobId,
    http.Client? httpClient,
  }) async {
    if (!pdfFile.existsSync()) {
      return const ReportEmailResult.failure('The selected report file does not exist on disk.');
    }

    // 1. Resolve recipient email
    final resolvedEmail = (recipientEmail != null && recipientEmail.trim().isNotEmpty)
        ? recipientEmail.trim()
        : await getRecipientEmail();

    if (resolvedEmail == null || resolvedEmail.isEmpty) {
      return const ReportEmailResult.failure(
        'Please configure a Report Recipient Email in Settings before sending.',
      );
    }

    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    if (!emailRegex.hasMatch(resolvedEmail)) {
      return const ReportEmailResult.failure('Invalid recipient email format.');
    }

    // 2. Resolve business ID and auth session
    String resolvedBizId = businessId?.trim() ?? '';
    String? authToken;

    try {
      final user = await AuthService.instance.getStoredUser();
      if (resolvedBizId.isEmpty && user != null && user.businessId.isNotEmpty) {
        resolvedBizId = user.businessId.trim();
      }
      authToken = await AuthService.instance.getToken();
    } catch (_) {}

    if (resolvedBizId.isEmpty) {
      resolvedBizId = '100'; // Fallback default
    }

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final bytes = await pdfFile.readAsBytes();
        final filename = path.basename(pdfFile.path);

        // Queue in Cloud Firestore mail collection for background Cloud Function processing
        await PosFirebaseService.instance.firestore.collection('mail').add({
          'to': [resolvedEmail],
          'message': {
            'subject': subject ?? 'POS Analytics & Sales Report',
            'text': message ?? 'Attached is your generated POS analytics report.',
            'attachments': [
              {
                'filename': filename,
                'content': base64Encode(bytes),
                'encoding': 'base64',
                'contentType': 'application/pdf',
              }
            ],
          },
          'businessId': resolvedBizId,
          'jobId': jobId,
          'createdAt': FieldValue.serverTimestamp(),
        });

        // If jobId is provided, update status in businesses/{businessId}/report_jobs/{jobId}
        if (jobId != null && jobId.isNotEmpty) {
          try {
            await PosFirebaseService.instance.firestore
                .collection('businesses')
                .doc(resolvedBizId)
                .collection('report_jobs')
                .doc(jobId)
                .update({
              'email_status': 'DELIVERED',
              'email_recipient': resolvedEmail,
              'email_sent_at': FieldValue.serverTimestamp(),
              'updated_at': FieldValue.serverTimestamp(),
            });
          } catch (_) {}
        }

        // Record audit log entry in businesses/{businessId}/email_logs
        try {
          await PosFirebaseService.instance.firestore
              .collection('businesses')
              .doc(resolvedBizId)
              .collection('email_logs')
              .add({
            'recipient': resolvedEmail,
            'subject': subject ?? 'POS Analytics & Sales Report',
            'filename': filename,
            'file_size': bytes.length,
            'job_id': jobId,
            'status': 'DELIVERED',
            'created_at': FieldValue.serverTimestamp(),
          });
        } catch (_) {}

        return ReportEmailResult.success('Report successfully delivered to $resolvedEmail.');
      } catch (e) {
        // Fall back to HTTP if Firestore mail queue encountered an error
      }
    }

    // 3. Prepare Multipart Request
    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}${AppConstants.sendReportEmailEndpoint}');
      final request = http.MultipartRequest('POST', uri);

      // Headers
      request.headers.addAll(AppConstants.apiHeaders);
      if (authToken != null && authToken.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $authToken';
      }

      // Fields
      request.fields['business_id'] = resolvedBizId;
      request.fields['recipient_email'] = resolvedEmail;
      if (subject != null && subject.trim().isNotEmpty) {
        request.fields['subject'] = subject.trim();
      }
      if (message != null && message.trim().isNotEmpty) {
        request.fields['message'] = message.trim();
      }

      // File
      final bytes = await pdfFile.readAsBytes();
      final filename = path.basename(pdfFile.path);

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
          contentType: MediaType('application', 'pdf'),
        ),
      );

      final streamed = await client.send(request).timeout(const Duration(seconds: 45));
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        try {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final msg = body['message'] as String? ?? 'Report successfully emailed to $resolvedEmail.';
          return ReportEmailResult.success(msg);
        } catch (_) {
          return ReportEmailResult.success('Report successfully emailed to $resolvedEmail.');
        }
      } else {
        String errorMsg = 'Failed to send email (${response.statusCode}).';
        try {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['message'] != null) {
            errorMsg = body['message'].toString();
          }
        } catch (_) {}
        return ReportEmailResult.failure(errorMsg);
      }
    } catch (e) {
      return ReportEmailResult.failure('Connection error while sending report email: $e');
    } finally {
      if (httpClient == null) {
        client.close();
      }
    }
  }
}
