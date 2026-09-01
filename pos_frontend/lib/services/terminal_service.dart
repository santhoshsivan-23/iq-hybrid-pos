import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../data/database_service.dart';
import '../models/terminal_model.dart';
import 'sync/local_sync_server.dart';

class TerminalService {
  TerminalService._();
  static final TerminalService instance = TerminalService._();

  static const String _prefTerminalPrintReceiptMap = 'pref_terminal_print_receipt_map';

  TerminalModel? _current;
  TerminalModel? get current => _current;

  bool get hasTerminal => _current != null;
  bool get canPrint => _current?.canPrint ?? false;

  Map<int, bool>? _localPrintReceiptMap;

  // ── Load Terminals from SQLite ──
  Future<Map<String, dynamic>> fetchTerminals({
    bool subOnly = false,
    bool includeInactive = false,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      if (subOnly) {
        whereClauses.add("terminal_type = 'Sub'");
      }
      if (!includeInactive) {
        whereClauses.add("status = 'Active'");
      }

      final whereStr = whereClauses.isNotEmpty ? whereClauses.join(' AND ') : null;
      final rows = await db.query('terminals', where: whereStr, whereArgs: whereArgs, orderBy: 'id ASC');

      final terminals = rows.map((r) => TerminalModel.fromJson(r)).toList();

      return {
        'success': true,
        'terminals': terminals,
      };
    } catch (e) {
      debugPrint('[TerminalService] fetchTerminals error: $e');
      return {
        'success': true,
        'terminals': _current != null ? [_current!] : <TerminalModel>[],
      };
    }
  }

