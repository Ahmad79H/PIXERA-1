import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase bootstrap for Ahmad's EXISTING project (pixora-da293).
///
/// The app never provisions infrastructure: it consumes the owner's project
/// through the committed google-services.json (Android) and the values below
/// (web preview). The Firestore database is always the (default) one — a named
/// database id is never passed.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static const String projectId = 'pixora-da293';
  static const String projectNumber = '623297213169';
  static const String androidAppId = '1:623297213169:android:f0833da68f685a5d056f50';
  static const String webAppId = '1:623297213169:web:0000000000000000000000';
  static const String storageBucket = 'pixora-da293.firebasestorage.app';
  static const String apiKey = 'AIzaSyCg2xiaO3rLyD6KlUmcuJk6mGeBjjprfq0';
  static const String messagingSenderId = projectNumber;

  /// Web OAuth client used as Google Sign-In serverClientId.
  static const String webClientId =
      '623297213169-o1apsplosclv2kcssh5ndln5gnnjkem2.apps.googleusercontent.com';

  /// Android OAuth client (client_type 1) registered for the release SHA-1.
  static const String androidClientId =
      '623297213169-avnka7plhtrv63i497ag0g6mqqu2heig.apps.googleusercontent.com';

  static bool _initialized = false;

  static bool get isInitialized => _initialized;

  /// Initializes Firebase exactly once. On Android the native config comes from
  /// google-services.json; on web we pass the explicit options because there is
  /// no such file. Any failure is reported so the app can show a readable error
  /// screen instead of a white crash.
  static Future<void> initialize() async {
    if (_initialized) return;
    if (kIsWeb) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: apiKey,
          appId: webAppId,
          messagingSenderId: messagingSenderId,
          projectId: projectId,
          storageBucket: storageBucket,
          authDomain: '$projectId.firebaseapp.com',
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      await Firebase.initializeApp();
    } else {
      // iOS is out of scope for this build; initialize defensively if a config
      // ever becomes available.
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: apiKey,
          appId: androidAppId,
          messagingSenderId: messagingSenderId,
          projectId: projectId,
          storageBucket: storageBucket,
        ),
      );
    }
    _initialized = true;
  }

  /// Default Firestore instance — never a named database.
  static FirebaseFirestore get firestore => FirebaseFirestore.instance;

  static FirebaseAuth get auth => FirebaseAuth.instance;
}
