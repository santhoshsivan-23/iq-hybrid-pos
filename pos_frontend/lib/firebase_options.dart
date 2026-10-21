// File generated for IQ-Restaurant-POS Firebase configuration.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Example:
/// ```dart
/// import 'firebase_options.dart';
/// // ...
/// await Firebase.initializeApp(
///   options: DefaultFirebaseOptions.currentPlatform,
/// );
/// ```
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        return linux;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
    appId: '1:643343184677:web:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-restaurant-pos',
    authDomain: 'iq-restaurant-pos.firebaseapp.com',
    storageBucket: 'iq-restaurant-pos.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
    appId: '1:643343184677:android:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-restaurant-pos',
    storageBucket: 'iq-restaurant-pos.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
    appId: '1:643343184677:ios:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-restaurant-pos',
    storageBucket: 'iq-restaurant-pos.firebasestorage.app',
    iosBundleId: 'com.example.flutterFrontend',
  );

  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
    appId: '1:643343184677:ios:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-restaurant-pos',
    storageBucket: 'iq-restaurant-pos.firebasestorage.app',
    iosBundleId: 'com.example.flutterFrontend',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
    appId: '1:643343184677:web:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-restaurant-pos',
    authDomain: 'iq-restaurant-pos.firebaseapp.com',
    storageBucket: 'iq-restaurant-pos.firebasestorage.app',
  );

  static const FirebaseOptions linux = FirebaseOptions(
    apiKey: 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
    appId: '1:643343184677:web:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-restaurant-pos',
    authDomain: 'iq-restaurant-pos.firebaseapp.com',
    storageBucket: 'iq-restaurant-pos.firebasestorage.app',
  );

  /// Secondary Firebase configuration dedicated to IQ-Vision licensing & registrations.
  static const FirebaseOptions iqVision = FirebaseOptions(
    apiKey: 'AIzaSyCKks71niB_rF5-ntSc2SDlhyQnmpfJJt4',
    appId: '1:643343184677:android:77c1c0af4030ed511520cc',
    messagingSenderId: '643343184677',
    projectId: 'iq-vision',
    authDomain: 'iq-vision.firebaseapp.com',
    storageBucket: 'iq-vision.appspot.com',
  );
}
