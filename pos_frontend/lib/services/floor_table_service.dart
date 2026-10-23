import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../data/floor_table_repository.dart';
import '../models/floor_table_model.dart';
import '../state/floor_plan_state.dart';
import 'auth_service.dart';
import 'firebase_service.dart';
import 'settings_service.dart';

class FloorTableService {
  FloorTableService._();
  static final FloorTableService instance = FloorTableService._();

  /// Overridable for tests; defaults to a plain client.
  @visibleForTesting
  http.Client client = http.Client();

  // ── Helpers ────────────────────────────────────────

  Future<String> _resolveBusinessId() async {
    try {
      final user = await AuthService.instance.getStoredUser();
      return user?.businessId.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  CollectionReference<Map<String, dynamic>> _floorsRef(String businessId) {
    final bid = businessId.isEmpty ? '100' : businessId;
    return PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(bid)
        .collection('floors');
  }

  CollectionReference<Map<String, dynamic>> _tablesRef(String businessId) {
    final bid = businessId.isEmpty ? '100' : businessId;
    return PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(bid)
        .collection('tables');
  }

  // ── Document Reference Lookup Helpers ─────────────

  Future<DocumentReference<Map<String, dynamic>>?> _findFloorDocRef(
      String businessId, int id) async {
    final ref = _floorsRef(businessId);
    final directDoc = ref.doc(id.toString());
    final directSnap = await directDoc.get();
    if (directSnap.exists) return directDoc;

    final qSnap = await ref.where('id', isEqualTo: id).get();
    if (qSnap.docs.isNotEmpty) return qSnap.docs.first.reference;

    final allDocs = await ref.get();
    for (final doc in allDocs.docs) {
      final docHash = (doc.id.hashCode.abs() % 900000) + 100000;
      if (docHash == id) return doc.reference;
    }
    return null;
  }

  Future<DocumentReference<Map<String, dynamic>>?> _findTableDocRef(
      String businessId, int id) async {
    final ref = _tablesRef(businessId);
    final directDoc = ref.doc(id.toString());
    final directSnap = await directDoc.get();
    if (directSnap.exists) return directDoc;

    final qSnap = await ref.where('id', isEqualTo: id).get();
    if (qSnap.docs.isNotEmpty) return qSnap.docs.first.reference;

    final allDocs = await ref.get();
    for (final doc in allDocs.docs) {
      final docHash = (doc.id.hashCode.abs() % 900000) + 100000;
      if (docHash == id) return doc.reference;
    }
    return null;
  }

  // ── FLOOR APIs ────────────────────────────────────

  /// Get list of floors.
  Future<Map<String, dynamic>> getFloors({bool forceApi = false}) async {
    if (!forceApi) {
      // 1. Check in-memory state first (free).
      final state = FloorPlanState.instance;
      if (state.floors.isNotEmpty) {
        return {'success': true, 'floors': state.floors};
      }
      // 2. Fall back to legacy SQLite cache (settings_service path).
      final cachedFloors = await SettingsService.instance.getFloorsFromSqlite();
      if (cachedFloors.isNotEmpty) {
        return {'success': true, 'floors': cachedFloors};
      }
    }

    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getFloorsFirebase();
    }
    return _getFloorsHttp();
  }

  Future<Map<String, dynamic>> _getFloorsFirebase() async {
    try {
      final businessId = await _resolveBusinessId();
      final floorsSnap = await _floorsRef(businessId).get();
      final tablesSnap = await _tablesRef(businessId).get();

      // Index floors for foreign key and table count resolution
      final floors = <FloorModel>[];
      final floorByDocId = <String, FloorModel>{};
      final floorById = <int, FloorModel>{};
      final floorByName = <String, FloorModel>{};

      for (final doc in floorsSnap.docs) {
        final data = doc.data();
        final rawDocId = doc.id;
        final rawId = data['id'];
        int parsedId;
        if (rawId is int) {
          parsedId = rawId;
        } else if (rawId != null && int.tryParse(rawId.toString()) != null) {
          parsedId = int.parse(rawId.toString());
        } else if (int.tryParse(rawDocId) != null) {
          parsedId = int.parse(rawDocId);
        } else {
          parsedId = (rawDocId.hashCode.abs() % 900000) + 100000;
        }

        final floor = FloorModel(
          id: parsedId,
          name: (data['name'] ??
                  data['floor_name'] ??
                  data['floorName'] ??
                  'Floor $parsedId')
              .toString()
              .trim(),
          tableCount: 0,
          createdAt: (data['created_at'] ?? data['createdAt'])?.toString(),
          docId: rawDocId,
        );

        floors.add(floor);
        floorByDocId[rawDocId] = floor;
        floorById[parsedId] = floor;
        if (floor.name.isNotEmpty) {
          floorByName[floor.name.toLowerCase()] = floor;
        }
      }

      // Count tables per floor accurately across numeric & string IDs
      final Map<int, int> tableCounts = {};
      for (final doc in tablesSnap.docs) {
        final data = doc.data();
        final rawFloorId = data['floor_id'] ??
            data['floorId'] ??
            data['floor_doc_id'] ??
            data['floorDocId'];
        final rawFloorName =
            (data['floor_name'] ?? data['floorName'])?.toString().trim().toLowerCase();

        FloorModel? matchedFloor;
        if (rawFloorId != null && floorByDocId.containsKey(rawFloorId.toString())) {
          matchedFloor = floorByDocId[rawFloorId.toString()];
        } else if (rawFloorId != null &&
            floorById.containsKey(int.tryParse(rawFloorId.toString()))) {
          matchedFloor = floorById[int.parse(rawFloorId.toString())];
        } else if (rawFloorName != null && floorByName.containsKey(rawFloorName)) {
          matchedFloor = floorByName[rawFloorName];
        }

        if (matchedFloor != null) {
          tableCounts[matchedFloor.id] = (tableCounts[matchedFloor.id] ?? 0) + 1;
        }
      }

      final updatedFloors = floors.map((f) => FloorModel(
            id: f.id,
            name: f.name,
            tableCount: tableCounts[f.id] ?? 0,
            createdAt: f.createdAt,
            docId: f.docId,
          )).toList();

      updatedFloors.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      // Keep SQLite caches in sync
      await SettingsService.instance.saveFloorsToSqlite(updatedFloors);
      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance.upsertFloorsLocally(businessId, updatedFloors);
      }

      return {'success': true, 'floors': updatedFloors};
    } catch (e) {
      final fallbackFloors = await SettingsService.instance.getFloorsFromSqlite();
      if (fallbackFloors.isNotEmpty) {
        return {'success': true, 'floors': fallbackFloors};
      }
      return {
        'success': false,
        'message': 'Error loading floors from Firestore: $e',
        'floors': <FloorModel>[],
      };
    }
  }

