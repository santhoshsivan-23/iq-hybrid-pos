import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import '../data/database_service.dart';
import 'export_storage.dart';

class TableImportResult {
  final String tableName;
  final int total;
  final int added;
  final int skipped;
  final int invalid;

  const TableImportResult({
    required this.tableName,
    required this.total,
    required this.added,
    required this.skipped,
    required this.invalid,
  });
}

class DatabaseImportSummary {
  final int totalRowsProcessed;
  final int totalAdded;
  final int totalSkipped;
  final int totalInvalid;
  final List<TableImportResult> tableResults;

  const DatabaseImportSummary({
    required this.totalRowsProcessed,
    required this.totalAdded,
    required this.totalSkipped,
    required this.totalInvalid,
    required this.tableResults,
  });
}

class DatabaseExcelService {
  DatabaseExcelService._();
  static final DatabaseExcelService instance = DatabaseExcelService._();

  static const String sheetName = 'Database Backup';
  static const String tableHeaderPrefix = 'TABLE: ';

  /// Excluded tables (User, Product, System tables)
  static const Set<String> excludedTables = {
    'users',
    'products',
    'product_modifiers',
    'combo_items',
    'sqlite_sequence',
    'sqlite_master',
    'sqlite_stat1',
    'android_metadata',
    'room_master_table',
  };

  /// Exports all eligible SQLite database tables sequentially into ONE worksheet in ONE .xlsx Excel file.
  Future<SavedExport> exportDatabaseToExcel() async {
    final tables = await DatabaseService.instance.getAllApplicationTableNames();
    final db = DatabaseService.instance.db;

    final excel = Excel.createExcel();
    final firstSheet = excel.tables.keys.first;
    excel.rename(firstSheet, sheetName);
    final sheet = excel[sheetName];

    for (final tableName in tables) {
      if (excludedTables.contains(tableName.toLowerCase())) continue;

      final rows = await db.query(tableName);

      // Title row: TABLE: <table_name>
      sheet.appendRow([TextCellValue('$tableHeaderPrefix$tableName')]);

      if (rows.isNotEmpty) {
        final columnHeaders = rows.first.keys.toList();

        // Column headers row
        sheet.appendRow(columnHeaders.map((col) => TextCellValue(col)).toList());

        // Data rows
        for (final row in rows) {
          final cells = <CellValue>[];
          for (final col in columnHeaders) {
            final val = row[col];
            cells.add(_toCellValue(val));
          }
          sheet.appendRow(cells);
        }
      } else {
        // If table is empty, query schema column info via PRAGMA table_info
        final tableInfo = await db.rawQuery('PRAGMA table_info($tableName)');
        final columnHeaders = tableInfo.map((c) => c['name'] as String).toList();
        if (columnHeaders.isNotEmpty) {
          sheet.appendRow(columnHeaders.map((col) => TextCellValue(col)).toList());
        }
      }

      // Empty row separator between tables
      sheet.appendRow([]);
    }

    final bytes = excel.save();
    if (bytes == null || bytes.isEmpty) {
      throw Exception('Failed to generate Database Backup Excel bytes.');
    }

    final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final fileName = 'database-backup-$timestamp.xlsx';

    return await ExportStorage.instance.saveDatabaseExcel(
      bytes: Uint8List.fromList(bytes),
      fileName: fileName,
    );
  }

  /// Imports SQLite database data from a single-worksheet .xlsx Excel file.
  /// Detects tables by `TABLE: <table_name>`, checks existing IDs in SQLite,
  /// skips duplicates, and inserts new records with original IDs preserved.
  Future<DatabaseImportSummary> importDatabaseFromExcel(Uint8List bytes) async {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) {
      return const DatabaseImportSummary(
        totalRowsProcessed: 0,
        totalAdded: 0,
        totalSkipped: 0,
        totalInvalid: 0,
        tableResults: [],
      );
    }

    final activeSheetName = excel.tables.containsKey(sheetName) ? sheetName : excel.tables.keys.first;
    final table = excel.tables[activeSheetName];
    if (table == null || table.rows.isEmpty) {
      return const DatabaseImportSummary(
        totalRowsProcessed: 0,
        totalAdded: 0,
        totalSkipped: 0,
        totalInvalid: 0,
        tableResults: [],
      );
    }

    final rows = table.rows;

    int totalProcessed = 0;
    int totalAdded = 0;
    int totalSkipped = 0;
    int totalInvalid = 0;

    final tableResults = <TableImportResult>[];

    String? currentTableName;
    List<String>? currentHeaders;

