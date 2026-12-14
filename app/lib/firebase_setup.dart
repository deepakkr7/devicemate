import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase + App Check. Debug builds use the debug provider (register the
/// token printed in logcat in the Firebase console); release builds use Play
/// Integrity. Needs android/app/google-services.json (git-ignored; see README).
Future<bool> initFirebase() async {
  try {
    await Firebase.initializeApp();
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode ? const AndroidDebugProvider() : const AndroidPlayIntegrityProvider(),
    );
    return true;
  } on Object catch (e) {
    // No Firebase config: the app still works as a BLE monitor; chat shows
    // the assistant as unavailable.
    debugPrint('Firebase not configured: $e');
    return false;
  }
}
