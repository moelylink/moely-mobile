import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:quick_actions/quick_actions.dart';
import '../views/favorites_screen.dart';
import '../views/home_screen.dart';
import 'url_handler_service.dart';

/// Manages OS home-screen quick actions (Android App Shortcuts & iOS Quick Actions).
class QuickActionsService {
  static const String actionLatest = 'shortcut_latest';
  static const String actionRandom = 'shortcut_random';
  static const String actionFavorites = 'shortcut_favorites';

  static final QuickActions _quickActions = QuickActions();
  static bool _initialized = false;
  static String? _pendingShortcutType;

  /// Initialize quick action listener and register shortcut items on Android/iOS.
  static Future<void> initialize() async {
    if (_initialized || kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return;
    }
    _initialized = true;

    try {
      await _quickActions.initialize((String shortcutType) {
        debugPrint('[QuickActionsService] Triggered shortcut: $shortcutType');
        _dispatchShortcut(shortcutType);
      });

      await _quickActions.setShortcutItems(const <ShortcutItem>[
        ShortcutItem(
          type: actionLatest,
          localizedTitle: '最新美图',
          icon: 'ic_shortcut_latest',
        ),
        ShortcutItem(
          type: actionRandom,
          localizedTitle: '随机推荐',
          icon: 'ic_shortcut_random',
        ),
        ShortcutItem(
          type: actionFavorites,
          localizedTitle: '我的收藏',
          icon: 'ic_shortcut_favorites',
        ),
      ]);
    } catch (e) {
      debugPrint('[QuickActionsService] Init failed: $e');
    }
  }

  /// Consume any pending cold-start shortcut once [HomeScreen] is mounted.
  static void handlePendingShortcut() {
    final pending = _pendingShortcutType;
    if (pending == null) return;
    _pendingShortcutType = null;

    // Defer slightly so HomeScreen PageView and Navigator settle after first frame.
    Future.delayed(const Duration(milliseconds: 120), () {
      _dispatchShortcut(pending);
    });
  }

  static void _dispatchShortcut(String shortcutType) {
    final homeState = HomeScreen.homeKey.currentState;
    if (homeState == null || !homeState.mounted) {
      _pendingShortcutType = shortcutType;
      return;
    }

    final navState = UrlHandlerService.navigatorKey.currentState;
    navState?.popUntil((route) => route.isFirst);

    switch (shortcutType) {
      case actionLatest:
        homeState.switchTab(0);
        break;
      case actionRandom:
        homeState.switchTab(2);
        break;
      case actionFavorites:
        homeState.switchTab(4);
        navState?.push(
          MaterialPageRoute(builder: (_) => const FavoritesScreen()),
        );
        break;
      default:
        debugPrint('[QuickActionsService] Unknown shortcut: $shortcutType');
    }
  }
}