    int tableTotal = 0;
    int tableAdded = 0;
    int tableSkipped = 0;
    int tableInvalid = 0;

    void finalizeCurrentTable() {
      if (currentTableName != null) {
        tableResults.add(TableImportResult(
          tableName: currentTableName!,
          total: tableTotal,
          added: tableAdded,
          skipped: tableSkipped,
          invalid: tableInvalid,
        ));
      }
      currentTableName = null;
      currentHeaders = null;
      tableTotal = 0;
      tableAdded = 0;
      tableSkipped = 0;
      tableInvalid = 0;
    }

    for (int r = 0; r < rows.length; r++) {
      final row = rows[r];
      if (row.isEmpty) continue;

      final firstCellStr = _cellToString(row.first).trim();

      // Check if this row is a table marker e.g., "TABLE: orders"
      if (firstCellStr.toUpperCase().startsWith(tableHeaderPrefix.toUpperCase())) {
        finalizeCurrentTable();

        final rawName = firstCellStr.substring(tableHeaderPrefix.length).trim();
        if (rawName.isNotEmpty && !excludedTables.contains(rawName.toLowerCase())) {
          currentTableName = rawName;
        }
        continue;
      }

      if (currentTableName == null) continue;

      // Check if row is completely empty
      final isRowEmpty = row.every((c) => _cellToString(c).trim().isEmpty);
      if (isRowEmpty) continue;

      // If headers not yet read for this table, this row MUST be the headers
      final headers = currentHeaders;
      if (headers == null) {
        currentHeaders = row.map((c) => _cellToString(c).trim()).toList();
        continue;
      }

      // We have currentTableName and headers -> Process data row!
      tableTotal++;
      totalProcessed++;

      final rowMap = <String, dynamic>{};
      for (int i = 0; i < headers.length; i++) {
        final colName = headers[i];
        if (colName.isEmpty) continue;

        if (i < row.length) {
          final cellVal = row[i]?.value;
          rowMap[colName] = _convertExcelValueToSql(cellVal);
        } else {
          rowMap[colName] = null;
        }
      }

      // Check key column for duplicate checking
      String keyColumn = 'id';
      if (!rowMap.containsKey('id')) {
        if (rowMap.containsKey('setting_key')) {
          keyColumn = 'setting_key';
        } else if (rowMap.containsKey('event_id')) {
          keyColumn = 'event_id';
        } else if (rowMap.containsKey('name')) {
          keyColumn = 'name';
        }
      }

      final keyValue = rowMap[keyColumn];

      if (keyValue != null) {
        final exists = await DatabaseService.instance.recordExistsInTable(currentTableName!, keyColumn, keyValue);
        if (exists) {
          tableSkipped++;
          totalSkipped++;
          continue;
        }
      }

      try {
        final insertedId = await DatabaseService.instance.insertRowRaw(currentTableName!, rowMap);
        if (insertedId > 0 || (keyValue != null && insertedId == 0)) {
          tableAdded++;
          totalAdded++;
        } else {
          tableSkipped++;
          totalSkipped++;
        }
      } catch (e) {
        debugPrint('[DatabaseExcelService] Error inserting row into $currentTableName: $e');
        tableInvalid++;
        totalInvalid++;
      }
    }

    finalizeCurrentTable();

    return DatabaseImportSummary(
      totalRowsProcessed: totalProcessed,
      totalAdded: totalAdded,
      totalSkipped: totalSkipped,
      totalInvalid: totalInvalid,
      tableResults: tableResults,
    );
  }

  CellValue _toCellValue(dynamic val) {
    if (val == null) return TextCellValue('');
    if (val is int) return IntCellValue(val);
    if (val is double) return DoubleCellValue(val);
    if (val is num) return DoubleCellValue(val.toDouble());
    if (val is bool) return IntCellValue(val ? 1 : 0);
    return TextCellValue(val.toString());
  }

  dynamic _convertExcelValueToSql(dynamic val) {
    if (val == null) return null;
    if (val is IntCellValue) return val.value;
    if (val is DoubleCellValue) return val.value;
    if (val is BoolCellValue) return val.value ? 1 : 0;
    
    final String s = (val is TextCellValue) ? val.value.toString().trim() : val.toString().trim();
    if (s.isEmpty) return null;

    final asInt = int.tryParse(s);
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(s);
    if (asDouble != null) return asDouble;
    return s;
  }

  String _cellToString(Data? cell) {
    if (cell == null || cell.value == null) return '';
    return cell.value.toString();
  }
}
