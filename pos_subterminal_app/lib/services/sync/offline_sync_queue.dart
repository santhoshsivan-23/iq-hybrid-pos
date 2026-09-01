import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../data/database_service.dart';

/// Queued synchronization event item.
class QueuedEvent {
  final int id;
  final String eventId;
  final String eventType;
  final Map<String, dynamic> payload;
  final String status;
  final int retryCount;
  final String createdAt;

  QueuedEvent({
    required this.id,
    required this.eventId,
    required this.eventType,
    required this.payload,
    this.status = 'Pending',
    this.retryCount = 0,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'event_id': eventId,
      'event_type': eventType,
      'payload': payload,
      'status': status,
      'retry_count': retryCount,
      'created_at': createdAt,
    };
  }
}

/// Offline Synchronization Queue for Sub Terminal.
///
/// Ensures every offline action is stored in local SQLite first before network dispatch.
class OfflineSyncQueue extends ChangeNotifier {
  OfflineSyncQueue._();
  static final OfflineSyncQueue instance = OfflineSyncQueue._();

  int _pendingCount = 0;
  int get pendingCount => _pendingCount;

  /// Generates a unique event ID (UUID v4 style).
  static String generateEventId() {
    final rand = Random();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // v4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Enqueues an outgoing POS event into local SQLite.
  Future<String> enqueueEvent(String eventType, Map<String, dynamic> payload) async {
    final eventId = generateEventId();
    try {
      final db = DatabaseService.instance.db;
      final payloadJson = jsonEncode(payload);

      await db.insert('sync_queue', {
        'event_id': eventId,
        'event_type': eventType,
        'payload': payloadJson,
        'status': 'Pending',
        'retry_count': 0,
        'created_at': DateTime.now().toIso8601String(),
      });

      await refreshPendingCount();
      debugPrint('[OfflineSyncQueue] 📥 Enqueued event "$eventType" (ID: $eventId). Total pending: $_pendingCount');
      return eventId;
    } catch (e) {
      debugPrint('[OfflineSyncQueue] Error enqueueing event: $e');
      return eventId;
    }
  }

  /// Fetches all pending events to send to the Primary POS.
  Future<List<QueuedEvent>> getPendingEvents({int limit = 50}) async {
    try {
      final db = DatabaseService.instance.db;
      final rows = await db.query(
        'sync_queue',
        where: "status = 'Pending'",
        orderBy: 'id ASC',
        limit: limit,
      );

      return rows.map((r) {
        final payloadRaw = r['payload'] as String;
        final payloadMap = jsonDecode(payloadRaw) as Map<String, dynamic>;

        return QueuedEvent(
          id: r['id'] as int,
          eventId: r['event_id'] as String,
          eventType: r['event_type'] as String,
          payload: payloadMap,
          status: r['status'] as String,
          retryCount: (r['retry_count'] as int?) ?? 0,
          createdAt: r['created_at'] as String,
        );
      }).toList();
    } catch (e) {
      debugPrint('[OfflineSyncQueue] Error fetching pending events: $e');
      return [];
    }
  }

  /// Removes successfully acknowledged event IDs from the queue.
  Future<void> acknowledgeEvents(List<String> eventIds) async {
    if (eventIds.isEmpty) return;

    try {
      final db = DatabaseService.instance.db;
      final placeholders = List.filled(eventIds.length, '?').join(',');
      await db.delete(
        'sync_queue',
        where: 'event_id IN ($placeholders)',
        whereArgs: eventIds,
      );
      await refreshPendingCount();
      debugPrint('[OfflineSyncQueue] ✅ Cleared ${eventIds.length} acknowledged events. Remaining: $_pendingCount');
    } catch (e) {
      debugPrint('[OfflineSyncQueue] Error acknowledging events: $e');
    }
  }

  Future<void> refreshPendingCount() async {
    try {
      final db = DatabaseService.instance.db;
      final res = await db.rawQuery("SELECT COUNT(*) as cnt FROM sync_queue WHERE status = 'Pending'");
      _pendingCount = (res.first['cnt'] as int?) ?? 0;
      notifyListeners();
    } catch (_) {
      _pendingCount = 0;
    }
  }
}
