import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:pointycastle/export.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'settings_service.dart';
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

  static const Duration _authStateTtl = Duration(minutes: 10);

  /// 生成一次性加密随机 OAuth state 并持久化，用于防止伪造/重放回调请求
  String createAuthState() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    final state = base64UrlEncode(bytes).replaceAll('=', '');
    AppSettings.instance.setPendingAuthState(
      state,
      DateTime.now().millisecondsSinceEpoch,
    );
    return state;
  }

  /// 使用本地持久化的一次性 state 对回调密文 payload 做 AES-256-GCM 解密并校验时效（用后即焚）
  ({String accessToken, String refreshToken})? decryptAuthPayload(
    String? encodedPayload,
  ) {
    final expectedState = AppSettings.instance.pendingAuthState;
    final createdAt = AppSettings.instance.pendingAuthStateAt;
    AppSettings.instance.clearPendingAuthState();

    if (encodedPayload == null ||
        encodedPayload.isEmpty ||
        expectedState.isEmpty) {
      return null;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final ageMs = nowMs - createdAt;
    if (ageMs < 0 || ageMs > _authStateTtl.inMilliseconds) {
      return null;
    }

    return decryptPayloadWithState(
      encodedPayload,
      expectedState,
      nowMs: nowMs,
    );
  }

  /// 纯函数 AES-256-GCM 解密（SHA-256(state) 派生密钥），便于单元测试
  @visibleForTesting
  static ({String accessToken, String refreshToken})? decryptPayloadWithState(
    String encodedPayload,
    String state, {
    int? nowMs,
  }) {
    if (encodedPayload.isEmpty || state.isEmpty) return null;
    try {
      var normalized = encodedPayload.trim();
      while (normalized.length % 4 != 0) {
        normalized += '=';
      }
      final rawBytes = base64Url.decode(normalized);
      // 至少包含 12 字节 IV + 1 字节密文 + 16 字节 GCM Tag
      if (rawBytes.length <= 28) return null;

      final iv = Uint8List.fromList(rawBytes.sublist(0, 12));
      final cipherAndTag = Uint8List.fromList(rawBytes.sublist(12));
      final keyBytes = Uint8List.fromList(
        sha256.convert(utf8.encode(state)).bytes,
      );

      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(KeyParameter(keyBytes), 128, iv, Uint8List(0)),
        );

      final plainBytes = cipher.process(cipherAndTag);
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) return null;

      final accessToken = decoded['access_token'];
      final refreshToken = decoded['refresh_token'];
      final ts = decoded['ts'];

      if (accessToken is! String ||
          accessToken.isEmpty ||
          refreshToken is! String ||
          refreshToken.isEmpty) {
        return null;
      }

      if (ts is! int) return null;
      final currentMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
      if ((currentMs - ts).abs() > _authStateTtl.inMilliseconds) {
        return null;
      }

      return (accessToken: accessToken, refreshToken: refreshToken);
    } catch (e) {
      debugPrint('[AuthService] decryptPayloadWithState failed: $e');
      return null;
    }
  }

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
        final isHomeRoot = HomeScreen.homeKey.currentState?.mounted ?? false;
        if (loggedIn && isHomeRoot && navState.canPop()) {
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
