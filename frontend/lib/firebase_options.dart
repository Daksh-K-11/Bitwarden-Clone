// Generated from android/app/google-services.json (equivalent to `flutterfire configure`).
// These are public client identifiers, not secrets: access is enforced by the
// Firestore security rules, Firebase Auth and App Check.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) throw UnsupportedError('Firebase is not configured for web.');
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      _ => throw UnsupportedError('Firebase is not configured for this platform (run flutterfire configure).'),
    };
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAVYsKChZvfe4ZjEvG21QKKu5D2yJIM2Rk',
    appId: '1:190810655276:android:d2834449281e54bb059f89',
    messagingSenderId: '190810655276',
    projectId: 'citadel-bitwarden-clone',
    storageBucket: 'citadel-bitwarden-clone.firebasestorage.app',
  );
}
