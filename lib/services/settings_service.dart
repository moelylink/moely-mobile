import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../utils/cache_helper.dart';

enum AppFontMode {
  noto, // 默认 (思源黑体 Noto Sans SC)
  system, // 系统字体
  custom, // 自定义导入字体
}

class AppSettings extends ChangeNotifier {
  static final AppSettings instance = AppSettings._();
  AppSettings._();

  ThemeMode _themeMode = ThemeMode.system;
  Color _themeColor = const Color(0xFF8B5CF6); // Royal Purple default
  Color _customColor = const Color(0xFF3B82F6); // Vibrant Blue default custom
  AppFontMode _fontMode = AppFontMode.noto; // 默认使用打包的思源黑体
  String? _customFontPath;
  String? _customFontName;
  String? _activeCustomFamily;
  bool _enableTranslation = true;
  String _translationLanguage = 'zh-CN';
  String _translationEngine = 'google'; // 'google', 'microsoft' or 'reverso'
  bool _showJumpConfirmation = true;
  bool _browseInApp = true;
  String _downloadPath = '';
  bool _backgroundDownloadImages = false;
  bool _enableOverscrollRandom = true;
  bool _enableDetailGestures = true;
  bool _enableInfiniteScroll = false;
  bool _showGridImageInfo = true;
  bool _autoCheckUpdate = true;
  bool _debugMode = false;
  bool _hasSeenOnboarding = false;
  bool _hasSeenFeatureIntro = false;
  String _lastSeenNoticeHash = '';
  String _pendingAuthState = '';
  int _pendingAuthStateAt = 0;
  int _maxCacheSizeIndex = 4; // 0: 自动, 1: 2GB, 2: 5GB, 3: 10GB, 4: 无限制
  int _autoClearDaysIndex = 4; // 0: 7天, 1: 14天, 2: 30天, 3: 90天, 4: 不清理
  int _startupTabIndex = 0; // 0: 最新, 1: 探索, 2: 随机

  ThemeMode get themeMode => _themeMode;
  Color get themeColor => _themeColor;
  Color get customColor => _customColor;
  AppFontMode get fontMode => _fontMode;
  String? get customFontName => _customFontName;
  String? get customFontPath => _customFontPath;
  String? get customFontFamily => _activeCustomFamily;
  bool get hasCustomFont => _customFontPath != null && File(_customFontPath!).existsSync();

  String? get currentFontFamily {
    switch (_fontMode) {
      case AppFontMode.noto:
        return 'NotoSansSC';
      case AppFontMode.system:
        return null;
      case AppFontMode.custom:
        return _activeCustomFamily ?? 'NotoSansSC';
    }
  }

  String get fontModeDescription {
    switch (_fontMode) {
      case AppFontMode.noto:
        return '默认 (思源黑体 Noto Sans SC)';
      case AppFontMode.system:
        return '系统字体';
      case AppFontMode.custom:
        return _customFontName != null ? '自定义 ($_customFontName)' : '自定义字体';
    }
  }
  bool get enableTranslation => _enableTranslation;
  String get translationLanguage => _translationLanguage;
  String get translationEngine => _translationEngine;
  bool get showJumpConfirmation => _showJumpConfirmation;
  bool get browseInApp => _browseInApp;
  String get downloadPath => _downloadPath;
  bool get backgroundDownloadImages => _backgroundDownloadImages;
  bool get enableOverscrollRandom => _enableOverscrollRandom;
  bool get enableDetailGestures => _enableDetailGestures;
  bool get enableInfiniteScroll => _enableInfiniteScroll;
  bool get showGridImageInfo => _showGridImageInfo;
  bool get autoCheckUpdate => _autoCheckUpdate;
  bool get debugMode => _debugMode;
  bool get hasSeenOnboarding => _hasSeenOnboarding;
  bool get hasSeenFeatureIntro => _hasSeenFeatureIntro;
  String get lastSeenNoticeHash => _lastSeenNoticeHash;
  String get pendingAuthState => _pendingAuthState;
  int get pendingAuthStateAt => _pendingAuthStateAt;
  int get maxCacheSizeIndex => _maxCacheSizeIndex;
  int get autoClearDaysIndex => _autoClearDaysIndex;
  int get startupTabIndex => _startupTabIndex;

