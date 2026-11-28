import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'url_handler_service.dart';
import '../views/home_screen.dart';
import '../views/login_screen.dart';

class AuthService extends ChangeNotifier {
  AuthService._privateConstructor() {
    _initAuthListener();
  }

  void _initAuthListener() {
    try {
      _currentSession = _client.auth.currentSession;
      _client.auth.onAuthStateChange.listen((data) {
        _currentSession = data.session;
        debugPrint("Auth State Change: Event = ${data.event}, User = ${currentUser?.email}");
        notifyListeners();
        _handleAuthTransition();
      });
    } catch (e) {
      debugPrint('[AuthService] Supabase not yet initialized or listen failed: $e');
    }
  }

  static final AuthService instance = AuthService._privateConstructor();
  
  SupabaseClient get _client => Supabase.instance.client;
  Session? _currentSession;

  /// 外部显式更新 Session 并分发状态变更
  void updateSession(Session? session) {
    _currentSession = session;
    _isReadyForTransitions = true;
    debugPrint("AuthService updateSession: User = ${currentUser?.email}");
    notifyListeners();
    _handleAuthTransition();
  }

  bool _isReadyForTransitions = false;
  bool? _wasLoggedIn;

  set isReadyForTransitions(bool value) {
    _isReadyForTransitions = value;
    if (value) {
      _wasLoggedIn = isLoggedIn;
    }
  }

  void _handleAuthTransition() {
    if (!_isReadyForTransitions) return;

    final loggedIn = isLoggedIn;
    if (_wasLoggedIn == loggedIn) return;
    _wasLoggedIn = loggedIn;

    final navState = UrlHandlerService.navigatorKey.currentState;
    if (navState != null) {
      final targetScreen = loggedIn ? HomeScreen() : const LoginScreen();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (loggedIn && navState.canPop()) {
          navState.popUntil((route) => route.isFirst);
        } else {
          navState.pushAndRemoveUntil(
            PageRouteBuilder(
              pageBuilder: (context, animation, secondaryAnimation) => targetScreen,
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return FadeTransition(
                  opacity: animation,
                  child: child,
                );
              },
              transitionDuration: const Duration(milliseconds: 800),
            ),
            (route) => false,
          );
        }
      });
    }
  }

  // Reactivity state
  bool get isLoggedIn {
    try {
      return _currentSession != null || _client.auth.currentSession != null;
    } catch (_) {
      return false;
    }
  }

  Session? get currentSession {
    try {
      return _currentSession ?? _client.auth.currentSession;
    } catch (_) {
      return null;
    }
  }

  User? get currentUser => currentSession?.user;
  String get userEmail => currentUser?.email ?? '';
  String get userId => currentUser?.id ?? '';

  /// 登出
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (e) {
      debugPrint('[AuthService] signOut error: $e');
    }
    _currentSession = null;
    notifyListeners();
  }
}
