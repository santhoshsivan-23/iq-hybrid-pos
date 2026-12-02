import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'export_storage.dart';

/// Locally persisted Today's Report summary payload and associated timestamped PDF
/// created by background report generation inside `IQ POS/Reports/`.
class SavedTodayReportData {
  final int jobId;
  final String startDate;
  final String endDate;
  final DateTime generatedAt;
  final String pdfPath;
  final String pdfFileName;
  final Map<String, dynamic> summary;

  const SavedTodayReportData({
    required this.jobId,
    required this.startDate,
    required this.endDate,
    required this.generatedAt,
    required this.pdfPath,
    required this.pdfFileName,
    required this.summary,
  });

  String get printedAtLabel {
    final dt = generatedAt.toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  Map<String, dynamic> toJson() => {
        'job_id': jobId,
        'start_date': startDate,
        'end_date': endDate,
        'generated_at': generatedAt.toIso8601String(),
        'pdf_path': pdfPath,
        'pdf_file_name': pdfFileName,
        'summary': summary,
      };

  factory SavedTodayReportData.fromJson(Map<String, dynamic> json) {
    final rawSummary = json['summary'];
    return SavedTodayReportData(
      jobId: json['job_id'] is int
          ? json['job_id'] as int
          : int.tryParse('${json['job_id']}') ?? 0,
      startDate: json['start_date']?.toString() ?? '',
      endDate: json['end_date']?.toString() ?? '',
      generatedAt: DateTime.tryParse(json['generated_at']?.toString() ?? '') ??
          DateTime.now(),
      pdfPath: json['pdf_path']?.toString() ?? '',
      pdfFileName: json['pdf_file_name']?.toString() ?? '',
      summary: rawSummary is Map
          ? Map<String, dynamic>.from(rawSummary)
          : <String, dynamic>{},
    );
  }
}

/// Manages local storage for Today's Report background generation inside `IQ POS/Reports/`:
/// - Creates `IQ POS/Reports` if absent, reusing `ExportStorage.appFolder`.
/// - Saves each newly generated PDF with generated date & time without deleting older PDFs.
/// - Stores the latest view-preview payload in `Latest_Report_Data.json` until viewed-away
///   or dismissed from the notification banner.
class TodayReportStorage {
  TodayReportStorage._();
  static final TodayReportStorage instance = TodayReportStorage._();

  static const String latestDataFileName = 'Latest_Report_Data.json';

  Future<Directory> resolveReportsDirectory() =>
      ExportStorage.instance.resolveReportsDirectory();

  String generateTimestampedPdfName({
    required String startDate,
    required String endDate,
    DateTime? timestamp,
  }) {
    final dt = (timestamp ?? DateTime.now()).toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    final cleanStart = startDate.replaceAll(RegExp(r'[^0-9-]'), '');
    final cleanEnd = endDate.replaceAll(RegExp(r'[^0-9-]'), '');
    return 'Todays_Report_${cleanStart}_to_${cleanEnd}_$y-$m-${d}_$hh-$mm-$ss.pdf';
  }

  Future<String> _resolveUniqueFileName(Directory dir, String baseName) async {
    final stem = p.basenameWithoutExtension(baseName);
    final ext = p.extension(baseName);
    var candidate = baseName;
    var index = 1;
    while (await File(p.join(dir.path, candidate)).exists()) {
      candidate = '${stem}_$index$ext';
      index += 1;
    }
    return candidate;
  }

  /// Saves a timestamped PDF and `Latest_Report_Data.json` into `IQ POS/Reports/`.
  /// Existing PDFs inside `IQ POS/Reports/` are never deleted when a new report finishes.
  Future<SavedTodayReportData> saveGeneratedReport({
    required int jobId,
    required String startDate,
    required String endDate,
    required Uint8List pdfBytes,
    required Map<String, dynamic> summary,
    DateTime? timestamp,
  }) async {
    if (pdfBytes.isEmpty) {
      throw ArgumentError('Generated PDF bytes cannot be empty.');
    }
    final generatedAt = timestamp ?? DateTime.now();
    final dir = await resolveReportsDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final basePdfName = generateTimestampedPdfName(
      startDate: startDate,
      endDate: endDate,
      timestamp: generatedAt,
    );
    final uniquePdfName = await _resolveUniqueFileName(dir, basePdfName);
    final pdfFile = File(p.join(dir.path, uniquePdfName));
    await pdfFile.writeAsBytes(pdfBytes, flush: true);

    try {
      await ExportStorage.instance.mirrorTodayReportPdfToSharedStorage(
        bytes: pdfBytes,
        fileName: uniquePdfName,
      );
    } catch (e) {
      debugPrint('TodayReportStorage shared mirror notice: $e');
    }

    final record = SavedTodayReportData(
      jobId: jobId,
      startDate: startDate,
      endDate: endDate,
      generatedAt: generatedAt,
      pdfPath: pdfFile.path,
      pdfFileName: uniquePdfName,
      summary: Map<String, dynamic>.from(summary),
    );

    final dataFile = File(p.join(dir.path, latestDataFileName));
    await dataFile.writeAsString(jsonEncode(record.toJson()), flush: true);

    return record;
  }

  /// Loads `Latest_Report_Data.json` from `IQ POS/Reports/` if available.
  Future<SavedTodayReportData?> readLatestReportData() async {
    if (kIsWeb) return null;
    try {
      final dir = await resolveReportsDirectory();
      final dataFile = File(p.join(dir.path, latestDataFileName));
      if (!await dataFile.exists()) return null;
      final raw = await dataFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return SavedTodayReportData.fromJson(Map<String, dynamic>.from(decoded));
    } catch (e) {
      debugPrint('TodayReportStorage.readLatestReportData warning: $e');
      return null;
    }
  }

  /// Clears only `Latest_Report_Data.json` when dismissed or navigated away after View,
  /// leaving saved timestamped PDF files intact.
  Future<void> clearLatestReportData() async {
    if (kIsWeb) return;
    try {
      final dir = await resolveReportsDirectory();
      final dataFile = File(p.join(dir.path, latestDataFileName));
      if (await dataFile.exists()) {
        await dataFile.delete();
      }
    } catch (e) {
      debugPrint('TodayReportStorage.clearLatestReportData warning: $e');
    }
  }
}