  /// Initialize and load settings from disk
  Future<void> init() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final newDir = Directory('${supportDir.path}/settings');
      if (!newDir.existsSync()) {
        newDir.createSync(recursive: true);
      }
      final file = File('${newDir.path}/app_settings.json');

      // Seamless migration from old path (docDir/app_settings.json)
      final docDir = await getApplicationDocumentsDirectory();
      final oldFile = File('${docDir.path}/app_settings.json');
      if (oldFile.existsSync() && !file.existsSync()) {
        try {
          oldFile.copySync(file.path);
          oldFile.deleteSync();
        } catch (_) {}
      }

      if (file.existsSync()) {
        final data = jsonDecode(file.readAsStringSync());
        if (data['themeMode'] != null) {
          _themeMode = ThemeMode.values[data['themeMode']];
        }
        if (data['themeColor'] != null) {
          _themeColor = Color(data['themeColor']);
        }
        if (data['customColor'] != null) {
          _customColor = Color(data['customColor']);
        }
        if (data['enableTranslation'] != null) {
          _enableTranslation = data['enableTranslation'];
        }
        if (data['translationLanguage'] != null) {
          _translationLanguage = data['translationLanguage'];
        }
        if (data['translationEngine'] != null) {
          _translationEngine = data['translationEngine'];
        }
        if (data['showJumpConfirmation'] != null) {
          _showJumpConfirmation = data['showJumpConfirmation'];
        }
        if (data['browseInApp'] != null) {
          _browseInApp = data['browseInApp'];
        }
        if (data['downloadPath'] != null) {
          _downloadPath = data['downloadPath'];
        }
        if (data['backgroundDownloadImages'] != null) {
          _backgroundDownloadImages = data['backgroundDownloadImages'] == true;
        }
        if (data['enableOverscrollRandom'] != null) {
          _enableOverscrollRandom = data['enableOverscrollRandom'];
        }
        if (data['enableDetailGestures'] != null) {
          _enableDetailGestures = data['enableDetailGestures'] == true;
        } else if (data['enableDetailSwipeGestures'] != null ||
            data['enableDetailDoubleTapFavorite'] != null) {
          _enableDetailGestures =
              (data['enableDetailSwipeGestures'] ?? true) == true ||
              (data['enableDetailDoubleTapFavorite'] ?? true) == true;
        }
        if (data['enableInfiniteScroll'] != null) {
          _enableInfiniteScroll = data['enableInfiniteScroll'];
        }
        if (data['showGridImageInfo'] != null) {
          _showGridImageInfo = data['showGridImageInfo'];
        }
        if (data['autoCheckUpdate'] != null) {
          _autoCheckUpdate = data['autoCheckUpdate'];
        }
        if (data['debugMode'] != null) {
          _debugMode = data['debugMode'];
        }
        if (data['hasSeenOnboarding'] != null) {
          _hasSeenOnboarding = data['hasSeenOnboarding'];
        }
        if (data['hasSeenFeatureIntro'] != null) {
          _hasSeenFeatureIntro = data['hasSeenFeatureIntro'] == true;
        } else if (_hasSeenOnboarding) {
          _hasSeenFeatureIntro = true;
        }
        if (data['lastSeenNoticeHash'] != null) {
          _lastSeenNoticeHash = data['lastSeenNoticeHash'];
        }
        if (data['pendingAuthState'] != null) {
          _pendingAuthState = data['pendingAuthState'];
        }
        if (data['pendingAuthStateAt'] != null && data['pendingAuthStateAt'] is int) {
          _pendingAuthStateAt = data['pendingAuthStateAt'];
        }
        if (data['maxCacheSizeIndex'] != null) {
          _maxCacheSizeIndex = data['maxCacheSizeIndex'];
        }
        if (data['autoClearDaysIndex'] != null) {
          _autoClearDaysIndex = data['autoClearDaysIndex'];
        }
        if (data['startupTabIndex'] != null && data['startupTabIndex'] is int) {
          final int idx = data['startupTabIndex'];
          if (idx >= 0 && idx <= 2) {
            _startupTabIndex = idx;
          }
        }
        if (data['fontMode'] != null && data['fontMode'] is int) {
          final int modeIndex = data['fontMode'];
          if (modeIndex >= 0 && modeIndex < AppFontMode.values.length) {
            _fontMode = AppFontMode.values[modeIndex];
          }
        }
        if (data['customFontPath'] != null) {
          _customFontPath = data['customFontPath'];
        }
        if (data['customFontName'] != null) {
          _customFontName = data['customFontName'];
        }

        if (_customFontPath != null && File(_customFontPath!).existsSync()) {
          final loaded = await _loadCustomFontFromFile(_customFontPath!);
          if (!loaded && _fontMode == AppFontMode.custom) {
            _fontMode = AppFontMode.noto;
          }
        } else if (_fontMode == AppFontMode.custom) {
          _fontMode = AppFontMode.noto;
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  /// 动态从本地字体文件加载字体并注入 Flutter 运行时
  Future<bool> _loadCustomFontFromFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      final newFamily = 'CustomAppFont_${DateTime.now().millisecondsSinceEpoch}';
      final fontLoader = FontLoader(newFamily);
      fontLoader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
      await fontLoader.load();
      _activeCustomFamily = newFamily;
      return true;
    } catch (e) {
      debugPrint('加载自定义字体失败: $e');
      return false;
    }
  }