  Future<Map<String, dynamic>> _getFloorsHttp() async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final rawList = body['floors'] as List<dynamic>? ?? [];
        final floors = rawList
            .map((item) => FloorModel.fromJson(item as Map<String, dynamic>))
            .toList();

        // Keep the legacy settings-service SQLite cache in sync as well
        await SettingsService.instance.saveFloorsToSqlite(floors);

        return {'success': true, 'floors': floors};
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load floors',
          'floors': <FloorModel>[],
        };
      }
    } catch (e) {
      // Network down — try legacy SQLite fallback.
      final fallbackFloors = await SettingsService.instance.getFloorsFromSqlite();
      if (fallbackFloors.isNotEmpty) {
        return {'success': true, 'floors': fallbackFloors};
      }
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'floors': <FloorModel>[],
      };
    }
  }

  /// Add new floor.
  Future<Map<String, dynamic>> addFloor(String name) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _addFloorFirebase(name);
    }
    return _addFloorHttp(name);
  }

  Future<Map<String, dynamic>> _addFloorFirebase(String name) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final id = (now.millisecondsSinceEpoch % 900000) + 100000;
      final cleanName = name.trim();

      final newFloor = FloorModel(
        id: id,
        name: cleanName,
        tableCount: 0,
        createdAt: now.toIso8601String(),
        docId: id.toString(),
      );

      await _floorsRef(businessId).doc(id.toString()).set({
        'id': id,
        'name': cleanName,
        'level': 1,
        'display_order': 1,
        'table_count': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      // Update SQLite and local repository
      await SettingsService.instance.insertFloorInSqlite(newFloor);
      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance.upsertFloorsLocally(businessId, [newFloor]);
        await FloorPlanState.instance.refresh();
      }

      return {
        'success': true,
        'message': 'Floor added successfully.',
        'floor': newFloor.toJson(),
      };
    } catch (e) {
      return {'success': false, 'message': 'Error adding floor to Firestore: $e'};
    }
  }

  Future<Map<String, dynamic>> _addFloorHttp(String name) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors');
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'name': name}),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true && body['floor'] != null) {
        final newFloor =
            FloorModel.fromJson(body['floor'] as Map<String, dynamic>);
        await SettingsService.instance.insertFloorInSqlite(newFloor);
        final businessId = await _resolveBusinessId();
        if (businessId.isNotEmpty) {
          await FloorTableRepository.instance
              .upsertFloorsLocally(businessId, [newFloor]);
          await FloorPlanState.instance.refresh();
        }
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Update floor name.
  Future<Map<String, dynamic>> updateFloor(int id, String name) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateFloorFirebase(id, name);
    }
    return _updateFloorHttp(id, name);
  }

  Future<Map<String, dynamic>> _updateFloorFirebase(int id, String name) async {
    try {
      final businessId = await _resolveBusinessId();
      final cleanName = name.trim();
      final docRef = await _findFloorDocRef(businessId, id);
      final updateData = {
        'name': cleanName,
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (docRef != null) {
        await docRef.set(updateData, SetOptions(merge: true));
      } else {
        await _floorsRef(businessId).doc(id.toString()).set(updateData, SetOptions(merge: true));
      }

      await SettingsService.instance.updateFloorInSqlite(id, cleanName);
      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance
            .upsertFloorsLocally(businessId, [FloorModel(id: id, name: cleanName)]);
        await FloorPlanState.instance.refresh();
      }

      return {
        'success': true,
        'message': 'Floor updated successfully.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Error updating floor in Firestore: $e'};
    }
  }

  Future<Map<String, dynamic>> _updateFloorHttp(int id, String name) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors/$id');
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'name': name}),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        await SettingsService.instance.updateFloorInSqlite(id, name);
        final businessId = await _resolveBusinessId();
        if (businessId.isNotEmpty) {
          await FloorTableRepository.instance
              .upsertFloorsLocally(businessId,
                  [FloorModel(id: id, name: name)]);
          await FloorPlanState.instance.refresh();
        }
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Delete floor.
  Future<Map<String, dynamic>> deleteFloor(int id) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _deleteFloorFirebase(id);
    }
    return _deleteFloorHttp(id);
  }

  Future<Map<String, dynamic>> _deleteFloorFirebase(int id) async {
    try {
      final businessId = await _resolveBusinessId();
      final docRef = await _findFloorDocRef(businessId, id);
      String? floorDocId;
      if (docRef != null) {
        floorDocId = docRef.id;
        await docRef.delete();
      } else {
        await _floorsRef(businessId).doc(id.toString()).delete();
      }

      // Also clean up any tables for this floor
      final tablesSnap = await _tablesRef(businessId).get();
      for (final doc in tablesSnap.docs) {
        final data = doc.data();
        final rawFloorId = data['floor_id'] ??
            data['floorId'] ??
            data['floor_doc_id'] ??
            data['floorDocId'];
        if (rawFloorId == id ||
            rawFloorId == id.toString() ||
            (floorDocId != null && rawFloorId == floorDocId)) {
          await doc.reference.delete();
        }
      }

      await SettingsService.instance.deleteFloorFromSqlite(id);
      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance.removeFloorLocally(businessId, id);
        await FloorPlanState.instance.refresh();
      }

      return {
        'success': true,
        'message': 'Floor deleted successfully.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Error deleting floor from Firestore: $e'};
    }
  }

  Future<Map<String, dynamic>> _deleteFloorHttp(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/floors/$id');
      final response = await client
          .delete(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        await SettingsService.instance.deleteFloorFromSqlite(id);
        final businessId = await _resolveBusinessId();
        if (businessId.isNotEmpty) {
          await FloorTableRepository.instance
              .removeFloorLocally(businessId, id);
          await FloorPlanState.instance.refresh();
        }
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  // ── TABLE APIs ────────────────────────────────────

  /// Get list of tables (filter by floorId optional).
  Future<Map<String, dynamic>> getTables({int? floorId, bool forceApi = false}) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getTablesFirebase(floorId: floorId);
    }
    return _getTablesHttp(floorId: floorId);
  }

  Future<Map<String, dynamic>> _getTablesFirebase({int? floorId}) async {
    try {
      final businessId = await _resolveBusinessId();
      final floorsSnap = await _floorsRef(businessId).get();
      final tablesSnap = await _tablesRef(businessId).get();

      // Index floors for accurate foreign-key mapping
      final floorByDocId = <String, FloorModel>{};
      final floorById = <int, FloorModel>{};
      final floorByName = <String, FloorModel>{};

      for (final doc in floorsSnap.docs) {
        final data = doc.data();
        final rawDocId = doc.id;
        final rawId = data['id'];
        int parsedId;
        if (rawId is int) {
          parsedId = rawId;
        } else if (rawId != null && int.tryParse(rawId.toString()) != null) {
          parsedId = int.parse(rawId.toString());
        } else if (int.tryParse(rawDocId) != null) {
          parsedId = int.parse(rawDocId);
        } else {
          parsedId = (rawDocId.hashCode.abs() % 900000) + 100000;
        }

        final floor = FloorModel(
          id: parsedId,
          name: (data['name'] ??
                  data['floor_name'] ??
                  data['floorName'] ??
                  'Floor $parsedId')
              .toString()
              .trim(),
          docId: rawDocId,
        );
        floorByDocId[rawDocId] = floor;
        floorById[parsedId] = floor;
        if (floor.name.isNotEmpty) {
          floorByName[floor.name.toLowerCase()] = floor;
        }
      }

      final tables = <TableModel>[];
      for (final doc in tablesSnap.docs) {
        final data = doc.data();
        final rawDocId = doc.id;
        final rawId = data['id'];
        int parsedId;
        if (rawId is int) {
          parsedId = rawId;
        } else if (rawId != null && int.tryParse(rawId.toString()) != null) {
          parsedId = int.parse(rawId.toString());
        } else if (int.tryParse(rawDocId) != null) {
          parsedId = int.parse(rawDocId);
        } else {
          parsedId = (rawDocId.hashCode.abs() % 900000) + 100000;
        }

        final rawFloorId = data['floor_id'] ??
            data['floorId'] ??
            data['floor_doc_id'] ??
            data['floorDocId'];
        final rawFloorName =
            (data['floor_name'] ?? data['floorName'])?.toString().trim();

        // Match floor
        FloorModel? matchedFloor;
        if (rawFloorId != null && floorByDocId.containsKey(rawFloorId.toString())) {
          matchedFloor = floorByDocId[rawFloorId.toString()];
        } else if (rawFloorId != null &&
            floorById.containsKey(int.tryParse(rawFloorId.toString()))) {
          matchedFloor = floorById[int.parse(rawFloorId.toString())];
        } else if (rawFloorName != null &&
            floorByName.containsKey(rawFloorName.toLowerCase())) {
          matchedFloor = floorByName[rawFloorName.toLowerCase()];
        }

        final resolvedFloorId = matchedFloor?.id ??
            (rawFloorId is int
                ? rawFloorId
                : (int.tryParse(rawFloorId?.toString() ?? '') ??
                    (rawFloorId != null && rawFloorId.toString().isNotEmpty
                        ? (rawFloorId.toString().hashCode.abs() % 900000) + 100000
                        : 0)));

        final resolvedFloorName = matchedFloor?.name ?? rawFloorName;

        final rawName = data['table_name'] ??
            data['tableName'] ??
            data['table_number'] ??
            data['tableNumber'] ??
            data['name'];
        final tableName = (rawName?.toString().trim().isNotEmpty ?? false)
            ? rawName.toString().trim()
            : 'Table $parsedId';

        final rawHasActive = data['has_active_order'] ?? data['hasActiveOrder'];
        final bool hasActive = rawHasActive == true ||
            rawHasActive == 1 ||
            rawHasActive == '1' ||
            rawHasActive == 'true';

        final rawActiveOrderId = data['active_order_id'] ?? data['activeOrderId'];
        final parsedActiveOrderId = rawActiveOrderId is int
            ? rawActiveOrderId
            : int.tryParse(rawActiveOrderId?.toString() ?? '');

        final table = TableModel(
          id: parsedId,
          floorId: resolvedFloorId,
          floorName: resolvedFloorName,
          tableName: tableName,
          status: data['status']?.toString() ?? 'Available',
          hasActiveOrder: hasActive,
          activeOrderId: parsedActiveOrderId,
          activeOrderNumber:
              (data['active_order_number'] ?? data['activeOrderNumber'])?.toString(),
          qrUrl: (data['qr_url'] ?? data['qrUrl'])?.toString(),
          qrDataUrl: (data['qr_data_url'] ?? data['qrDataUrl'])?.toString(),
          createdAt: (data['created_at'] ?? data['createdAt'])?.toString(),
          docId: rawDocId,
          floorDocId: matchedFloor?.docId ?? rawFloorId?.toString(),
        );

        if (floorId == null || table.floorId == floorId) {
          tables.add(table);
        }
      }

      tables.sort((a, b) => a.tableName.toLowerCase().compareTo(b.tableName.toLowerCase()));
      return {'success': true, 'tables': tables};
    } catch (e) {
      return {
        'success': false,
        'message': 'Error loading tables from Firestore: $e',
        'tables': <TableModel>[],
      };
    }
  }

  Future<Map<String, dynamic>> _getTablesHttp({int? floorId}) async {
    try {
      final q = floorId != null ? '?floor_id=$floorId' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables$q');
      final response = await client
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if (body['success'] == true) {
        final rawList = body['tables'] as List<dynamic>? ?? [];
        final tables = rawList
            .map((item) => TableModel.fromJson(item as Map<String, dynamic>))
            .toList();
        return {'success': true, 'tables': tables};
      } else {
        return {
          'success': false,
          'message': body['message'] ?? 'Failed to load tables',
          'tables': <TableModel>[],
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error connecting to server: $e',
        'tables': <TableModel>[],
      };
    }
  }

  /// Add new table under floor.
  Future<Map<String, dynamic>> addTable({
    required int floorId,
    required String tableName,
    String status = 'Available',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _addTableFirebase(
        floorId: floorId,
        tableName: tableName,
        status: status,
      );
    }
    return _addTableHttp(
      floorId: floorId,
      tableName: tableName,
      status: status,
    );
  }

  Future<Map<String, dynamic>> _addTableFirebase({
    required int floorId,
    required String tableName,
    String status = 'Available',
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final id = (now.millisecondsSinceEpoch % 900000) + 100000;

      // Look up floor doc and name
      String? floorName;
      String? floorDocId;
      try {
        final fDocRef = await _findFloorDocRef(businessId, floorId);
        if (fDocRef != null) {
          final fDoc = await fDocRef.get();
          if (fDoc.exists) {
            floorName = fDoc.data()?['name']?.toString();
            floorDocId = fDoc.id;
          }
        }
      } catch (_) {}

      final cleanName = tableName.trim();
      final newTable = TableModel(
        id: id,
        floorId: floorId,
        floorName: floorName,
        tableName: cleanName,
        status: status,
        hasActiveOrder: false,
        createdAt: now.toIso8601String(),
        docId: id.toString(),
        floorDocId: floorDocId ?? floorId.toString(),
      );

      await _tablesRef(businessId).doc(id.toString()).set({
        'id': id,
        'floor_id': floorId,
        'floorId': floorId,
        'floor_doc_id': floorDocId ?? floorId.toString(),
        'floor_name': floorName ?? 'Main Hall',
        'table_name': cleanName,
        'table_number': cleanName, // CRITICAL for Admin Panel
        'seating_capacity': 4,
        'status': status,
        'has_active_order': false,
        'active_order_id': null,
        'active_order_number': null,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance.upsertTablesLocally(businessId, [newTable]);
        await FloorPlanState.instance.refresh();
      }

      return {
        'success': true,
        'message': 'Table added successfully.',
        'table': newTable.toJson(),
      };
    } catch (e) {
      return {'success': false, 'message': 'Error adding table to Firestore: $e'};
    }
  }

  Future<Map<String, dynamic>> _addTableHttp({
    required int floorId,
    required String tableName,
    String status = 'Available',
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables');
      final response = await client
          .post(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'floor_id': floorId,
              'table_name': tableName,
              'status': status,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true && body['table'] != null) {
        final newTable =
            TableModel.fromJson(body['table'] as Map<String, dynamic>);
        final businessId = await _resolveBusinessId();
        if (businessId.isNotEmpty) {
          await FloorTableRepository.instance
              .upsertTablesLocally(businessId, [newTable]);
          await FloorPlanState.instance.refresh();
        }
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Update table details.
  Future<Map<String, dynamic>> updateTable({
    required int id,
    int? floorId,
    required String tableName,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateTableFirebase(
        id: id,
        floorId: floorId,
        tableName: tableName,
      );
    }
    return _updateTableHttp(
      id: id,
      floorId: floorId,
      tableName: tableName,
    );
  }

  Future<Map<String, dynamic>> _updateTableFirebase({
    required int id,
    int? floorId,
    required String tableName,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final cleanName = tableName.trim();
      final Map<String, dynamic> updateData = {
        'id': id,
        'table_name': cleanName,
        'tableName': cleanName,
        'table_number': cleanName,
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (floorId != null) {
        updateData['floor_id'] = floorId;
        updateData['floorId'] = floorId;
      }

      final docRef = await _findTableDocRef(businessId, id);
      if (docRef != null) {
        await docRef.set(updateData, SetOptions(merge: true));
      } else {
        await _tablesRef(businessId).doc(id.toString()).set(
              updateData,
              SetOptions(merge: true),
            );
      }

      final finalDocRef = docRef ?? _tablesRef(businessId).doc(id.toString());
      final doc = await finalDocRef.get();
      final updated = TableModel.fromJson({
        ...doc.data() ?? {},
        'id': id,
        'table_name': cleanName,
        'table_number': cleanName,
      });

      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance.upsertTablesLocally(businessId, [updated]);
        await FloorPlanState.instance.refresh();
      }

      return {
        'success': true,
        'message': 'Table updated successfully.',
        'table': updated.toJson(),
      };
    } catch (e) {
      return {'success': false, 'message': 'Error updating table in Firestore: $e'};
    }
  }

  Future<Map<String, dynamic>> _updateTableHttp({
    required int id,
    int? floorId,
    required String tableName,
  }) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$id');
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({
              'floor_id': floorId,
              'table_name': tableName,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true && body['table'] != null) {
        final updated =
            TableModel.fromJson(body['table'] as Map<String, dynamic>);
        final businessId = await _resolveBusinessId();
        if (businessId.isNotEmpty) {
          await FloorTableRepository.instance
              .upsertTablesLocally(businessId, [updated]);
          await FloorPlanState.instance.refresh();
        }
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Update table status ('Available' | 'Reserved').
  Future<Map<String, dynamic>> updateTableStatus(int id, String status) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _updateTableStatusFirebase(id, status);
    }
    return _updateTableStatusHttp(id, status);
  }

  Future<Map<String, dynamic>> _updateTableStatusFirebase(int id, String status) async {
    try {
      final businessId = await _resolveBusinessId();
      final isAvailable = status.trim().toLowerCase() == 'available';
      final updateData = <String, dynamic>{
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (isAvailable) {
        updateData['has_active_order'] = false;
        updateData['hasActiveOrder'] = false;
        updateData['active_order_id'] = null;
        updateData['activeOrderId'] = null;
        updateData['active_order_number'] = null;
        updateData['activeOrderNumber'] = null;
      }
      final docRef = await _findTableDocRef(businessId, id);
      if (docRef != null) {
        await docRef.set(updateData, SetOptions(merge: true));
      } else {
        await _tablesRef(businessId).doc(id.toString()).set(
              updateData,
              SetOptions(merge: true),
            );
      }

      if (isAvailable) {
        await FloorPlanState.instance.onTableReleased(tableId: id);
      } else {
        await FloorPlanState.instance.onTableStatusChanged(
          tableId: id,
          status: status,
        );
      }

      return {
        'success': true,
        'message': 'Table status updated successfully.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Error updating table status: $e'};
    }
  }

  Future<Map<String, dynamic>> _updateTableStatusHttp(
      int id, String status) async {
    try {
      final uri =
          Uri.parse('${AppConstants.baseUrl}/api/tables/$id/status');
      final response = await client
          .put(
            uri,
            headers: AppConstants.jsonHeaders,
            body: jsonEncode({'status': status}),
          )
          .timeout(const Duration(seconds: 15));

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        // Immediate local update — no table refetch needed.
        await FloorPlanState.instance.onTableStatusChanged(
          tableId: id,
          status: status,
        );
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  /// Delete table.
  Future<Map<String, dynamic>> deleteTable(int id) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _deleteTableFirebase(id);
    }
    return _deleteTableHttp(id);
  }

  Future<Map<String, dynamic>> _deleteTableFirebase(int id) async {
    try {
      final businessId = await _resolveBusinessId();
      final docRef = await _findTableDocRef(businessId, id);
      if (docRef != null) {
        await docRef.delete();
      } else {
        await _tablesRef(businessId).doc(id.toString()).delete();
      }

      if (businessId.isNotEmpty) {
        await FloorTableRepository.instance.removeTableLocally(businessId, id);
        await FloorPlanState.instance.refresh();
      }

      return {
        'success': true,
        'message': 'Table deleted successfully.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Error deleting table from Firestore: $e'};
    }
  }

  Future<Map<String, dynamic>> _deleteTableHttp(int id) async {
    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/tables/$id');
      final response = await client
          .delete(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] == true) {
        final businessId = await _resolveBusinessId();
        if (businessId.isNotEmpty) {
          await FloorTableRepository.instance
              .removeTableLocally(businessId, id);
          await FloorPlanState.instance.refresh();
        }
      }
      return body;
    } catch (e) {
      return {'success': false, 'message': 'Error connecting to server: $e'};
    }
  }

  // ── Real-Time Streams ──
  Stream<List<FloorModel>> streamFloors() async* {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      final businessId = await _resolveBusinessId();
      yield* _floorsRef(businessId).snapshots().map((snapshot) {
        final list = snapshot.docs.map((doc) {
          final data = doc.data();
          return FloorModel.fromJson({
            ...data,
            'id': data['id'] ?? (int.tryParse(doc.id) ?? (doc.id.hashCode.abs() % 900000) + 100000),
            'doc_id': doc.id,
          });
        }).toList();
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return list;
      });
    }
  }

  Stream<List<TableModel>> streamTables({int? floorId}) async* {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      final businessId = await _resolveBusinessId();
      Query<Map<String, dynamic>> q = _tablesRef(businessId);
      if (floorId != null) {
        q = q.where('floor_id', isEqualTo: floorId);
      }
      yield* q.snapshots().map((snapshot) {
        final list = snapshot.docs.map((doc) {
          final data = doc.data();
          return TableModel.fromJson({
            ...data,
            'id': data['id'] ?? (int.tryParse(doc.id) ?? (doc.id.hashCode.abs() % 900000) + 100000),
            'doc_id': doc.id,
          });
        }).toList();
        list.sort((a, b) => a.tableName.toLowerCase().compareTo(b.tableName.toLowerCase()));
        return list;
      });
    }
  }
}

