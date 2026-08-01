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
}
