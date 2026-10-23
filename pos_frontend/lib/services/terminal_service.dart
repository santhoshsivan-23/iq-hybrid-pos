import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/terminal_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';
import 'notification_center.dart';

/// Fetches the business's terminals and remembers which one this device is.
///
/// The selection is stored on the device rather than the server: the same user
/// can be signed in on the front counter and on a tablet at the same time, and
/// each of those is a different terminal.
class TerminalService {
  TerminalService._();
  static final TerminalService instance = TerminalService._();

  static const String _prefTerminalPrintReceiptMap =
      'pref_terminal_print_receipt_map';

  /// In-memory mirror of the stored terminal, so the many callers that gate on
  /// [current] do not each have to await SharedPreferences on every rebuild.
  TerminalModel? _current;
  TerminalModel? get current => _current;

  bool get hasTerminal => _current != null;

  /// True when the selected terminal may print. Defaults to false when no
  /// terminal has been chosen — printing is opt-in, never assumed.
  bool get canPrint => _current?.canPrint ?? false;

  /// In-memory cache of locally saved print-receipt toggle states per terminal ID.
  Map<int, bool>? _localPrintReceiptMap;

  Future<String> _resolveBusinessId() async {
    final user = await AuthService.instance.getStoredUser();
    if (user != null && user.businessId.isNotEmpty) {
      return user.businessId.trim();
    }
    final prefs = await SharedPreferences.getInstance();
    final userRaw = prefs.getString(AppConstants.prefUser);
    if (userRaw != null) {
      try {
        final decoded = jsonDecode(userRaw) as Map<String, dynamic>;
        final bId = decoded['business_id'] ?? decoded['businessId'];
        if (bId != null && bId.toString().isNotEmpty) {
          return bId.toString().trim();
        }
      } catch (_) {}
    }
    return '100';
  }

