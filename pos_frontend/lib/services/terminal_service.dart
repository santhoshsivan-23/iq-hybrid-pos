import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/terminal_model.dart';
import 'auth_service.dart';

/// Fetches the business's terminals and remembers which one this device is.
///
/// The selection is stored on the device rather than the server: the same user
/// can be signed in on the front counter and on a tablet at the same time, and
/// each of those is a different terminal.
class TerminalService {
  TerminalService._();
  static final TerminalService instance = TerminalService._();

  /// In-memory mirror of the stored terminal, so the many callers that gate on
  /// [current] do not each have to await SharedPreferences on every rebuild.
  TerminalModel? _current;
  TerminalModel? get current => _current;

  bool get hasTerminal => _current != null;

  /// True when the selected terminal may print. Defaults to false when no
  /// terminal has been chosen — printing is opt-in, never assumed.
  bool get canPrint => _current?.canPrint ?? false;

  /// Loads all active terminals for the signed-in user's business.
  ///
  /// [subOnly] restricts the result to Sub terminals, which is what the Mobile
  /// POS needs — a phone must never claim to be the Primary till.
  Future<Map<String, dynamic>> fetchTerminals({bool subOnly = false}) async {
    try {
      final token = await AuthService.instance.getToken();
      if (token == null || token.isEmpty) {
        return {
          'success': false,
          'message': 'Your session has expired. Please sign in again.',
          'terminals': <TerminalModel>[],
        };
      }

      final query = subOnly ? '?status=Active&type=Sub' : '?status=Active';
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
        return {
          'success': true,
          'terminals': raw
              .map((e) => TerminalModel.fromJson(e as Map<String, dynamic>))
              .toList(),
        };
      }

      return {
        'success': false,
        'message': body['message'] ?? 'Could not load terminals.',
        'terminals': <TerminalModel>[],
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to reach the server. Check your connection.',
        'terminals': <TerminalModel>[],
      };
    }
  }

  // ── Persistence ───────────────────────────────────

  Future<void> selectTerminal(TerminalModel terminal) async {
    _current = terminal;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefTerminal, terminal.toJsonString());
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
      _current = TerminalModel.fromJsonString(raw);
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefTerminal);
  }
}
