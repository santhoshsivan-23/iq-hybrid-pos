import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';

class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  /// Fetch analytics data for given date range.
  /// [startDate] format: YYYY-MM-DD
  /// [endDate] format: YYYY-MM-DD
  Future<Map<String, dynamic>> getAnalytics({
    String? startDate,
    String? endDate,
  }) async {
    try {
      final queryParams = <String>[];
      if (startDate != null && startDate.isNotEmpty) {
        queryParams.add('start_date=$startDate');
      }
      if (endDate != null && endDate.isNotEmpty) {
        queryParams.add('end_date=$endDate');
      }

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics$queryString');

      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        return {
          'success': false,
          'message': 'Server error: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  /// Fetch product analysis data for given date range.
  /// [fromDate] format: YYYY-MM-DD
  /// [toDate] format: YYYY-MM-DD
  Future<Map<String, dynamic>> getProductAnalysis({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final queryParams = <String>[];
      if (fromDate != null && fromDate.isNotEmpty) {
        queryParams.add('from_date=$fromDate');
      }
      if (toDate != null && toDate.isNotEmpty) {
        queryParams.add('to_date=$toDate');
      }
      if (businessId != null && businessId.isNotEmpty) {
        queryParams.add('business_id=$businessId');
      }

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/product-analysis$queryString');

      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        return {
          'success': false,
          'message': 'Server error: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  /// Fetch category analysis data for given date range.
  /// [fromDate] format: YYYY-MM-DD
  /// [toDate] format: YYYY-MM-DD
  Future<Map<String, dynamic>> getCategoryAnalysis({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final queryParams = <String>[];
      if (fromDate != null && fromDate.isNotEmpty) {
        queryParams.add('from_date=$fromDate');
      }
      if (toDate != null && toDate.isNotEmpty) {
        queryParams.add('to_date=$toDate');
      }
      if (businessId != null && businessId.isNotEmpty) {
        queryParams.add('business_id=$businessId');
      }

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/category-analysis$queryString');

      final response = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        return {
          'success': false,
          'message': 'Server error: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  /// Seed sample data if database is empty
  Future<Map<String, dynamic>> seedSampleData() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/seed');
      final response = await http.post(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 30));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Failed to seed data: $e',
      };
    }
  }

  // ── Report Job Methods ──────────────────────────────────────────

  /// Create a background report job. Returns immediately with a job_id.
  Future<Map<String, dynamic>> createReportJob({
    required String startDate,
    required String endDate,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/report-jobs');
      final response = await http.post(
        uri,
        headers: {
          ...AppConstants.apiHeaders,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'start_date': startDate,
          'end_date': endDate,
        }),
      ).timeout(const Duration(seconds: 10));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Failed to create report job: $e',
      };
    }
  }

  /// Poll the status of a specific report job.
  Future<Map<String, dynamic>> getReportJobStatus(String jobId) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/analytics/report-jobs/$jobId',
      );
      final response = await http.get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'success': false, 'message': 'Status ${response.statusCode}'};
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Get the most recent report job (for app reopen state restoration).
  Future<Map<String, dynamic>> getLatestReportJob() async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/analytics/report-jobs/latest',
      );
      final response = await http.get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'success': false, 'message': 'Status ${response.statusCode}'};
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Download the report PDF as raw bytes.
  Future<List<int>?> downloadReportPdfBytes(String jobId) async {
    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/analytics/report-jobs/$jobId/download',
      );
      final response = await http.get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 60));

      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// The full download URL for a report job's PDF.
  String getReportPdfDownloadUrl(String jobId) {
    return '${AppConstants.baseUrl}/api/analytics/report-jobs/$jobId/download';
  }
}
