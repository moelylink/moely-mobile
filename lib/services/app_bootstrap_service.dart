import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:http/io_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../firebase_options.dart';
import 'user_agent_service.dart';
import 'settings_service.dart';
import 'kanban_service.dart';
import 'url_handler_service.dart';
import 'quick_actions_service.dart';
import 'auth_service.dart';
import '../utils/notification_helper.dart';
import '../utils/download_helper.dart';
import '../utils/cache_helper.dart';

class AppBootstrapService {
  static Future<void>? _initFuture;

  /// Trigger asynchronous initialization in parallel.
  /// Idempotent: Subsequent calls return the same future.
  static Future<void> start() {
    return _initFuture ??= _performInit();
  }

  static Future<void> _performInit() async {
    try {
      final ioHttpClient = HttpClient()
        ..idleTimeout = const Duration(seconds: 2)
        ..connectionTimeout = const Duration(seconds: 10);
      final supabaseHttpClient = IOClient(ioHttpClient);

      // Phase 1: Initialize foundation concurrently with per-task error containment
      await Future.wait([
        NotificationHelper.init().catchError((e) {
          debugPrint('[AppBootstrapService] NotificationHelper init error: $e');
        }),
        DownloadHelper.loadPersistedTasks().catchError((e) {
          debugPrint('[AppBootstrapService] DownloadHelper init error: $e');
        }),
        UserAgentService.initialize().catchError((e) {
          debugPrint('[AppBootstrapService] UserAgentService init error: $e');
        }),
        AppSettings.instance.init().catchError((e) {
          debugPrint('[AppBootstrapService] AppSettings init error: $e');
        }),
        _initFirebase(),
        _initSupabase(supabaseHttpClient),
      ]);

      // Phase 2: Now that Supabase is initialized, initialize dependent services
      await KanbanService.instance.init().catchError((e) {
        debugPrint('[AppBootstrapService] KanbanService init error: $e');
      });
      UrlHandlerService.initialize();
      QuickActionsService.initialize();
      AuthService.instance;

      // Trigger low-priority background auto cache cleanup and legacy image cache migration
      Future.delayed(const Duration(seconds: 3), () async {
        await AppImageCacheManager.migrateLegacyCache();
        CacheHelper.performAutoCacheCleanup();
      });
    } catch (e, stack) {
      debugPrint('[AppBootstrapService] Initialization error: $e\n$stack');
    }
  }

  static Future<void> _initSupabase(IOClient client) async {
    try {
      await Supabase.initialize(
        url: 'https://fefckqwvcvuadiixvhns.supabase.co',
        publishableKey:
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZlZmNrcXd2Y3Z1YWRpaXh2aG5zIiwicm9sZSI6ImFub24iLCJpYXQiOjE3MzYzNDE5OTUsImV4cCI6MjA1MTkxNzk5NX0.-OUllwH7v2K-j4uIx7QQaV654R5Gz5_1jP4BGdkWWfg',
        httpClient: client,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
    } catch (e) {
      debugPrint('[AppBootstrapService] Supabase init error: $e');
    }
  }

  /// Initialize Firebase Core, Analytics, and Crashlytics on supported platforms.
  static Future<void> _initFirebase() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
        !kDebugMode,
      );

      final previousOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        previousOnError?.call(details);
        if (!kDebugMode) {
          FirebaseCrashlytics.instance.recordFlutterFatalError(details);
        }
      };

      final previousPlatformOnError = PlatformDispatcher.instance.onError;
      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        if (!kDebugMode) {
          FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        }
        return previousPlatformOnError?.call(error, stack) ?? false;
      };
    } catch (e) {
      debugPrint('[AppBootstrapService] Firebase init error: $e');
    }
  }
}
