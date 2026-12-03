import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/app_constants.dart';
import '../utils/api_error_helper.dart';
import 'auth_service.dart';
import 'report_service.dart';
import 'today_report_storage.dart';

/// Explicit lifecycle states for POS Frontend background Today's Report generation.
enum TodayReportBgStatus {
  idle,
  generating,
  completed,
  failed,
}

/// Application-wide service driving server-side (>10 days) Today's Report
/// background generation independently of whichever POS screen is active.
///
/// Mirrors the Admin Panel Business Reports workflow (`/api/reports/today/generate`
/// -> Sidequest queue -> polling status -> downloading server PDF & summary data),
/// persists locally under `IQ POS/Reports/`, and coordinates notification & cleanup
/// across `MainScreen` and `ReportsScreen`.
class TodayReportBackgroundService extends ChangeNotifier {
  TodayReportBackgroundService._();
  static final TodayReportBackgroundService instance =
      TodayReportBackgroundService._();

  @visibleForTesting
  http.Client client = http.Client();

  @visibleForTesting
  Duration pollInterval = const Duration(seconds: 2);

  TodayReportBgStatus _status = TodayReportBgStatus.idle;
  int? _activeJobId;
  int _progress = 0;
  DateTime? _startDate;
  DateTime? _endDate;
  SavedTodayReportData? _completedReport;
  bool _showNotificationBanner = false;
  bool _viewedFromNotification = false;
  String? _errorMessage;
  Timer? _pollTimer;
  bool _isFinalizing = false;
  bool _isPollInFlight = false;

  TodayReportBgStatus get status => _status;
  int? get activeJobId => _activeJobId;
  int get progress => _progress;
  DateTime? get startDate => _startDate;
  DateTime? get endDate => _endDate;
  SavedTodayReportData? get completedReport => _completedReport;
  bool get showNotificationBanner => _showNotificationBanner;
  bool get viewedFromNotification => _viewedFromNotification;
  String? get errorMessage => _errorMessage;

  bool get isGenerating => _status == TodayReportBgStatus.generating;
  bool get hasCompletedReport =>
      _status == TodayReportBgStatus.completed && _completedReport != null;

  /// Returns inclusive calendar day count using UTC dates so DST transitions
  /// never skew range checks.
  static int countInclusiveDays(DateTime start, DateTime end) {
    final s = DateTime.utc(start.year, start.month, start.day);
    final e = DateTime.utc(end.year, end.month, end.day);
    if (e.isBefore(s)) return 0;
    return e.difference(s).inDays + 1;
  }

  /// Starts a background Today's Report generation job on the backend for
  /// date ranges exceeding 10 days.
  Future<bool> startGeneration({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    if (isGenerating) return false;
    final days = countInclusiveDays(startDate, endDate);
    if (days <= 10) return false;

    _pollTimer?.cancel();
    _pollTimer = null;
    _isFinalizing = false;
    _isPollInFlight = false;

    _startDate = DateTime(startDate.year, startDate.month, startDate.day);
    _endDate = DateTime(endDate.year, endDate.month, endDate.day);
    _activeJobId = null;
    _progress = 0;
    _completedReport = null;
    _showNotificationBanner = false;
    _viewedFromNotification = false;
    _errorMessage = null;
    _status = TodayReportBgStatus.generating;
    notifyListeners();

    await TodayReportStorage.instance.clearLatestReportData();

    final startStr = ReportService.formatLocalDate(_startDate!);
    final endStr = ReportService.formatLocalDate(_endDate!);

    try {
      final headers = await AuthService.instance.getAuthHeaders(isJson: true);
      final bizId = await AuthService.instance.getBusinessId();
      final uri = Uri.parse('${AppConstants.baseUrl}/api/reports/today/generate');
      final res = await client
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              if (bizId != null && bizId.isNotEmpty) 'business_id': bizId,
              'startDate': startStr,
              'endDate': endStr,
              'report_type': 'today',
              'filters': const <String, dynamic>{},
            }),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = ApiErrorHelper.fromHttpResponse(res);
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          decoded['success'] != true ||
          decoded['job'] is! Map) {
        _markFailed(
          decoded['message']?.toString() ?? ApiErrorHelper.standardErrorMessage,
        );
        return false;
      }

      final job = Map<String, dynamic>.from(decoded['job'] as Map);
      final jobId = AppConstants.parseInt(job['id']);
      if (jobId <= 0) {
        _markFailed(ApiErrorHelper.standardErrorMessage);
        return false;
      }

