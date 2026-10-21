import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import '../firebase_options.dart';

/// Central singleton providing structured access to Firebase services
/// across the IQ-Restaurant-POS application.
class PosFirebaseService {
  PosFirebaseService._();
  static final PosFirebaseService instance = PosFirebaseService._();

  bool _initialized = false;
  bool get isInitialized => _initialized || Firebase.apps.isNotEmpty;

  /// Initializes the Firebase app with platform-specific options.
  /// Safe to call multiple times; subsequent calls are no-ops.
  Future<void> initialize() async {
    if (isInitialized) return;
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      _initialized = true;

      // Configure Firestore offline persistence & cache size
      firestore.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );

      debugPrint('FirebaseService: Initialized successfully with projectId: ${DefaultFirebaseOptions.currentPlatform.projectId}');

      // Initialize secondary iq-vision FirebaseApp for Super-Admin licensing
      try {
        _iqVisionApp = await Firebase.initializeApp(
          name: 'iq-vision',
          options: DefaultFirebaseOptions.iqVision,
        );
        debugPrint('FirebaseService: iq-vision secondary app initialized successfully');
      } catch (e) {
        debugPrint('FirebaseService: iq-vision secondary app init note: $e');
        try {
          _iqVisionApp = Firebase.app('iq-vision');
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('FirebaseService: Initialization warning or error: $e');
    }
  }

  FirebaseApp? _iqVisionApp;
  FirebaseApp? get iqVisionApp => _iqVisionApp;

  /// Cloud Firestore instance for IQ-Vision licensing platform
  FirebaseFirestore? get iqVisionFirestore {
    if (_iqVisionApp != null) {
      try {
        return FirebaseFirestore.instanceFor(app: _iqVisionApp!);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// Cloud Firestore instance
  FirebaseFirestore get firestore => FirebaseFirestore.instance;

  /// Firebase Authentication instance
  FirebaseAuth get auth => FirebaseAuth.instance;

  /// Firebase Cloud Storage instance
  FirebaseStorage get storage => FirebaseStorage.instance;

  /// Returns the current signed-in Firebase User, or null
  User? get currentUser => auth.currentUser;

  /// Check connectivity / readiness of Firestore
  Future<bool> checkConnection() async {
    try {
      if (!isInitialized) return false;
      // Ping Firestore by checking app status
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