  /// Ensures a Primary Terminal exists with the Company Name as its terminal name,
  /// with type Primary, and stored in the SQLite database.
  /// Automatically invoked upon registration confirmation.
  Future<TerminalModel> ensurePrimaryTerminal({
    required String companyName,
    String? businessId,
  }) async {
    final db = DatabaseService.instance.db;
    final cleanName = companyName.trim().isNotEmpty ? companyName.trim() : 'Primary Counter POS';
    final bId = businessId ?? '100';

    try {
      final existingRows = await db.query(
        'terminals',
        where: "terminal_type = 'Primary'",
        limit: 1,
      );

      if (existingRows.isNotEmpty) {
        final existing = existingRows.first;
        final termId = existing['id'] as int;

        await db.update(
          'terminals',
          {
            'terminal_name': cleanName,
            'business_id': bId,
            'status': 'Active',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [termId],
        );

        final updated = TerminalModel(
          id: termId,
          businessId: bId,
          terminalName: cleanName,
          terminalCode: existing['terminal_code'] as String? ?? 'POS-01',
          terminalType: 'Primary',
          status: 'Active',
          printReceipt: (existing['print_receipt'] as int?) == 1,
        );

        LocalSyncServer.instance.broadcastEvent('TERMINAL_UPDATED', updated.toJson());
        return updated;
      } else {
        // Create new Primary Terminal
        final codeCheck = await db.query(
          'terminals',
          where: 'terminal_code = ?',
          whereArgs: ['POS-01'],
        );
        final terminalCode = codeCheck.isEmpty ? 'POS-01' : 'PRIMARY-01';

        final id = await db.insert('terminals', {
          'business_id': bId,
          'terminal_name': cleanName,
          'terminal_code': terminalCode,
          'terminal_type': 'Primary',
          'status': 'Active',
          'print_receipt': 1,
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });

        final terminal = TerminalModel(
          id: id,
          businessId: bId,
          terminalName: cleanName,
          terminalCode: terminalCode,
          terminalType: 'Primary',
          status: 'Active',
          printReceipt: true,
        );

        LocalSyncServer.instance.broadcastEvent('TERMINAL_CREATED', terminal.toJson());
        return terminal;
      }
    } catch (e) {
      debugPrint('[TerminalService] ensurePrimaryTerminal error: $e');
      return TerminalModel(
        id: 1,
        businessId: bId,
        terminalName: cleanName,
        terminalCode: 'POS-01',
        terminalType: 'Primary',
        status: 'Active',
        printReceipt: true,
      );
    }
  }

  // ── Create Terminal in SQLite ──
  Future<Map<String, dynamic>> createTerminal({
    required String terminalName,
    required String terminalCode,
    required String terminalType,
    String status = 'Active',
    bool printReceipt = true,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final cleanCode = terminalCode.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-');

      final existing = await db.query(
        'terminals',
        where: 'terminal_code = ?',
        whereArgs: [cleanCode],
      );

      if (existing.isNotEmpty) {
        return {
          'success': false,
          'message': 'Terminal code is already in use.',
        };
      }

      final id = await db.insert('terminals', {
        'business_id': '100',
        'terminal_name': terminalName.trim(),
        'terminal_code': cleanCode,
        'terminal_type': terminalType,
        'status': status,
        'print_receipt': printReceipt ? 1 : 0,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      final terminal = TerminalModel(
        id: id,
        businessId: '100',
        terminalName: terminalName.trim(),
        terminalCode: cleanCode,
        terminalType: terminalType,
        status: status,
        printReceipt: printReceipt,
      );

      LocalSyncServer.instance.broadcastEvent('TERMINAL_CREATED', terminal.toJson());

      return {
        'success': true,
        'message': 'Terminal created successfully.',
        'terminal': terminal,
      };
    } catch (e) {
      return {'success': false, 'message': 'Error creating terminal: $e'};
    }
  }

  // ── Update Terminal ──
  Future<Map<String, dynamic>> updateTerminal({
    required int id,
    required String terminalName,
    required String terminalCode,
    required String terminalType,
    required String status,
    required bool printReceipt,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final cleanCode = terminalCode.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-');

      await db.update(
        'terminals',
        {
          'terminal_name': terminalName.trim(),
          'terminal_code': cleanCode,
          'terminal_type': terminalType,
          'status': status,
          'print_receipt': printReceipt ? 1 : 0,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      final terminal = TerminalModel(
        id: id,
        businessId: '100',
        terminalName: terminalName.trim(),
        terminalCode: cleanCode,
        terminalType: terminalType,
        status: status,
        printReceipt: printReceipt,
      );

      LocalSyncServer.instance.broadcastEvent('TERMINAL_UPDATED', terminal.toJson());

      return {
        'success': true,
        'message': 'Terminal updated.',
        'terminal': terminal,
      };
    } catch (e) {
      return {'success': false, 'message': 'Error updating terminal: $e'};
    }
  }

  // ── Toggle Print Receipt ──
  Future<Map<String, dynamic>> updateTerminalPrintReceipt({
    required int terminalId,
    required bool printReceipt,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      await db.update(
        'terminals',
        {'print_receipt': printReceipt ? 1 : 0},
        where: 'id = ?',
        whereArgs: [terminalId],
      );
      return {'success': true, 'message': 'Print receipt setting updated.'};
    } catch (e) {
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  Future<bool> setPrintReceipt(int terminalId, bool enabled) async {
    final res = await updateTerminalPrintReceipt(terminalId: terminalId, printReceipt: enabled);
    return res['success'] == true;
  }

  Future<Map<int, bool>> getLocalPrintReceiptMap() async {
    if (_localPrintReceiptMap != null) return _localPrintReceiptMap!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefTerminalPrintReceiptMap);
    if (raw == null || raw.isEmpty) {
      return _localPrintReceiptMap = {};
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return _localPrintReceiptMap = decoded.map(
        (key, value) => MapEntry(int.parse(key), value as bool),
      );
    } catch (_) {
      return _localPrintReceiptMap = {};
    }
  }

  Future<TerminalModel?> loadStoredTerminal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.prefTerminal);
    if (raw == null || raw.isEmpty) return _current = null;

    try {
      return _current = TerminalModel.fromJsonString(raw);
    } catch (_) {
      await prefs.remove(AppConstants.prefTerminal);
      return _current = null;
    }
  }

  Future<void> selectTerminal(TerminalModel terminal) async {
    _current = terminal;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefTerminal, terminal.toJsonString());
  }

  Future<bool> isReceiptPrintEnabledForTerminal(int terminalId) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'terminals',
        columns: ['print_receipt'],
        where: 'id = ?',
        whereArgs: [terminalId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return (rows.first['print_receipt'] as int?) == 1;
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> isCurrentTerminalReceiptPrintEnabled() async {
    if (_current != null) {
      return isReceiptPrintEnabledForTerminal(_current!.id);
    }
    return true;
  }

  Future<void> clearTerminal() async {
    _current = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefTerminal);
  }
}