      _activeJobId = jobId;
      _progress = AppConstants.parseInt(job['progress']);
      final jobStatus = (job['status']?.toString() ?? '').toLowerCase();

      if (jobStatus == 'completed') {
        await _finalizeCompletedJob(jobId);
      } else if (jobStatus == 'failed') {
        _markFailed(
          job['error_message']?.toString() ??
              ApiErrorHelper.standardErrorMessage,
        );
        return false;
      } else {
        _startPolling();
        notifyListeners();
      }
      return true;
    } catch (_) {
      _markFailed(ApiErrorHelper.standardErrorMessage);
      return false;
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(pollInterval, (_) {
      unawaited(pollStatusOnce());
    });
  }

  /// Polls the server job status once; exposed as `@visibleForTesting` for
  /// deterministic timer/async verification in tests.
  @visibleForTesting
  Future<void> pollStatusOnce() async {
    if (!isGenerating || _activeJobId == null || _isFinalizing || _isPollInFlight) {
      if (!isGenerating) {
        _pollTimer?.cancel();
        _pollTimer = null;
      }
      return;
    }

    _isPollInFlight = true;
    final jobId = _activeJobId!;
    try {
      final headers = await AuthService.instance.getAuthHeaders();
      final bizId = await AuthService.instance.getBusinessId();
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/reports/today/generated/$jobId',
      ).replace(
        queryParameters: (bizId != null && bizId.isNotEmpty)
            ? {'business_id': bizId}
            : null,
      );

      final res = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));
      if (!isGenerating || _activeJobId != jobId) return;

      final decoded = ApiErrorHelper.fromHttpResponse(res);
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          decoded['success'] != true ||
          decoded['job'] is! Map) {
        if (res.statusCode == 401 || res.statusCode == 403 || res.statusCode == 404) {
          _pollTimer?.cancel();
          _pollTimer = null;
          _markFailed(
            decoded['message']?.toString() ?? ApiErrorHelper.standardErrorMessage,
          );
        }
        return;
      }

      final job = Map<String, dynamic>.from(decoded['job'] as Map);
      final jobStatus = (job['status']?.toString() ?? '').toLowerCase();
      _progress = AppConstants.parseInt(job['progress']).clamp(0, 100);

      if (jobStatus == 'completed') {
        _pollTimer?.cancel();
        _pollTimer = null;
        await _finalizeCompletedJob(jobId);
      } else if (jobStatus == 'failed') {
        _pollTimer?.cancel();
        _pollTimer = null;
        _markFailed(
          job['error_message']?.toString() ?? ApiErrorHelper.standardErrorMessage,
        );
      } else {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[TodayReportBg] pollStatusOnce warning: $e');
    } finally {
      _isPollInFlight = false;
    }
  }

  Future<void> _finalizeCompletedJob(int jobId) async {
    if (_isFinalizing) return;
    _isFinalizing = true;
    try {
      final headers = await AuthService.instance.getAuthHeaders();
      final bizId = await AuthService.instance.getBusinessId();
      final qp = (bizId != null && bizId.isNotEmpty)
          ? {'business_id': bizId}
          : null;

      final downloadUri = Uri.parse(
        '${AppConstants.baseUrl}/api/reports/today/generated/$jobId/download',
      ).replace(queryParameters: qp);
      final dataUri = Uri.parse(
        '${AppConstants.baseUrl}/api/reports/today/generated/$jobId/data',
      ).replace(queryParameters: qp);

      final responses = await Future.wait([
        client.get(downloadUri, headers: headers).timeout(const Duration(seconds: 60)),
        client.get(dataUri, headers: headers).timeout(const Duration(seconds: 30)),
      ]);

      if (_status != TodayReportBgStatus.generating || _activeJobId != jobId) {
        return;
      }

      final pdfRes = responses[0];
      final dataRes = responses[1];

      if (pdfRes.statusCode < 200 ||
          pdfRes.statusCode >= 300 ||
          pdfRes.bodyBytes.isEmpty) {
        _markFailed(ApiErrorHelper.standardErrorMessage);
        return;
      }

      final dataDecoded = ApiErrorHelper.fromHttpResponse(dataRes);
      final innerData = dataDecoded['data'];
      final rawSummary = innerData is Map ? innerData['summary'] : null;
      if (dataRes.statusCode < 200 ||
          dataRes.statusCode >= 300 ||
          dataDecoded['success'] != true ||
          rawSummary is! Map) {
        _markFailed(
          dataDecoded['message']?.toString() ?? ApiErrorHelper.standardErrorMessage,
        );
        return;
      }

      final startStr = dataDecoded['start_date']?.toString().trim().isNotEmpty == true
          ? dataDecoded['start_date'].toString().trim()
          : ReportService.formatLocalDate(_startDate ?? DateTime.now());
      final endStr = dataDecoded['end_date']?.toString().trim().isNotEmpty == true
          ? dataDecoded['end_date'].toString().trim()
          : ReportService.formatLocalDate(_endDate ?? DateTime.now());

      final saved = await TodayReportStorage.instance.saveGeneratedReport(
        jobId: jobId,
        startDate: startStr,
        endDate: endStr,
        pdfBytes: Uint8List.fromList(pdfRes.bodyBytes),
        summary: Map<String, dynamic>.from(rawSummary),
      );

      if (_status != TodayReportBgStatus.generating || _activeJobId != jobId) {
        return;
      }

      _completedReport = saved;
      _status = TodayReportBgStatus.completed;
      _progress = 100;
      _activeJobId = null;
      _showNotificationBanner = true;
      _viewedFromNotification = false;
      _errorMessage = null;
      notifyListeners();
    } catch (_) {
      if (_status == TodayReportBgStatus.generating && _activeJobId == jobId) {
        _markFailed(ApiErrorHelper.standardErrorMessage);
      }
    } finally {
      _isFinalizing = false;
    }
  }

  /// Called when the user clicks **View** on the completion notification (or card).
  /// Hides the banner, marks the report viewed, and reads `Latest_Report_Data.json`
  /// from local storage without hitting the backend again.
  Future<SavedTodayReportData?> loadLocallyStoredReportForView() async {
    final local = await TodayReportStorage.instance.readLatestReportData();
    final resolved = local ?? _completedReport;
    if (resolved == null) {
      _showNotificationBanner = false;
      _viewedFromNotification = false;
      notifyListeners();
      return null;
    }

    _completedReport = resolved;
    _status = TodayReportBgStatus.completed;
    _showNotificationBanner = false;
    _viewedFromNotification = true;
    notifyListeners();
    return resolved;
  }

  /// Scenario 3: clears `Latest_Report_Data.json` and active report state once the
  /// user navigates away from Reports after viewing. Preserves timestamped PDFs.
  Future<void> clearAfterViewing() async {
    if (!_viewedFromNotification) return;
    _viewedFromNotification = false;
    _completedReport = null;
    _status = TodayReportBgStatus.idle;
    _showNotificationBanner = false;
    _errorMessage = null;
    _progress = 0;
    await TodayReportStorage.instance.clearLatestReportData();
    notifyListeners();
  }

  /// Scenario 4: called when the user clicks Close on the completion notification.
  /// Clears generated data and deletes `Latest_Report_Data.json` (preserving saved
  /// timestamped PDFs), removes the banner, and ensures the report cannot be viewed.
  Future<void> dismissNotificationAndClear() async {
    _viewedFromNotification = false;
    _completedReport = null;
    _status = TodayReportBgStatus.idle;
    _showNotificationBanner = false;
    _errorMessage = null;
    _progress = 0;
    await TodayReportStorage.instance.clearLatestReportData();
    notifyListeners();
  }

  void _markFailed(String message) {
    _pollTimer?.cancel();
    _pollTimer = null;
    _activeJobId = null;
    _progress = 0;
    _status = TodayReportBgStatus.failed;
    _errorMessage = ApiErrorHelper.sanitizeFailureMessage(message);
    _showNotificationBanner = false;
    notifyListeners();
  }

  /// Stops timers and resets in-memory state cleanly (e.g. on sign-out or tests).
  void reset({bool notify = true}) {
    _pollTimer?.cancel();
    _pollTimer = null;
    _status = TodayReportBgStatus.idle;
    _activeJobId = null;
    _progress = 0;
    _startDate = null;
    _endDate = null;
    _completedReport = null;
    _showNotificationBanner = false;
    _viewedFromNotification = false;
    _errorMessage = null;
    _isFinalizing = false;
    _isPollInFlight = false;
    if (notify) {
      notifyListeners();
    }
  }
}
