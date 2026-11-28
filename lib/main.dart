import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'views/home_screen.dart';
import 'views/login_screen.dart';
import 'services/settings_service.dart';
import 'services/url_handler_service.dart';
import 'services/log_service.dart';
import 'services/app_bootstrap_service.dart';
import 'services/auth_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Redirect debugPrint to capture application logs in Debug Mode
  final originalDebugPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) {
      LogService.log(message);
    }
    originalDebugPrint(message, wrapWidth: wrapWidth);
  };

  // Set preferred orientations
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  // Start initialization immediately, but don't withhold Flutter's first frame.
  // The native splash remains above this bootstrap screen while services initialize.
  final bootstrapFuture = AppBootstrapService.start().timeout(
    const Duration(seconds: 2),
    onTimeout: () => debugPrint('[main] AppBootstrapService init timed out'),
  );
  runApp(MoelyApp(initialHome: StartupGate(bootstrapFuture: bootstrapFuture)));
}

class StartupGate extends StatelessWidget {
  final Future<void> bootstrapFuture;

  const StartupGate({super.key, required this.bootstrapFuture});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: bootstrapFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            body: const SizedBox.expand(),
          );
        }

        try {
          final isLoggedIn = AuthService.instance.isLoggedIn;
          AuthService.instance.isReadyForTransitions = true;
          return isLoggedIn ? HomeScreen() : const LoginScreen();
        } catch (e) {
          debugPrint('[main] Error resolving initial auth state: $e');
          return HomeScreen();
        }
      },
    );
  }
}

class MoelyApp extends StatelessWidget {
  final Widget initialHome;

  const MoelyApp({super.key, required this.initialHome});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) {
        final seedColor = AppSettings.instance.themeColor;
        final currentFont = AppSettings.instance.currentFontFamily;

        // Curated Harmonious premium colors matching modern sleek guidelines
        final lightColorScheme = ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.light,
          surface: const Color(0xFFFFFFFF),
          primary: seedColor,
          onPrimary: const Color(0xFFFFFFFF),
          secondary: seedColor.withBlue(
            (seedColor.b * 255).round() > 200 ? 100 : 220,
          ),
          primaryContainer: seedColor.withValues(alpha: 0.08),
          onPrimaryContainer: seedColor,
        );

        final darkColorScheme = ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
          surface: const Color(0xFF171E2E), // Slate Dark
          primary: seedColor,
          onPrimary: const Color(0xFF0F172A),
          secondary: seedColor.withBlue(
            (seedColor.b * 255).round() > 200 ? 100 : 220,
          ),
          primaryContainer: seedColor.withValues(alpha: 0.12),
          onPrimaryContainer: seedColor.withValues(alpha: 0.9),
        );

        return MaterialApp(
          navigatorKey: UrlHandlerService.navigatorKey,
          title: '萌哩 - 二次元美图',
          debugShowCheckedModeBanner: false,

          // Light Mode Theme config
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: currentFont,
            colorScheme: lightColorScheme,
            scaffoldBackgroundColor: lightColorScheme.surface,
            cardTheme: CardThemeData(
              color: lightColorScheme.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 2,
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              iconTheme: IconThemeData(color: lightColorScheme.onSurface),
              titleTextStyle: TextStyle(
                color: lightColorScheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                fontFamily: currentFont,
              ),
            ),
            snackBarTheme: SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              backgroundColor: lightColorScheme.surface,
              contentTextStyle: TextStyle(
                color: lightColorScheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 13,
                fontFamily: currentFont,
              ),
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: lightColorScheme.onSurface.withValues(alpha: 0.08),
                  width: 1,
                ),
              ),
            ),
          ),

          // Dark Mode Theme config
          darkTheme: ThemeData(
            useMaterial3: true,
            fontFamily: currentFont,
            colorScheme: darkColorScheme,
            scaffoldBackgroundColor: darkColorScheme.surface,
            cardTheme: CardThemeData(
              color: darkColorScheme.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 4,
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              iconTheme: IconThemeData(color: darkColorScheme.onSurface),
              titleTextStyle: TextStyle(
                color: darkColorScheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                fontFamily: currentFont,
              ),
            ),
            snackBarTheme: SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              backgroundColor: darkColorScheme.surface,
              contentTextStyle: TextStyle(
                color: darkColorScheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 13,
                fontFamily: currentFont,
              ),
              elevation: 6,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: darkColorScheme.onSurface.withValues(alpha: 0.08),
                  width: 1,
                ),
              ),
            ),
          ),

          themeMode: AppSettings.instance.themeMode,
          home: initialHome,
        );
      },
    );
  }
}
