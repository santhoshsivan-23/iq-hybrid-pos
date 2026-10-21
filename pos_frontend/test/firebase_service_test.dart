import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/firebase_options.dart';
import 'package:flutter_frontend/services/firebase_service.dart';
import 'package:flutter_frontend/constants/app_constants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 1: Firebase Configuration & Service Tests', () {
    test('DefaultFirebaseOptions provides correct project credentials', () {
      final options = DefaultFirebaseOptions.currentPlatform;
      expect(options.projectId, equals('iq-restaurant-pos'));
      expect(options.apiKey, equals('AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg'));
      expect(options.storageBucket, equals('iq-restaurant-pos.firebasestorage.app'));
    });

    test('DefaultFirebaseOptions web platform options are valid', () {
      const options = DefaultFirebaseOptions.web;
      expect(options.projectId, equals('iq-restaurant-pos'));
      expect(options.appId, equals('1:643343184677:web:77c1c0af4030ed511520cc'));
      expect(options.messagingSenderId, equals('643343184677'));
    });

    test('AppConstants contains Firebase feature flags', () {
      expect(AppConstants.useFirebaseBackend, isTrue);
      expect(AppConstants.firebaseProjectId, equals('iq-restaurant-pos'));
    });

    test('PosFirebaseService singleton is instantiated properly', () {
      final service = PosFirebaseService.instance;
      expect(service, isNotNull);
    });
  });
}