  /// Loads all active terminals for the signed-in user's business.
  ///
  /// [subOnly] restricts the result to Sub terminals, which is what the Mobile
  /// POS needs — a phone must never claim to be the Primary till.
  ///
  /// [includeInactive] fetches all terminals regardless of status. Used by the
  /// Terminals settings screen so the operator sees the full picture.
  Future<Map<String, dynamic>> fetchTerminals({
    bool subOnly = false,
    bool includeInactive = false,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _fetchTerminalsFirebase(subOnly: subOnly, includeInactive: includeInactive);
    }

    try {
      final token = await AuthService.instance.getToken();
      if (token == null || token.isEmpty) {
        return {
          'success': false,
          'message': 'Your session has expired. Please sign in again.',
          'terminals': <TerminalModel>[],
        };
      }

      String query;
      if (subOnly) {
        query = includeInactive ? '?type=Sub' : '?status=Active&type=Sub';
      } else {
        query = includeInactive ? '' : '?status=Active';
      }
      final uri = Uri.parse('${AppConstants.baseUrl}/api/terminals$query');

      final response = await http.get(
        uri,
        headers: {
          ...AppConstants.apiHeaders,
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final raw = body['terminals'] as List<dynamic>? ?? [];
        final localMap = await getLocalPrintReceiptMap();
        final terminals = raw.map((e) {
          final t = TerminalModel.fromJson(e as Map<String, dynamic>);
          if (localMap.containsKey(t.id)) {
            return t.copyWith(printReceipt: localMap[t.id]);
          }
          return t;
        }).toList();

        return {
          'success': true,
          'terminals': terminals,
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Could not load terminals.',
        'terminals': <TerminalModel>[],
      };
    } catch (e) {
      // If server is unreachable, return locally cached terminal if available
      final localTerminals = <TerminalModel>[];
      if (_current != null) {
        localTerminals.add(_current!);
      }
      return {
        'success': false,
        'message': 'Unable to reach the server. Check your connection.',
        'terminals': localTerminals,
      };
    }
  }

  Future<Map<String, dynamic>> _fetchTerminalsFirebase({
    bool subOnly = false,
    bool includeInactive = false,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final terminalsRef = firestore
          .collection('businesses')
          .doc(businessId)
          .collection('terminals');

      final snapshot = await terminalsRef.get();
      List<TerminalModel> terminals = [];

      if (snapshot.docs.isEmpty) {
        final defaultPrimaryData = {
          'id': 1,
          'business_id': businessId,
          'terminal_name': 'Main Terminal',
          'terminal_code': 'TERM-01',
          'terminal_type': 'Primary',
          'status': 'Active',
          'print_receipt': true,
          'created_at': DateTime.now().toIso8601String(),
        };
        final defaultSubData = {
          'id': 2,
          'business_id': businessId,
          'terminal_name': 'Sub Terminal 1',
          'terminal_code': 'TERM-02',
          'terminal_type': 'Sub',
          'status': 'Active',
          'print_receipt': true,
          'created_at': DateTime.now().toIso8601String(),
        };
        await terminalsRef.doc('1').set(defaultPrimaryData);
        await terminalsRef.doc('2').set(defaultSubData);
        terminals.add(TerminalModel.fromJson(defaultPrimaryData));
        terminals.add(TerminalModel.fromJson(defaultSubData));
      } else {
        terminals = snapshot.docs.map((doc) {
          final data = doc.data();
          final idVal = data['id'] ?? (int.tryParse(doc.id) ?? 1);
          return TerminalModel.fromJson({
            ...data,
            'id': idVal,
            'business_id': data['business_id'] ?? businessId,
          });
        }).toList();
      }

      if (subOnly) {
        terminals = terminals.where((t) => t.isSub).toList();
      }
      if (!includeInactive) {
        terminals = terminals.where((t) => t.isActive).toList();
      }

      terminals.sort((a, b) {
        if (a.isPrimary && !b.isPrimary) return -1;
        if (!a.isPrimary && b.isPrimary) return 1;
        return a.id.compareTo(b.id);
      });

      final localMap = await getLocalPrintReceiptMap();
      final resultTerminals = terminals.map((t) {
        if (localMap.containsKey(t.id)) {
          return t.copyWith(printReceipt: localMap[t.id]);
        }
        return t;
      }).toList();

      return {
        'success': true,
        'terminals': resultTerminals,
      };
    } catch (e) {
      final localTerminals = <TerminalModel>[];
      if (_current != null) {
        localTerminals.add(_current!);
      }
      return {
        'success': false,
        'message': 'Failed to load terminals from Firebase: $e',
        'terminals': localTerminals,
      };
    }
  }

  // ── Local Print Receipt Settings ─────────────────────────

  /// Loads the map of `{ terminalId: printReceipt }` from SharedPreferences.
  Future<Map<int, bool>> getLocalPrintReceiptMap() async {
    if (_localPrintReceiptMap != null) return _localPrintReceiptMap!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefTerminalPrintReceiptMap);
    final map = <int, bool>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final id = int.tryParse(entry.key);
          if (id != null && entry.value is bool) {
            map[id] = entry.value as bool;
          }
        }
      } catch (_) {}
    }
    _localPrintReceiptMap = map;
    return map;
  }

  /// Sets and persists the `print_receipt` toggle for a terminal locally.
  Future<void> setLocalTerminalPrintReceipt(int terminalId, bool printReceipt) async {
    final map = await getLocalPrintReceiptMap();
    map[terminalId] = printReceipt;
    _localPrintReceiptMap = map;

    final prefs = await SharedPreferences.getInstance();
    final jsonMap = map.map((k, v) => MapEntry(k.toString(), v));
    await prefs.setString(_prefTerminalPrintReceiptMap, jsonEncode(jsonMap));

    if (_current != null && _current!.id == terminalId) {
      _current = _current!.copyWith(printReceipt: printReceipt);
      await prefs.setString(AppConstants.prefTerminal, _current!.toJsonString());
    }
  }

  /// Checks whether receipt printing is enabled for a given terminal ID.
  /// The Primary POS is always considered enabled for printing.
  /// For Sub-terminals, reads local SharedPreferences state first.
  bool isReceiptPrintEnabledForTerminal(int? terminalId) {
    if (terminalId == null) return true;
    if (_current != null && _current!.id == terminalId && _current!.isPrimary) {
      return true;
    }
    if (_localPrintReceiptMap != null && _localPrintReceiptMap!.containsKey(terminalId)) {
      return _localPrintReceiptMap![terminalId]!;
    }
    if (_current != null && _current!.id == terminalId) {
      return _current!.isPrimary ? true : _current!.printReceipt;
    }
    return true;
  }

  /// Checks whether receipt printing is enabled for the currently active terminal on this device.
  /// The Primary POS is always enabled.
  bool isCurrentTerminalReceiptPrintEnabled() {
    final cur = _current;
    if (cur == null) return false;
    if (cur.isPrimary) return true;
    return isReceiptPrintEnabledForTerminal(cur.id);
  }

  // ── Persistence ───────────────────────────────────

  Future<void> selectTerminal(TerminalModel terminal) async {
    final localMap = await getLocalPrintReceiptMap();
    final effectivePrintReceipt =
        localMap[terminal.id] ?? terminal.printReceipt;
    _current = terminal.copyWith(printReceipt: effectivePrintReceipt);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefTerminal, _current!.toJsonString());

    if (_current!.isPrimary) {
      await NotificationCenter.instance.start();
    } else {
      await NotificationCenter.instance.stop();
    }
  }

  /// Restores the stored terminal into [current]. Call once at startup, before
  /// anything reads [canPrint].
  Future<TerminalModel?> loadStoredTerminal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.prefTerminal);
    if (raw == null || raw.isEmpty) {
      _current = null;
      return null;
    }

    try {
      final parsed = TerminalModel.fromJsonString(raw);
      final localMap = await getLocalPrintReceiptMap();
      final effectivePrintReceipt =
          localMap[parsed.id] ?? parsed.printReceipt;
      _current = parsed.copyWith(printReceipt: effectivePrintReceipt);
    } catch (_) {
      // A stored value written by an older build is not worth crashing over;
      // dropping it just sends the user back to terminal selection.
      _current = null;
      await prefs.remove(AppConstants.prefTerminal);
    }
    return _current;
  }

  Future<void> clearTerminal() async {
    _current = null;
    _localPrintReceiptMap = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefTerminal);
    await prefs.remove(_prefTerminalPrintReceiptMap);
  }

  /// Toggles the `print_receipt` flag for a terminal locally and best-effort on the server.
  ///
  /// Always saves locally first so no server/admin dependency blocks the cashier.
  Future<Map<String, dynamic>> updateTerminalPrintReceipt({
    required int terminalId,
    required bool printReceipt,
  }) async {
    // 1. Save locally in SharedPreferences immediately
    await setLocalTerminalPrintReceipt(terminalId, printReceipt);

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        await PosFirebaseService.instance.firestore
            .collection('businesses')
            .doc(businessId)
            .collection('terminals')
            .doc(terminalId.toString())
            .set({
          'print_receipt': printReceipt,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        return {
          'success': true,
          'message': 'Receipt printing ${printReceipt ? 'enabled' : 'disabled'}.',
        };
      } catch (_) {
        // Non-fatal: Local save succeeded
        return {
          'success': true,
          'message': 'Receipt printing ${printReceipt ? 'enabled' : 'disabled'}.',
        };
      }
    }

    // 2. Best-effort async update to backend
    try {
      final token = await AuthService.instance.getToken();
      if (token != null && token.isNotEmpty) {
        final uri = Uri.parse(
            '${AppConstants.baseUrl}/api/terminals/$terminalId/print-receipt');

        final response = await http
            .patch(
              uri,
              headers: {
                ...AppConstants.apiHeaders,
                'Authorization': 'Bearer $token',
              },
              body: '{"print_receipt":${printReceipt ? 'true' : 'false'}}',
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          return {
            'success': true,
            'message': body['message']?.toString() ??
                'Receipt printing ${printReceipt ? 'enabled' : 'disabled'}.',
            'terminal': body['terminal'],
          };
        }
      }
    } catch (_) {
      // Non-fatal: Local save succeeded
    }

    return {
      'success': true,
      'message': 'Receipt printing ${printReceipt ? 'enabled' : 'disabled'}.',
    };
  }
}

