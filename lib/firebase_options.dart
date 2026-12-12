import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Mirrors the configuration from `android/app/google-services.json`
/// (`project_id`: `moely-link`, `package_name`: `link.moely.mobile`).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for web.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for ${defaultTargetPlatform.name}.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCt-d7ekpDlzgqmGAwOlzu5qua1BrcEExo',
    appId: '1:786811566353:android:a38a5949df74eb3cd1f4b0',
    messagingSenderId: '786811566353',
    projectId: 'moely-link',
    storageBucket: 'moely-link.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyBGPVKktby6YHk7d8zoPzEV-vy58BW59y0',
    appId: '1:786811566353:ios:4ef79d0c0da772e9d1f4b0',
    messagingSenderId: '786811566353',
    projectId: 'moely-link',
    storageBucket: 'moely-link.firebasestorage.app',
    iosBundleId: 'link.moely.mobile',
  );
}