  /// Save current settings to disk
  Future<void> save() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final newDir = Directory('${supportDir.path}/settings');
      if (!newDir.existsSync()) {
        newDir.createSync(recursive: true);
      }
      final file = File('${newDir.path}/app_settings.json');
      final data = {
        'themeMode': _themeMode.index,
        'themeColor': _themeColor.toARGB32(),
        'customColor': _customColor.toARGB32(),
        'fontMode': _fontMode.index,
        'customFontPath': _customFontPath,
        'customFontName': _customFontName,
        'enableTranslation': _enableTranslation,
        'translationLanguage': _translationLanguage,
        'translationEngine': _translationEngine,
        'showJumpConfirmation': _showJumpConfirmation,
        'browseInApp': _browseInApp,
        'downloadPath': _downloadPath,
        'backgroundDownloadImages': _backgroundDownloadImages,
        'enableOverscrollRandom': _enableOverscrollRandom,
        'enableDetailGestures': _enableDetailGestures,
        'enableInfiniteScroll': _enableInfiniteScroll,
        'showGridImageInfo': _showGridImageInfo,
        'autoCheckUpdate': _autoCheckUpdate,
        'debugMode': _debugMode,
        'hasSeenOnboarding': _hasSeenOnboarding,
        'hasSeenFeatureIntro': _hasSeenFeatureIntro,
        'lastSeenNoticeHash': _lastSeenNoticeHash,
        'pendingAuthState': _pendingAuthState,
        'pendingAuthStateAt': _pendingAuthStateAt,
        'maxCacheSizeIndex': _maxCacheSizeIndex,
        'autoClearDaysIndex': _autoClearDaysIndex,
        'startupTabIndex': _startupTabIndex,
      };
      file.writeAsStringSync(jsonEncode(data));
    } catch (_) {}
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    save();
    notifyListeners();
  }

  void setThemeColor(Color color) {
    _themeColor = color;
    save();
    notifyListeners();
  }

  void setCustomColor(Color color) {
    _customColor = color;
    save();
    notifyListeners();
  }

  void setFontMode(AppFontMode mode) {
    if (mode == AppFontMode.custom && !hasCustomFont) return;
    _fontMode = mode;
    save();
    notifyListeners();
  }

  Future<bool> importCustomFont(String sourcePath, String originalName, {bool applyImmediately = true}) async {
    try {
      final sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) return false;

      final isOtf = sourcePath.toLowerCase().endsWith('.otf');
      final ext = isOtf ? 'otf' : 'ttf';

      final supportDir = await getApplicationSupportDirectory();
      final fontDir = Directory('${supportDir.path}/settings/fonts');
      if (!fontDir.existsSync()) {
        fontDir.createSync(recursive: true);
      }
      final targetPath = '${fontDir.path}/custom_font.$ext';

      // 覆盖写入目标文件
      await sourceFile.copy(targetPath);

      final success = await _loadCustomFontFromFile(targetPath);
      if (!success) {
        return false;
      }

      _customFontPath = targetPath;
      _customFontName = originalName;
      if (applyImmediately) {
        _fontMode = AppFontMode.custom;
      }
      save();
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('导入字体出错: $e');
      return false;
    }
  }

  Future<void> removeCustomFont() async {
    _customFontName = null;
    _customFontPath = null;
    _activeCustomFamily = null;
    if (_fontMode == AppFontMode.custom) {
      _fontMode = AppFontMode.noto;
    }
    save();
    notifyListeners();
  }

  void setEnableTranslation(bool enable) {
    _enableTranslation = enable;
    save();
    notifyListeners();
  }

  void setTranslationLanguage(String lang) {
    _translationLanguage = lang;
    save();
    notifyListeners();
  }

  void setTranslationEngine(String engine) {
    _translationEngine = engine;
    save();
    notifyListeners();
  }

  void setShowJumpConfirmation(bool show) {
    _showJumpConfirmation = show;
    save();
    notifyListeners();
  }

  void setBrowseInApp(bool browse) {
    _browseInApp = browse;
    save();
    notifyListeners();
  }

  void setDownloadPath(String path) {
    _downloadPath = path;
    save();
    notifyListeners();
  }

  void setBackgroundDownloadImages(bool enabled) {
    _backgroundDownloadImages = enabled;
    save();
    notifyListeners();
  }

  void setEnableOverscrollRandom(bool enable) {
    _enableOverscrollRandom = enable;
    save();
    notifyListeners();
  }

  void setEnableDetailGestures(bool enable) {
    _enableDetailGestures = enable;
    save();
    notifyListeners();
  }

  void setEnableInfiniteScroll(bool enable) {
    _enableInfiniteScroll = enable;
    save();
    notifyListeners();
  }

  void setShowGridImageInfo(bool show) {
    _showGridImageInfo = show;
    save();
    notifyListeners();
  }

  void setAutoCheckUpdate(bool check) {
    _autoCheckUpdate = check;
    save();
    notifyListeners();
  }

  void setDebugMode(bool debug) {
    _debugMode = debug;
    save();
    notifyListeners();
  }

  void setHasSeenOnboarding(bool seen) {
    _hasSeenOnboarding = seen;
    save();
    notifyListeners();
  }

  void setHasSeenFeatureIntro(bool seen) {
    if (_hasSeenFeatureIntro == seen) return;
    _hasSeenFeatureIntro = seen;
    save();
  }

  void setLastSeenNoticeHash(String hash) {
    _lastSeenNoticeHash = hash;
    save();
  }

  void setPendingAuthState(String state, int timestampMs) {
    _pendingAuthState = state;
    _pendingAuthStateAt = timestampMs;
    save();
  }

  void clearPendingAuthState() {
    if (_pendingAuthState.isEmpty && _pendingAuthStateAt == 0) return;
    _pendingAuthState = '';
    _pendingAuthStateAt = 0;
    save();
  }

  void setMaxCacheSizeIndex(int index) {
    _maxCacheSizeIndex = index;
    save();
    notifyListeners();
  }

  void setAutoClearDaysIndex(int index) {
    _autoClearDaysIndex = index;
    save();
    notifyListeners();
  }

  void setStartupTabIndex(int index) {
    final safeIndex = index.clamp(0, 2);
    if (_startupTabIndex == safeIndex) return;
    _startupTabIndex = safeIndex;
    save();
    notifyListeners();
  }

  /// 计算当前的实际字节限制 (若为无限制则返回 -1)
  Future<int> getEffectiveMaxCacheSizeBytes() async {
    if (_maxCacheSizeIndex == 4) return -1; // 无限制
    if (_maxCacheSizeIndex == 1) return 2 * 1024 * 1024 * 1024;
    if (_maxCacheSizeIndex == 2) return 5 * 1024 * 1024 * 1024;
    if (_maxCacheSizeIndex == 3) return 10 * 1024 * 1024 * 1024;

    // 0: 自动计算 (剩余空间 5% 向下取整到 1GB 整数，clamp 在 [1, 15] GB)
    final storageInfo = await CacheHelper.getSystemStorageInfo();
    final freeBytes = storageInfo['freeSpace'] ?? (150 * 1024 * 1024 * 1024);
    final freeGB = freeBytes / (1024 * 1024 * 1024);
    int calculatedGB = (freeGB * 0.05).floor();
    int targetGB = calculatedGB.clamp(1, 15);
    return targetGB * 1024 * 1024 * 1024;
  }

  /// 获取设定的天数阈值 (若为不清理则返回 null)
  int? getEffectiveClearDays() {
    if (_autoClearDaysIndex == 0) return 7;
    if (_autoClearDaysIndex == 1) return 14;
    if (_autoClearDaysIndex == 2) return 30;
    if (_autoClearDaysIndex == 3) return 90;
    return null; // 4: 不清理
  }
}
