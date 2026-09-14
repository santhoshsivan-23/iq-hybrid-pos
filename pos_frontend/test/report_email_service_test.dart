import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/services/report_email_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ReportEmailService Tests', () {
    test('getRecipientEmail returns null when no email is stored', () async {
      final email = await ReportEmailService.instance.getRecipientEmail();
      expect(email, isNull);
    });

    test('saveRecipientEmail persists email in SharedPreferences', () async {
      const testEmail = 'reports@restaurant.com';
      final ok = await ReportEmailService.instance.saveRecipientEmail(testEmail);
      expect(ok, isTrue);

      final retrieved = await ReportEmailService.instance.getRecipientEmail();
      expect(retrieved, equals(testEmail));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.prefReportRecipientEmail), equals(testEmail));
    });

    test('sendReportPdf fails gracefully when file does not exist', () async {
      final nonExistentFile = File('non_existent_report.pdf');
      final result = await ReportEmailService.instance.sendReportPdf(
        pdfFile: nonExistentFile,
        recipientEmail: 'test@example.com',
      );
      expect(result.success, isFalse);
      expect(result.message, contains('does not exist'));
    });

    test('sendReportPdf fails gracefully when recipient email is empty and none in SharedPreferences', () async {
      final tempFile = File('${Directory.systemTemp.path}/test_report_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await tempFile.writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D]); // %PDF-

      try {
        final result = await ReportEmailService.instance.sendReportPdf(
          pdfFile: tempFile,
          recipientEmail: '',
        );
        expect(result.success, isFalse);
        expect(result.message, contains('Please configure a Report Recipient Email'));
      } finally {
        if (tempFile.existsSync()) await tempFile.delete();
      }
    });

    test('sendReportPdf fails when recipient email format is invalid', () async {
      final tempFile = File('${Directory.systemTemp.path}/test_report_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await tempFile.writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D]); // %PDF-

      try {
        final result = await ReportEmailService.instance.sendReportPdf(
          pdfFile: tempFile,
          recipientEmail: 'invalid-email-address',
        );
        expect(result.success, isFalse);
        expect(result.message, contains('Invalid recipient email format'));
      } finally {
        if (tempFile.existsSync()) await tempFile.delete();
      }
    });
  });
}
