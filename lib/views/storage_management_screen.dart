import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../utils/cache_helper.dart';
import '../utils/download_helper.dart';
import '../services/settings_service.dart';
import 'package:open_filex/open_filex.dart';
import '../utils/toast_helper.dart';
import '../services/url_handler_service.dart';
import 'latest_tab.dart';
import 'image_detail_screen.dart';
import '../widgets/moely_error_widget.dart';

// Helper to interpolate double values smoothly
double lerpDouble(double start, double end, double t) {
  return start + (end - start) * t;
}

// ==========================================
// 1. 缓存管理内页 (Telegram 极简设计)
// ==========================================
class CacheManagementScreen extends StatefulWidget {
  const CacheManagementScreen({super.key});

  @override
  State<CacheManagementScreen> createState() => _CacheManagementScreenState();
}

class _CacheManagementScreenState extends State<CacheManagementScreen>
    with TickerProviderStateMixin {
  int _imagesSize = 0;
  int _detailsSize = 0; // Combined details_cache + index_cache
  int _favoritesSize = 0;
  int _webviewSize = 0;
  int _codeCacheSize = 0;
  int _tempResourcesSize = 0;
  int _otherSize = 0;
  int _systemTotalSpace = 0;
  int _systemFreeSpace = 0;
  bool _isLoading = true;
  bool _hasError = false;
  bool _isOtherExpanded = false;

  // Selected categories to clear
  final Map<String, bool> _selected = {
    'images': true,
    'details': true, // 图片信息 (合并详情与列表索引)
    'favorites': false, // 默认不勾选图片收藏，保护用户资产
    'webview': true,
    'other': true,
    'code_cache': false, // 着色器与编译缓存，默认不勾选以保护性能
    'temp_resources': true,
  };

  late AnimationController _initialScaleController;
  late Animation<double> _chartScaleAnimation;

  // Animation controller for smooth segment value transitions
  late AnimationController _chartValuesController;

  double _oldImagesVal = 0.0;
  double _targetImagesVal = 0.0;

  double _oldDetailsVal = 0.0;
  double _targetDetailsVal = 0.0;

  double _oldFavoritesVal = 0.0;
  double _targetFavoritesVal = 0.0;

  double _oldWebviewVal = 0.0;
  double _targetWebviewVal = 0.0;

  double _oldOtherVal = 0.0;
  double _targetOtherVal = 0.0;

  double _oldCodeCacheVal = 0.0;
  double _targetCodeCacheVal = 0.0;

  double _oldTempResourcesVal = 0.0;
  double _targetTempResourcesVal = 0.0;

  @override
  void initState() {
    super.initState();

    _initialScaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _chartScaleAnimation = CurvedAnimation(
      parent: _initialScaleController,
      curve: Curves.easeOutBack,
    );

    _chartValuesController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );

    _loadSizes(isInitial: true);
  }

  @override
  void dispose() {
    _initialScaleController.dispose();
    _chartValuesController.dispose();
    super.dispose();
  }

  Future<void> _loadSizes({bool isInitial = false}) async {
    if (isInitial) {
      setState(() {
        _isLoading = true;
        _hasError = false;
      });
    }

    try {
      final docDir = await getApplicationDocumentsDirectory();
      final supportDir = await getApplicationSupportDirectory();
      final tempDir = await getTemporaryDirectory();
      final parentDir = tempDir.parent;

      final imgDir = await CacheHelper.getImagesCacheDir();
      final detDirs = [
        Directory('${supportDir.path}/details_cache'),
        Directory('${tempDir.path}/details_cache'),
        Directory('${docDir.path}/details_cache'),
      ];
      final idxDirs = [
        Directory('${supportDir.path}/index_cache'),
        Directory('${tempDir.path}/index_cache'),
        Directory('${docDir.path}/index_cache'),
      ];
      final favDir = await CacheHelper.getFavoritesCacheDir();
      final webDir = await CacheHelper.getWebViewCacheDir();

      final imgS = await CacheHelper.getDirSize(imgDir);
      int detS = 0;
      for (final d in detDirs) {
        detS += await CacheHelper.getDirSize(d);
      }
      int idxS = 0;
      for (final d in idxDirs) {
        idxS += await CacheHelper.getDirSize(d);
      }
      final favS = await CacheHelper.getDirSize(favDir);
      final webS = await CacheHelper.getDirSize(webDir);

      // 1. Scan code_cache (Android V8 compilation shader & bytecode cache)
      int codeCacheS = 0;
      final codeCacheDir = Directory('${parentDir.path}/code_cache');
      if (codeCacheDir.existsSync()) {
        codeCacheS = await CacheHelper.getDirSize(codeCacheDir);
      }

      // 2. Scan the rest of tempDir (excluding libCachedImageData and WebView)
      int restTempS = 0;
      if (tempDir.existsSync()) {
        try {
          final List<FileSystemEntity> files = tempDir.listSync(
            recursive: true,
          );
          for (final FileSystemEntity file in files) {
            if (file is File) {
              final path = file.path;
              if (path.contains('libCachedImageData') ||
                  path.contains('WebView') ||
                  path.contains('app_webview') ||
                  path.contains('details_cache') ||
                  path.contains('index_cache')) {
                continue;
              }
              restTempS += file.lengthSync();
            }
          }
        } catch (_) {}
      }

      final excludedFolders = [
        imgDir.path,
        ...detDirs.map((d) => d.path),
        ...idxDirs.map((d) => d.path),
        favDir.path,
        '${supportDir.path}/settings',
        '${supportDir.path}/MoelyDownloads',
        '${docDir.path}/MoelyDownloads',
      ];
      final customDownloadPath = AppSettings.instance.downloadPath;
      if (customDownloadPath.isNotEmpty) {
        excludedFolders.add(customDownloadPath);
      }

      int tempResourcesS = restTempS;

      void calculateOtherCacheSize(Directory dir) {
        if (!dir.existsSync()) return;
        try {
          final list = dir.listSync(recursive: true);
          for (final entity in list) {
            if (entity is File) {
              final path = entity.path;

              // Check if file is in any excluded folders
              bool isExcluded = false;
              for (final folder in excludedFolders) {
                if (path.startsWith(folder)) {
                  isExcluded = true;
                  break;
                }
              }
              if (isExcluded) continue;

              // Also exclude app_settings.json in docDir root (for backward compatible/migrating states)
              final name = p.basename(path);
              if (name == 'app_settings.json') {
                continue;
              }

              // Exclude SQLite databases
              final ext = p.extension(path).toLowerCase();
              if (ext == '.db' || ext == '.db-shm' || ext == '.db-wal') {
                continue;
              }

              // Otherwise, it is a miscellaneous cache file
              tempResourcesS += entity.lengthSync();
            }
          }
        } catch (_) {}
      }

      calculateOtherCacheSize(docDir);
      calculateOtherCacheSize(supportDir);

      int otherS = codeCacheS + tempResourcesS;

      final sysSpace = await CacheHelper.getSystemStorageInfo();
      final systemTotal = sysSpace['totalSpace'] ?? (256 * 1024 * 1024 * 1024);
      final systemFree = sysSpace['freeSpace'] ?? (150 * 1024 * 1024 * 1024);

      if (mounted) {
        setState(() {
          // Capture current animated position as the start of the next animation if not initial
          if (!isInitial) {
            final progress = _chartValuesController.value;
            _captureOldAnimatedValues(progress);
          }

          _imagesSize = imgS;
          final combinedDetailsS = detS + idxS;
          _detailsSize = combinedDetailsS;
          _favoritesSize = favS;
          _webviewSize = webS;
          _codeCacheSize = codeCacheS;
          _tempResourcesSize = tempResourcesS;
          _otherSize = otherS;
          _systemTotalSpace = systemTotal;
          _systemFreeSpace = systemFree;
          _isLoading = false;
          _hasError = false;

          _updateTargetValues();

          if (isInitial) {
            _oldImagesVal = _targetImagesVal;
            _oldDetailsVal = _targetDetailsVal;
            _oldFavoritesVal = _targetFavoritesVal;
            _oldWebviewVal = _targetWebviewVal;
            _oldOtherVal = _targetOtherVal;
            _oldCodeCacheVal = _targetCodeCacheVal;
            _oldTempResourcesVal = _targetTempResourcesVal;
          }
        });

        if (isInitial) {
          _initialScaleController.forward(from: 0.0);
          _chartValuesController.forward(from: 1.0);
        } else {
          _chartValuesController.forward(from: 0.0);
        }
      }
    } catch (e) {
      debugPrint('Load sizes error: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  void _updateTargetValues() {
    _targetImagesVal = _selected['images'] == true
        ? _imagesSize.toDouble()
        : 0.0;
    _targetDetailsVal = _selected['details'] == true
        ? _detailsSize.toDouble()
        : 0.0;
    _targetFavoritesVal = _selected['favorites'] == true
        ? _favoritesSize.toDouble()
        : 0.0;
    _targetWebviewVal = _selected['webview'] == true
        ? _webviewSize.toDouble()
        : 0.0;

    if (_isOtherExpanded) {
      _targetOtherVal = 0.0;
      _targetCodeCacheVal = _selected['code_cache'] == true
          ? _codeCacheSize.toDouble()
          : 0.0;
      _targetTempResourcesVal = _selected['temp_resources'] == true
          ? _tempResourcesSize.toDouble()
          : 0.0;
    } else {
      _targetOtherVal = _selected['other'] == true
          ? _otherSize.toDouble()
          : 0.0;
      _targetCodeCacheVal = 0.0;
      _targetTempResourcesVal = 0.0;
    }
  }

  void _captureOldAnimatedValues(double progress) {
    _oldImagesVal = lerpDouble(_oldImagesVal, _targetImagesVal, progress);
    _oldDetailsVal = lerpDouble(_oldDetailsVal, _targetDetailsVal, progress);
    _oldFavoritesVal = lerpDouble(
      _oldFavoritesVal,
      _targetFavoritesVal,
      progress,
    );
    _oldWebviewVal = lerpDouble(_oldWebviewVal, _targetWebviewVal, progress);
    _oldOtherVal = lerpDouble(_oldOtherVal, _targetOtherVal, progress);
    _oldCodeCacheVal = lerpDouble(
      _oldCodeCacheVal,
      _targetCodeCacheVal,
      progress,
    );
    _oldTempResourcesVal = lerpDouble(
      _oldTempResourcesVal,
      _targetTempResourcesVal,
      progress,
    );
  }

  void _toggleCategory(String key) {
    setState(() {
      final isChecked = !(_selected[key] ?? false);
      _selected[key] = isChecked;

      if (key == 'other') {
        _selected['code_cache'] = isChecked;
        _selected['temp_resources'] = isChecked;
      } else if (key == 'code_cache' || key == 'temp_resources') {
        _selected['other'] =
            (_selected['code_cache'] == true ||
            _selected['temp_resources'] == true);
      }

      final progress = _chartValuesController.value;
      _captureOldAnimatedValues(progress);
      _updateTargetValues();

      _chartValuesController.forward(from: 0.0);
    });
  }

  void _toggleOtherExpanded() {
    setState(() {
      _isOtherExpanded = !_isOtherExpanded;

      final progress = _chartValuesController.value;
      _captureOldAnimatedValues(progress);
      _updateTargetValues();

      _chartValuesController.forward(from: 0.0);
    });
  }

  Future<void> _clearCodeCache() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final codeCacheDir = Directory('${tempDir.parent.path}/code_cache');
      if (codeCacheDir.existsSync()) {
        final List<FileSystemEntity> files = codeCacheDir.listSync(
          recursive: true,
        );
        for (final file in files) {
          if (file is File) {
            try {
              file.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _clearTempResourcesCache() async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final supportDir = await getApplicationSupportDirectory();
      final tempDir = await getTemporaryDirectory();

      final detDirs = [
        Directory('${supportDir.path}/details_cache'),
        Directory('${tempDir.path}/details_cache'),
        Directory('${docDir.path}/details_cache'),
      ];
      final idxDirs = [
        Directory('${supportDir.path}/index_cache'),
        Directory('${tempDir.path}/index_cache'),
        Directory('${docDir.path}/index_cache'),
      ];
      final favDir = await CacheHelper.getFavoritesCacheDir();
      final imgDir = await CacheHelper.getImagesCacheDir();

      final excludedFolders = [
        imgDir.path,
        ...detDirs.map((d) => d.path),
        ...idxDirs.map((d) => d.path),
        favDir.path,
        '${supportDir.path}/settings',
        '${supportDir.path}/MoelyDownloads',
        '${docDir.path}/MoelyDownloads',
      ];
      final customDownloadPath = AppSettings.instance.downloadPath;
      if (customDownloadPath.isNotEmpty) {
        excludedFolders.add(customDownloadPath);
      }

      void clearOtherCacheFiles(Directory dir) {
        if (!dir.existsSync()) return;
        try {
          final List<FileSystemEntity> files = dir.listSync(recursive: true);
          for (final file in files) {
            if (file is File) {
              final path = file.path;

              bool isExcluded = false;
              for (final folder in excludedFolders) {
                if (path.startsWith(folder)) {
                  isExcluded = true;
                  break;
                }
              }
              if (isExcluded) continue;

              final name = p.basename(path);
              if (name == 'app_settings.json') {
                continue;
              }

              final ext = p.extension(path).toLowerCase();
              if (ext == '.db' || ext == '.db-shm' || ext == '.db-wal') {
                continue;
              }

              try {
                file.deleteSync();
              } catch (_) {}
            }
          }
        } catch (_) {}
      }

      clearOtherCacheFiles(docDir);
      clearOtherCacheFiles(supportDir);

      if (tempDir.existsSync()) {
        try {
          final List<FileSystemEntity> files = tempDir.listSync(
            recursive: true,
          );
          for (final file in files) {
            if (file is File) {
              final path = file.path;
              if (path.contains('libCachedImageData') ||
                  path.contains('WebView') ||
                  path.contains('app_webview')) {
                continue;
              }
              try {
                file.deleteSync();
              } catch (_) {}
            }
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _clearOtherCaches() async {
    await _clearCodeCache();
    await _clearTempResourcesCache();
  }

  Future<void> _clearSelected() async {
    // Show loading dialog with spinner
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 24.0,
          vertical: 24.0,
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.85,
          child: const Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 20),
              Expanded(
                child: Text(
                  '正在清理并重新扫描缓存...',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final startTime = DateTime.now().millisecondsSinceEpoch;

    if (_selected['images'] == true) {
      await CacheHelper.clearAllImageCaches();
    }
    if (_selected['details'] == true) {
      // 1. Reset in-memory cache FIRST to block any background write-back from restoring stale data
      ImageDetailScreen.clearGlobalIndexList();

      // 2. Clear details_cache and index_cache across all system base directories
      try {
        await CacheHelper.clearAllDetailsCache();
        await CacheHelper.clearAllIndexCache();
      } catch (_) {}
    }
    if (_selected['favorites'] == true) {
      await CacheHelper.clearAllFavoritesCache();
    }
    if (_selected['webview'] == true) {
      await CacheHelper.clearAllWebViewCaches();
    }
    if (!_isOtherExpanded && _selected['other'] == true) {
      await _clearOtherCaches();
    } else {
      if (_selected['code_cache'] == true) {
        await _clearCodeCache();
      }
      if (_selected['temp_resources'] == true) {
        await _clearTempResourcesCache();
      }
    }

    // Re-scan disk sizes to reflect actual post-cleared numbers instead of assuming zero!
    await _loadSizes(isInitial: false);

    // Enforce smooth minimum display duration (at least 600ms) so loading spinner is comfortably visible without flashing
    final elapsed = DateTime.now().millisecondsSinceEpoch - startTime;
    if (elapsed < 600) {
      await Future.delayed(Duration(milliseconds: 600 - elapsed));
    }

    if (mounted) {
      Navigator.pop(context); // Close dialog
      final rootContext =
          UrlHandlerService.navigatorKey.currentContext ?? context;
      ToastHelper.show(
        rootContext,
        '清理完成！已重新扫描更新剩余空间。',
        type: ToastType.success,
      );

      // Trigger reload of Home/LatestTab if alive
      try {
        LatestTab.latestTabKey.currentState?.jumpToPage(1);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final int totalSize =
        _imagesSize + _detailsSize + _favoritesSize + _webviewSize + _otherSize;

    // Proportional flex calculation for actual system storage
    final double moelyPct = _systemTotalSpace > 0
        ? (totalSize / _systemTotalSpace * 100)
        : 0.0;

    int moelyFlex = 0;
    int freeFlex = 0;
    int otherFlex = 0;

    if (_systemTotalSpace > 0) {
      final double moelyRatio = totalSize / _systemTotalSpace;
      final double freeRatio = _systemFreeSpace / _systemTotalSpace;

      moelyFlex = (moelyRatio * 1000).round();
      freeFlex = (freeRatio * 1000).round();

      if (totalSize > 0 && moelyFlex == 0) {
        moelyFlex = 1;
      }

      otherFlex = 1000 - moelyFlex - freeFlex;
      if (otherFlex < 0) {
        otherFlex = 0;
        freeFlex = 1000 - moelyFlex;
      }
    } else {
      moelyFlex = 12;
      otherFlex = 58;
      freeFlex = 30;
    }

    // Sum of selected items (for dynamic button display)
    int selectedSize = 0;
    if (_selected['images'] == true) selectedSize += _imagesSize;
    if (_selected['details'] == true) selectedSize += _detailsSize;
    if (_selected['favorites'] == true) selectedSize += _favoritesSize;
    if (_selected['webview'] == true) selectedSize += _webviewSize;
    if (_isOtherExpanded) {
      if (_selected['code_cache'] == true) selectedSize += _codeCacheSize;
      if (_selected['temp_resources'] == true)
        selectedSize += _tempResourcesSize;
    } else {
      if (_selected['other'] == true) selectedSize += _otherSize;
    }

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: theme.colorScheme.onSurface,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: Icon(
              Icons.refresh_rounded,
              color: theme.colorScheme.onSurface,
            ),
            onPressed: () => _loadSizes(isInitial: false),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? MoelyErrorWidget(
              message: '存储信息计算失败',
              icon: Icons.sd_card_alert_rounded,
              onRetry: () => _loadSizes(isInitial: true),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  // Donut Pie Chart Container with dynamic Smooth Value Animation!
                  ScaleTransition(
                    scale: _chartScaleAnimation,
                    child: Container(
                      height: 220,
                      alignment: Alignment.center,
                      child: AnimatedBuilder(
                        animation: _chartValuesController,
                        builder: (context, child) {
                          final t = CurvedAnimation(
                            parent: _chartValuesController,
                            curve: Curves.easeInOutCubic,
                          ).value;

                          // Interpolate all sizes in real-time
                          final currentImages = lerpDouble(
                            _oldImagesVal,
                            _targetImagesVal,
                            t,
                          );
                          final currentDetails = lerpDouble(
                            _oldDetailsVal,
                            _targetDetailsVal,
                            t,
                          );
                          final currentFavorites = lerpDouble(
                            _oldFavoritesVal,
                            _targetFavoritesVal,
                            t,
                          );
                          final currentWebview = lerpDouble(
                            _oldWebviewVal,
                            _targetWebviewVal,
                            t,
                          );
                          final currentOther = lerpDouble(
                            _oldOtherVal,
                            _targetOtherVal,
                            t,
                          );
                          final currentCodeCache = lerpDouble(
                            _oldCodeCacheVal,
                            _targetCodeCacheVal,
                            t,
                          );
                          final currentTempResources = lerpDouble(
                            _oldTempResourcesVal,
                            _targetTempResourcesVal,
                            t,
                          );

                          final currentSelectedSize =
                              (currentImages +
                                      currentDetails +
                                      currentFavorites +
                                      currentWebview +
                                      currentOther +
                                      currentCodeCache +
                                      currentTempResources)
                                  .round();

                          // Format dynamic text inside the pie chart center
                          String sizeValue = "0";
                          String sizeUnit = "B";
                          if (currentSelectedSize > 0) {
                            final formatted = CacheHelper.formatSize(
                              currentSelectedSize,
                            );
                            final parts = formatted.split(" ");
                            if (parts.length >= 2) {
                              sizeValue = parts[0];
                              sizeUnit = parts[1];
                            }
                          }

                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              CustomPaint(
                                size: const Size(200, 200),
                                painter: DonutChartPainter(
                                  imagesVal: currentImages,
                                  detailsVal: currentDetails,
                                  favoritesVal: currentFavorites,
                                  webviewVal: currentWebview,
                                  otherVal: currentOther,
                                  codeCacheVal: currentCodeCache,
                                  tempResourcesVal: currentTempResources,
                                  centerBgColor: isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    sizeValue,
                                    style: const TextStyle(
                                      fontSize: 36,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -1,
                                    ),
                                  ),
                                  Text(
                                    sizeUnit,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha:0.5),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Title & Subtitle under Pie Chart
                  Center(
                    child: Text(
                      '存储使用情况',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      '萌哩已占用您设备 ${moelyPct < 0.1 ? "<0.1" : moelyPct.toStringAsFixed(1)}% 的存储空间。',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(alpha:0.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Device Storage horizontal Progress Bar
                  Center(
                    child: Container(
                      height: 6,
                      width: 200,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(alpha:0.08),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: Row(
                          children: [
                            if (moelyFlex > 0)
                              Expanded(
                                flex: moelyFlex,
                                child: Container(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            if (otherFlex > 0)
                              Expanded(
                                flex: otherFlex,
                                child: Container(
                                  color: theme.colorScheme.secondaryContainer,
                                ),
                              ),
                            if (freeFlex > 0)
                              Expanded(
                                flex: freeFlex,
                                child: Container(color: Colors.transparent),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Legend row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildLegendItem(theme, '萌哩', theme.colorScheme.primary),
                      const SizedBox(width: 16),
                      _buildLegendItem(
                        theme,
                        '其他应用',
                        theme.colorScheme.secondaryContainer,
                      ),
                      const SizedBox(width: 16),
                      _buildLegendItem(
                        theme,
                        '系统与剩余',
                        theme.colorScheme.onSurface.withValues(alpha:0.15),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Telegram-style Unified Card
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha:0.02),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        _buildCategoryRow(
                          key: 'images',
                          title: '图片文件',
                          size: _imagesSize,
                          totalSize: totalSize,
                          color: const Color(0xFF4CD0E1), // Cyan/Blue
                          theme: theme,
                        ),
                        _buildDivider(isDark),
                        _buildCategoryRow(
                          key: 'details',
                          title: '图片信息',
                          size: _detailsSize,
                          totalSize: totalSize,
                          color: const Color(0xFFAB47BC), // Purple
                          theme: theme,
                        ),
                        _buildDivider(isDark),
                        _buildCategoryRow(
                          key: 'favorites',
                          title: '图片收藏',
                          size: _favoritesSize,
                          totalSize: totalSize,
                          color: const Color(0xFFE53935), // Vibrant Red
                          theme: theme,
                        ),
                        _buildDivider(isDark),
                        _buildCategoryRow(
                          key: 'webview',
                          title: '网页缓存', // WebView Cache split out
                          size: _webviewSize,
                          totalSize: totalSize,
                          color: const Color(0xFF4CAF50), // Vibrant Green
                          theme: theme,
                        ),
                        _buildDivider(isDark),
                        _buildOtherCategoryHeaderRow(
                          title: '其他数据',
                          size: _otherSize,
                          totalSize: totalSize,
                          color: const Color(0xFFFFCA28), // Amber
                          theme: theme,
                          isDark: isDark,
                        ),
                        AnimatedCrossFade(
                          firstChild: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildSubCategoryRow(
                                key: 'code_cache',
                                title: '着色器缓存',
                                subtitle: 'V8 字节码与 GPU 着色器',
                                size: _codeCacheSize,
                                totalSize: totalSize,
                                color: const Color(0xFFEC407A), // Pink
                                theme: theme,
                                isDark: isDark,
                              ),
                              _buildSubCategoryRow(
                                key: 'temp_resources',
                                title: '临时资源文件',
                                subtitle: '系统 Temp 目录与文档杂项数据',
                                size: _tempResourcesSize,
                                totalSize: totalSize,
                                color: const Color(0xFFFF9800),
                                theme: theme,
                                isDark: isDark,
                              ),
                            ],
                          ),
                          secondChild: const SizedBox(
                            width: double.infinity,
                            height: 0,
                          ),
                          crossFadeState: _isOtherExpanded
                              ? CrossFadeState.showFirst
                              : CrossFadeState.showSecond,
                          duration: const Duration(milliseconds: 250),
                          sizeCurve: Curves.easeInOutCubic,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Capsule Clearing Button
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: selectedSize > 0 ? _clearSelected : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(26),
                        ),
                      ),
                      child: Text(
                        '清空缓存 ${CacheHelper.formatSize(selectedSize)}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Explanatory text under Capsule Clearing Button
                  Center(
                    child: Text(
                      '所有已缓存的图片文件及网页缓存数据，在您下一次浏览访问时均可从网络重新加载。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: theme.colorScheme.onSurface.withValues(alpha:0.4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 统一缓存策略合并卡片 (TG 风格)
                  _buildUnifiedCachePolicyCard(theme, isDark),

                  const SizedBox(height: 32),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildDivider(bool isDark) {
    return Divider(
      height: 1,
      thickness: 1,
      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
      indent: 56,
      endIndent: 16,
    );
  }

  Widget _buildLegendItem(ThemeData theme, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.onSurface.withValues(alpha:0.6),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryRow({
    required String key,
    required String title,
    required int size,
    required int totalSize,
    required Color color,
    required ThemeData theme,
  }) {
    final isChecked = _selected[key] ?? false;
    final percentage = totalSize > 0 ? (size / totalSize * 100).round() : 0;

    return InkWell(
      onTap: () => _toggleCategory(key),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
        child: Row(
          children: [
            // Circular Colored Checkbox Icon (Exactly like Telegram screenshot!)
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: isChecked ? color : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isChecked
                      ? color
                      : theme.colorScheme.onSurface.withValues(alpha:0.2),
                  width: 2,
                ),
              ),
              child: isChecked
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 12),

            // Title & Percentage
            Expanded(
              child: Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$percentage%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface.withValues(alpha:0.4),
                    ),
                  ),
                ],
              ),
            ),

            // Size value
            Text(
              CacheHelper.formatSize(size),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOtherCategoryHeaderRow({
    required String title,
    required int size,
    required int totalSize,
    required Color color,
    required ThemeData theme,
    required bool isDark,
  }) {
    final isChecked = _selected['other'] ?? false;
    final percentage = totalSize > 0 ? (size / totalSize * 100).round() : 0;

    return Row(
      children: [
        // Left zone: tap to toggle selection (checkbox + title + percentage)
        Expanded(
          child: InkWell(
            onTap: () => _toggleCategory('other'),
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 15, 8, 15),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: isChecked ? color : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isChecked
                            ? color
                            : theme.colorScheme.onSurface.withValues(alpha: 0.2),
                        width: 2,
                      ),
                    ),
                    child: isChecked
                        ? const Icon(Icons.check, size: 14, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$percentage%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Right zone: tap to expand/collapse (right area + size + chevron)
        Expanded(
          child: InkWell(
            onTap: _toggleOtherExpanded,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 15, 12, 15),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    CacheHelper.formatSize(size),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: AnimatedRotation(
                      turns: _isOtherExpanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 250),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubCategoryRow({
    required String key,
    required String title,
    required String subtitle,
    required int size,
    required int totalSize,
    required Color color,
    required ThemeData theme,
    required bool isDark,
  }) {
    final isChecked = _selected[key] ?? false;
    final percentage = totalSize > 0 ? (size / totalSize * 100).round() : 0;

    return InkWell(
      onTap: () => _toggleCategory(key),
      child: Container(
        padding: const EdgeInsets.only(left: 56, right: 8, top: 10, bottom: 10),
        color: isDark
            ? Colors.white.withValues(alpha:0.02)
            : Colors.black.withValues(alpha:0.015),
        child: Row(
          children: [
            // Smaller circular checkbox for sub-items
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: isChecked ? color : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isChecked
                      ? color
                      : theme.colorScheme.onSurface.withValues(alpha:0.2),
                  width: 1.5,
                ),
              ),
              child: isChecked
                  ? const Icon(Icons.check, size: 11, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 8),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$percentage%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface.withValues(alpha:0.4),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.onSurface.withValues(alpha:0.45),
                    ),
                  ),
                ],
              ),
            ),

            Text(
              CacheHelper.formatSize(size),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface.withValues(alpha:0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnifiedCachePolicyCard(ThemeData theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 22),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha:0.02),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. 缓存大小限制
              _buildCacheSizeLimitSection(theme, isDark),

              // 中间分隔线
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFF1F5F9),
                  indent: 8,
                  endIndent: 8,
                ),
              ),

              // 2. 自动清理过期缓存
              _buildAutoClearDaysSection(theme, isDark),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '当缓存超过设定限制或在此期间未曾访问时，对应的图片文件和图片信息将自动从此设备中删除，以节省磁盘空间。',
          style: TextStyle(
            fontSize: 11,
            height: 1.4,
            color: theme.colorScheme.onSurface.withValues(alpha:0.45),
          ),
        ),
      ],
    );
  }

  Widget _buildCacheSizeLimitSection(ThemeData theme, bool isDark) {
    final settings = AppSettings.instance;
    final int index = settings.maxCacheSizeIndex;

    final options = ['自动', '2 GB', '5 GB', '10 GB', '无限制'];

    String currentText = options[index];
    if (index == 0) {
      final storageInfo = _systemFreeSpace > 0
          ? _systemFreeSpace
          : 150 * 1024 * 1024 * 1024;
      final freeGB = storageInfo / (1024 * 1024 * 1024);
      final calcGB = (freeGB * 0.05).floor().clamp(1, 15);
      currentText = '自动 (约 $calcGB GB)';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '缓存大小限制',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                  fontFamily: AppSettings.instance.currentFontFamily,
                  fontFamilyFallback: const ['sans-serif'],
                ),
              ),
              Text(
                currentText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                  fontFamily: AppSettings.instance.currentFontFamily,
                  fontFamilyFallback: const ['sans-serif'],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _DiscreteSegmentSlider(
          options: options,
          selectedIndex: index,
          onChanged: (newIdx) {
            setState(() {
              settings.setMaxCacheSizeIndex(newIdx);
            });
            CacheHelper.performAutoCacheCleanup();
          },
          theme: theme,
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _buildAutoClearDaysSection(ThemeData theme, bool isDark) {
    final settings = AppSettings.instance;
    final int index = settings.autoClearDaysIndex;

    final options = ['7 天', '14 天', '30 天', '90 天', '不清理'];
    final currentText = options[index];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '自动清理过期缓存',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                  fontFamily: AppSettings.instance.currentFontFamily,
                  fontFamilyFallback: const ['sans-serif'],
                ),
              ),
              Text(
                currentText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                  fontFamily: AppSettings.instance.currentFontFamily,
                  fontFamilyFallback: const ['sans-serif'],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _DiscreteSegmentSlider(
          options: options,
          selectedIndex: index,
          onChanged: (newIdx) {
            setState(() {
              settings.setAutoClearDaysIndex(newIdx);
            });
            CacheHelper.performAutoCacheCleanup();
          },
          theme: theme,
          isDark: isDark,
        ),
      ],
    );
  }
}

class _DiscreteSegmentSlider extends StatefulWidget {
  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final ThemeData theme;
  final bool isDark;

  const _DiscreteSegmentSlider({
    required this.options,
    required this.selectedIndex,
    required this.onChanged,
    required this.theme,
    required this.isDark,
  });

  @override
  State<_DiscreteSegmentSlider> createState() => _DiscreteSegmentSliderState();
}

class _DiscreteSegmentSliderState extends State<_DiscreteSegmentSlider> {
  double? _dragValue;
  int? _lastNotifiedIndex;

  @override
  Widget build(BuildContext context) {
    final primaryColor = widget.theme.colorScheme.primary;
    final int maxIndex = widget.options.length - 1;
    final targetVal = widget.selectedIndex.toDouble().clamp(
      0.0,
      maxIndex.toDouble(),
    );
    final displayVal = _dragValue ?? targetVal;
    final activeIndex = _dragValue != null
        ? _dragValue!.round()
        : widget.selectedIndex;

    return Column(
      children: [
        SizedBox(
          height: 20,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              const margin = 4.0;
              final usableWidth = width - margin * 2;
              final count = widget.options.length;

              return Stack(
                clipBehavior: Clip.none,
                children: List.generate(count, (i) {
                  final isSelected = i == activeIndex;
                  final Color labelColor = isSelected
                      ? primaryColor
                      : widget.theme.colorScheme.onSurface.withValues(
                          alpha: 0.45,
                        );

                  Widget textWidget = AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 150),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: labelColor,
                      fontFamily: AppSettings.instance.currentFontFamily,
                      fontFamilyFallback: const ['sans-serif'],
                    ),
                    child: Text(widget.options[i]),
                  );

                  Widget interactiveChild = GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onChanged(i);
                    },
                    child: textWidget,
                  );

                  if (i == 0) {
                    // 最左侧刻度：左侧对齐，垂直居中
                    return Positioned(
                      left: margin,
                      top: 0,
                      bottom: 0,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: interactiveChild,
                      ),
                    );
                  } else if (i == count - 1) {
                    // 最右侧刻度：右侧对齐，垂直居中
                    return Positioned(
                      right: margin,
                      top: 0,
                      bottom: 0,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: interactiveChild,
                      ),
                    );
                  } else {
                    // 中间刻度：居中在离散刻度点 centerX 上，垂直居中
                    final centerX = margin + usableWidth * i / (count - 1);
                    return Positioned(
                      left: centerX,
                      top: 0,
                      bottom: 0,
                      child: FractionalTranslation(
                        translation: const Offset(-0.5, 0),
                        child: Align(
                          alignment: Alignment.center,
                          child: interactiveChild,
                        ),
                      ),
                    );
                  }
                }),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            activeTrackColor: primaryColor,
            inactiveTrackColor: widget.isDark
                ? const Color(0xFF334155)
                : widget.theme.colorScheme.onSurface.withValues(alpha: 0.12),
            thumbColor: primaryColor,
            overlayColor: primaryColor.withValues(alpha: 0.15),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14.0),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            tickMarkShape: const RoundSliderTickMarkShape(),
            activeTickMarkColor: Colors.white.withValues(alpha: 0.9),
            inactiveTickMarkColor: widget.isDark
                ? const Color(0xFF64748B)
                : widget.theme.colorScheme.onSurface.withValues(alpha: 0.25),
            trackShape: CustomMarginTrackShape(
              margin: 4.0,
              itemCount: widget.options.length,
              isDark: widget.isDark,
              primaryColor: primaryColor,
            ),
          ),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: displayVal),
            duration: _dragValue != null
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            builder: (context, animVal, child) {
              return Slider(
                value: animVal.clamp(0.0, maxIndex.toDouble()),
                min: 0,
                max: maxIndex.toDouble(),
                divisions: null,
                onChangeStart: (val) {
                  setState(() {
                    _dragValue = val;
                    _lastNotifiedIndex = val.round();
                  });
                },
                onChanged: (val) {
                  setState(() {
                    _dragValue = val;
                  });
                  final int nearest = val.round();
                  if (nearest != _lastNotifiedIndex) {
                    _lastNotifiedIndex = nearest;
                    HapticFeedback.selectionClick();
                    widget.onChanged(nearest);
                  }
                },
                onChangeEnd: (val) {
                  final int finalIndex = val.round();
                  setState(() {
                    _dragValue = null;
                  });
                  if (finalIndex != widget.selectedIndex) {
                    HapticFeedback.selectionClick();
                    widget.onChanged(finalIndex);
                  }
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class CustomMarginTrackShape extends RoundedRectSliderTrackShape {
  final double margin;
  final int itemCount;
  final bool isDark;
  final Color primaryColor;

  const CustomMarginTrackShape({
    this.margin = 4.0,
    this.itemCount = 5,
    required this.isDark,
    required this.primaryColor,
  });

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final double trackHeight = sliderTheme.trackHeight ?? 3.0;
    final double trackWidth = parentBox.size.width;
    final double trackLeft = offset.dx + margin;
    final double trackTop =
        offset.dy + (parentBox.size.height - trackHeight) / 2;

    return Rect.fromLTWH(
      trackLeft,
      trackTop,
      math.max(0.0, trackWidth - (margin * 2)),
      trackHeight,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    double additionalActiveTrackHeight = 0.0,
  }) {
    if (sliderTheme.trackHeight == null || sliderTheme.trackHeight! <= 0) {
      return;
    }

    final Rect trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );

    final Canvas canvas = context.canvas;
    final Radius trackRadius = Radius.circular(trackRect.height / 2);

    // 1. Draw Inactive Track
    final Paint inactivePaint = Paint()
      ..color = sliderTheme.inactiveTrackColor ?? Colors.grey;
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, trackRadius),
      inactivePaint,
    );

    // 2. Draw Active Track
    final Rect activeTrackRect = Rect.fromLTRB(
      trackRect.left,
      trackRect.top - (additionalActiveTrackHeight / 2),
      thumbCenter.dx.clamp(trackRect.left, trackRect.right),
      trackRect.bottom + (additionalActiveTrackHeight / 2),
    );
    final Paint activePaint = Paint()
      ..color = sliderTheme.activeTrackColor ?? primaryColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(activeTrackRect, trackRadius),
      activePaint,
    );

    // 3. Draw 5 Discrete Tick Dots (刻度小断点)
    if (itemCount > 1) {
      final double usableWidth = trackRect.width;
      final double dotRadius = 2.5;

      for (int i = 0; i < itemCount; i++) {
        final double dotX = trackRect.left + usableWidth * i / (itemCount - 1);
        final double dotY = trackRect.center.dy;

        final bool isActive = dotX <= thumbCenter.dx + 1.0;
        final Paint dotPaint = Paint()
          ..color = isActive
              ? primaryColor
              : (isDark
                    ? const Color(0xFF64748B).withValues(alpha: 0.6)
                    : Colors.black.withValues(alpha: 0.2));

        canvas.drawCircle(Offset(dotX, dotY), dotRadius, dotPaint);
      }
    }
  }
}

// ==========================================
// Donut Pie Chart Painter (Telegram Style)
// ==========================================
class DonutChartPainter extends CustomPainter {
  final double imagesVal;
  final double detailsVal;
  final double favoritesVal;
  final double webviewVal;
  final double otherVal;
  final double codeCacheVal;
  final double tempResourcesVal;
  final Color centerBgColor;

  DonutChartPainter({
    required this.imagesVal,
    required this.detailsVal,
    required this.favoritesVal,
    required this.webviewVal,
    required this.otherVal,
    required this.codeCacheVal,
    required this.tempResourcesVal,
    required this.centerBgColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double total =
        imagesVal +
        detailsVal +
        favoritesVal +
        webviewVal +
        otherVal +
        codeCacheVal +
        tempResourcesVal;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius - 15);
    const strokeWidth = 30.0;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    // Draw central black/dark backing circle
    final bgCirclePaint = Paint()
      ..color = centerBgColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius - 30, bgCirclePaint);

    if (total == 0) {
      paint.color = Colors.grey.withValues(alpha:0.15);
      canvas.drawArc(rect, 0, 2 * math.pi, false, paint);
      return;
    }

    final segments = [
      _Segment('images', imagesVal, const Color(0xFF4CD0E1)),
      _Segment('details', detailsVal, const Color(0xFFAB47BC)),
      _Segment(
        'favorites',
        favoritesVal,
        const Color(0xFFE53935),
      ), // Vibrant Red
      _Segment('webview', webviewVal, const Color(0xFF4CAF50)), // Vibrant Green
      _Segment('other', otherVal, const Color(0xFFFFCA28)), // Amber
      _Segment('code_cache', codeCacheVal, const Color(0xFFEC407A)), // Pink
      _Segment(
        'temp_resources',
        tempResourcesVal,
        const Color(0xFFFF9800),
      ), // Deep Amber / Orange
    ];

    double currentAngle = -math.pi / 2;

    // 1. Draw Arcs with separation gap
    for (final seg in segments) {
      if (seg.value <= 0) continue;
      final double sweepAngle = (seg.value / total) * 2 * math.pi;

      paint.color = seg.color;

      // Subtract a very tiny angle to leave a clean space between segments (exactly like Telegram!)
      final double gap = 0.04;
      final start = currentAngle + gap / 2;
      final sweep = sweepAngle - gap;

      if (sweep > 0) {
        canvas.drawArc(rect, start, sweep, false, paint);
      }

      currentAngle += sweepAngle;
    }

    // 2. Draw Percentage text directly inside the segments
    currentAngle = -math.pi / 2;
    for (final seg in segments) {
      if (seg.value <= 0) continue;
      final double sweepAngle = (seg.value / total) * 2 * math.pi;
      final int percentage = (seg.value / total * 100).round();

      // Only draw percentage labels inside segments that are large enough to fit them (>= 5%)
      if (percentage >= 5) {
        final double middleAngle = currentAngle + sweepAngle / 2;
        final double textRadius =
            radius - 15; // exactly in the center of the ring's stroke
        final double labelX = center.dx + textRadius * math.cos(middleAngle);
        final double labelY = center.dy + textRadius * math.sin(middleAngle);

        final textPainter = TextPainter(
          text: TextSpan(
            text: '$percentage%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        );
        textPainter.layout();

        // Center the text inside the segment
        textPainter.paint(
          canvas,
          Offset(
            labelX - textPainter.width / 2,
            labelY - textPainter.height / 2,
          ),
        );
      }

      currentAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _Segment {
  final String key;
  final double value;
  final Color color;
  _Segment(this.key, this.value, this.color);
}

// ==========================================
// 2. 下载管理器内页 (支持任务状态、暂停、继续、删除与物理删除)
// ==========================================
class DownloadManagementScreen extends StatefulWidget {
  const DownloadManagementScreen({super.key});

  @override
  State<DownloadManagementScreen> createState() =>
      _DownloadManagementScreenState();
}

class _DownloadManagementScreenState extends State<DownloadManagementScreen> {
  List<Map<String, dynamic>> _downloadedFiles = [];
  bool _isLoading = true;
  bool _sortByNewest = true;
  int _lastActiveCount = 0;
  bool _isSelectionMode = false;
  final Set<String> _selectedPaths = {};

  @override
  void initState() {
    super.initState();
    _lastActiveCount = DownloadHelper.activeTasks.length;
    DownloadHelper.addTaskListener(_onTasksChanged);
    _initAndLoad();
  }

  @override
  void dispose() {
    DownloadHelper.removeTaskListener(_onTasksChanged);
    super.dispose();
  }

  void _onTasksChanged() {
    if (!mounted) return;
    final currentCount = DownloadHelper.activeTasks.length;
    final shouldRefreshFiles = currentCount < _lastActiveCount;
    _lastActiveCount = currentCount;
    setState(() {});
    if (shouldRefreshFiles) {
      _scanDownloadedFiles();
    }
  }

  Future<void> _initAndLoad() async {
    await DownloadHelper.loadPersistedTasks();
    _lastActiveCount = DownloadHelper.activeTasks.length;
    await _scanDownloadedFiles(showLoading: true);
  }

  void _sortRecords(List<Map<String, dynamic>> records) {
    try {
      records.sort((a, b) {
        final DateTime timeA =
            DateTime.tryParse(a['downloadTime'] ?? '') ?? DateTime.now();
        final DateTime timeB =
            DateTime.tryParse(b['downloadTime'] ?? '') ?? DateTime.now();
        if (_sortByNewest) {
          return timeB.compareTo(timeA); // Descending (Newest to Oldest)
        } else {
          return timeA.compareTo(timeB); // Ascending (Oldest to Newest)
        }
      });
    } catch (_) {}
  }

  Future<void> _scanDownloadedFiles({bool showLoading = false}) async {
    if (showLoading) {
      setState(() {
        _isLoading = true;
      });
    }

    List<Map<String, dynamic>> records = [];

    try {
      records = await DownloadHelper.getRegisteredDownloads();
    } catch (e) {
      debugPrint('Failed to load registered downloads: $e');
    }

    _sortRecords(records);

    if (mounted) {
      setState(() {
        _downloadedFiles = records;
        _isLoading = false;
      });
    }
  }

  void _pauseTask(DownloadTask task) {
    DownloadHelper.pauseTask(task);
  }

  void _resumeTask(DownloadTask task) {
    DownloadHelper.resumeTask(
      task,
      onDone: () {
        if (mounted) {
          _scanDownloadedFiles();
        }
      },
    );
  }

  void _confirmDelete({
    Map<String, dynamic>? record,
    DownloadTask? activeTask,
  }) {
    bool deleteLocal = false;
    final String? path = record?['path'];
    final file = path != null ? File(path) : null;
    final filename = record != null ? record['filename'] : activeTask!.filename;
    final theme = Theme.of(context);
    final fileExists = file?.existsSync() ?? false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 24.0,
              ),
              contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
              actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
              title: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orangeAccent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    activeTask != null ? '确认取消下载' : '确认删除',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.85,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      activeTask != null
                          ? '您确定要取消此下载任务并清理未完成的缓存分片吗？'
                          : '您确定要从下载任务列表中删除此项目吗？',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      filename,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface.withValues(alpha:0.6),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (file != null && fileExists)
                      InkWell(
                        onTap: () {
                          setDialogState(() {
                            deleteLocal = !deleteLocal;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: deleteLocal,
                                onChanged: (val) {
                                  setDialogState(() {
                                    deleteLocal = val ?? false;
                                  });
                                },
                                activeColor: theme.colorScheme.primary,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '同时删除本地文件',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final rootContext =
                        UrlHandlerService.navigatorKey.currentContext ??
                        context;
                    Navigator.pop(context); // Close dialog

                    if (activeTask != null) {
                      await DownloadHelper.cancelTask(activeTask);
                      _lastActiveCount = DownloadHelper.activeTasks.length;
                    }

                    if (record != null) {
                      await DownloadHelper.unregisterDownload(record['path']);
                      if (deleteLocal && fileExists && file != null) {
                        try {
                          if (file.existsSync()) {
                            await file.delete();
                          }
                        } catch (e) {
                          debugPrint('Delete physical file failed: $e');
                        }
                      }
                    }

                    if (rootContext.mounted) {
                      ToastHelper.show(
                        rootContext,
                        activeTask != null ? '已取消下载任务' : '已成功删除下载项',
                        type: ToastType.success,
                      );
                    }

                    _scanDownloadedFiles();
                  },
                  child: Text(activeTask != null ? '确认取消' : '确认删除'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _enterSelectionMode(String path) {
    HapticFeedback.selectionClick();
    setState(() {
      _isSelectionMode = true;
      _selectedPaths.add(path);
    });
  }

  void _toggleSelection(String path) {
    setState(() {
      if (_selectedPaths.contains(path)) {
        _selectedPaths.remove(path);
      } else {
        _selectedPaths.add(path);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedPaths.length == _downloadedFiles.length) {
        _selectedPaths.clear();
      } else {
        _selectedPaths
          ..clear()
          ..addAll(
            _downloadedFiles
                .map((e) => (e['path'] ?? '') as String)
                .where((p) => p.isNotEmpty),
          );
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPaths.clear();
    });
  }

  void _confirmBatchDelete() {
    if (_selectedPaths.isEmpty) return;
    bool deleteLocal = false;
    final selectedCount = _selectedPaths.length;
    final theme = Theme.of(context);
    final selectedRecords = _downloadedFiles
        .where((r) => _selectedPaths.contains(r['path']))
        .toList();
    final hasAnyLocalFile = selectedRecords.any((r) {
      final path = r['path'] as String?;
      return path != null && File(path).existsSync();
    });

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 24.0,
              ),
              contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
              actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
              title: const Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orangeAccent,
                  ),
                  SizedBox(width: 8),
                  Text(
                    '确认批量删除',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              content: SizedBox(
                width: MediaQuery.of(dialogContext).size.width * 0.85,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('您确定要从下载任务列表中删除选中的 $selectedCount 个项目吗？'),
                    if (hasAnyLocalFile) ...[
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: () {
                          setDialogState(() {
                            deleteLocal = !deleteLocal;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: deleteLocal,
                                onChanged: (val) {
                                  setDialogState(() {
                                    deleteLocal = val ?? false;
                                  });
                                },
                                activeColor: theme.colorScheme.primary,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '同时删除本地文件',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final rootContext =
                        UrlHandlerService.navigatorKey.currentContext ??
                        context;
                    Navigator.pop(dialogContext);

                    for (final record in selectedRecords) {
                      final path = record['path'] as String?;
                      if (path == null) continue;
                      await DownloadHelper.unregisterDownload(path);
                      if (deleteLocal) {
                        try {
                          final f = File(path);
                          if (f.existsSync()) {
                            await f.delete();
                          }
                        } catch (e) {
                          debugPrint('Batch delete physical file failed: $e');
                        }
                      }
                    }

                    if (mounted) {
                      _exitSelectionMode();
                    }

                    if (rootContext.mounted) {
                      ToastHelper.show(
                        rootContext,
                        '已成功删除 $selectedCount 个下载项',
                        type: ToastType.success,
                      );
                    }

                    _scanDownloadedFiles();
                  },
                  child: const Text('确认删除'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeTasks = DownloadHelper.activeTasks;

    return PopScope(
      canPop: !_isSelectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSelectionMode) {
          _exitSelectionMode();
        }
      },
      child: Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFF8FAFC),
        appBar: AppBar(
          leading: _isSelectionMode
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: '取消选择',
                  onPressed: _exitSelectionMode,
                )
              : null,
          title: Text(
            _isSelectionMode ? '已选择 ${_selectedPaths.length} 项' : '下载管理器',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          centerTitle: true,
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: _isSelectionMode
              ? [
                  IconButton(
                    icon: Icon(
                      _selectedPaths.length == _downloadedFiles.length
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                    ),
                    tooltip: _selectedPaths.length == _downloadedFiles.length
                        ? '取消全选'
                        : '全选',
                    onPressed: _toggleSelectAll,
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.redAccent,
                    ),
                    tooltip: '删除选中',
                    onPressed:
                        _selectedPaths.isEmpty ? null : _confirmBatchDelete,
                  ),
                ]
              : [
                  IconButton(
                    icon: Icon(
                      _sortByNewest
                          ? Icons.trending_down_rounded
                          : Icons.trending_up_rounded,
                    ),
                    tooltip: _sortByNewest ? '当前排序：由新到旧' : '当前排序：由旧到新',
                    onPressed: () {
                      setState(() {
                        _sortByNewest = !_sortByNewest;
                        _sortRecords(_downloadedFiles);
                      });
                      final rootContext =
                          UrlHandlerService.navigatorKey.currentContext ??
                          context;
                      ToastHelper.show(
                        rootContext,
                        _sortByNewest ? '排序已切换：由新到旧' : '排序已切换：由旧到新',
                        type: ToastType.success,
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _scanDownloadedFiles,
                  ),
                ],
        ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : CustomScrollView(
              slivers: [
                // 1. Active Tasks Section
                if (activeTasks.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        '正在下载中的任务 (${activeTasks.length})',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final task = activeTasks[index];
                        final bool isRunning = task.status == 'running';
                        final bool isFailed = task.status == 'failed';

                        final IconData statusIcon = isRunning
                            ? Icons.cloud_download_rounded
                            : (isFailed
                                  ? Icons.error_outline_rounded
                                  : Icons.pause_circle_filled_rounded);
                        final Color statusColor = isFailed
                            ? Colors.redAccent
                            : theme.colorScheme.primary;

                        final String sizeInfo = task.totalBytes > 0
                            ? '${DownloadHelper.formatBytes(task.receivedBytes)} / ${DownloadHelper.formatBytes(task.totalBytes)}'
                            : (task.receivedBytes > 0
                                  ? DownloadHelper.formatBytes(
                                      task.receivedBytes,
                                    )
                                  : '');
                        final String statusLabel = task.status == 'pausing'
                            ? (task.resuming ? '即将继续下载' : '正在暂停…')
                            : isRunning
                            ? (sizeInfo.isNotEmpty
                                  ? '正在下载 · $sizeInfo'
                                  : '正在连接并下载中...')
                            : (isFailed
                                  ? '下载失败${task.errorMessage != null ? " · ${task.errorMessage}" : ""}'
                                  : (sizeInfo.isNotEmpty
                                        ? '已暂停 · $sizeInfo'
                                        : '已暂停'));

                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      statusIcon,
                                      color: statusColor,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            task.filename,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            statusLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isFailed
                                                  ? Colors.redAccent
                                                  : theme.colorScheme.onSurface
                                                        .withValues(alpha: 0.5),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Action controllers
                                    if (isRunning)
                                      IconButton(
                                        icon: const Icon(
                                          Icons.pause_rounded,
                                          color: Colors.blueAccent,
                                        ),
                                        tooltip: '暂停',
                                        onPressed: () => _pauseTask(task),
                                      )
                                    else
                                      IconButton(
                                        icon: Icon(
                                          isFailed
                                              ? Icons.refresh_rounded
                                              : Icons.play_arrow_rounded,
                                          color: Colors.green,
                                        ),
                                        tooltip: isFailed ? '重试' : '继续下载',
                                        onPressed: () => _resumeTask(task),
                                      ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        color: Colors.redAccent,
                                      ),
                                      tooltip: '取消下载',
                                      onPressed: () =>
                                          _confirmDelete(activeTask: task),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                // Live progress bar
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: (isRunning && task.totalBytes == 0)
                                        ? null
                                        : task.progress,
                                    minHeight: 5,
                                    backgroundColor: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.08),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    task.totalBytes > 0
                                        ? '${(task.progress * 100).toStringAsFixed(1)}%'
                                        : (task.receivedBytes > 0
                                              ? DownloadHelper.formatBytes(
                                                  task.receivedBytes,
                                                )
                                              : '准备中...'),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }, childCount: activeTasks.length),
                    ),
                  ),
                ],

                // 2. Downloaded Files List
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      '已下载的插画大图 (${_downloadedFiles.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),

                _downloadedFiles.isEmpty
                    ? const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.download_done_rounded,
                                size: 48,
                                color: Colors.grey,
                              ),
                              SizedBox(height: 12),
                              Text(
                                '暂无下载完成的插画大图',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : SliverPadding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 40),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final record = _downloadedFiles[index];
                            final String path = record['path'] ?? '';
                            final String filename = record['filename'] ?? '';
                            final int size = record['size'] ?? 0;
                            final String downloadTimeStr =
                                record['downloadTime'] ?? '';

                            final file = File(path);
                            final fileExists = file.existsSync();
                            final sizeString = fileExists
                                ? CacheHelper.formatSize(size)
                                : '文件已删除';

                            DateTime? downloadTime;
                            try {
                              if (downloadTimeStr.isNotEmpty) {
                                downloadTime = DateTime.parse(downloadTimeStr);
                              }
                            } catch (_) {}

                            final dateText = downloadTime != null
                                ? '${downloadTime.year}-${downloadTime.month.toString().padLeft(2, '0')}-${downloadTime.day.toString().padLeft(2, '0')} ${downloadTime.hour.toString().padLeft(2, '0')}:${downloadTime.minute.toString().padLeft(2, '0')}'
                                : '';

                            final isSelected = _selectedPaths.contains(path);

                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              color: isSelected
                                  ? theme.colorScheme.primaryContainer
                                        .withValues(alpha: 0.35)
                                  : null,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: _isSelectionMode
                                    ? () => _toggleSelection(path)
                                    : (fileExists
                                          ? () async {
                                              bool opened = false;
                                              try {
                                                final result =
                                                    await OpenFilex.open(
                                                      file.path,
                                                    );
                                                opened =
                                                    result.type ==
                                                    ResultType.done;
                                              } catch (e) {
                                                debugPrint(
                                                  'open_filex failed: $e',
                                                );
                                              }

                                              if (!opened && context.mounted) {
                                                final rootContext =
                                                    UrlHandlerService
                                                        .navigatorKey
                                                        .currentContext ??
                                                    context;
                                                ToastHelper.show(
                                                  rootContext,
                                                  '系统限制无法打开，已复制路径',
                                                  type: ToastType.warning,
                                                  actionLabel: '复制',
                                                  onActionTap: () {
                                                    Clipboard.setData(
                                                      ClipboardData(
                                                        text: file.path,
                                                      ),
                                                    );
                                                  },
                                                );
                                              }
                                            }
                                          : () {
                                              final rootContext =
                                                  UrlHandlerService
                                                      .navigatorKey
                                                      .currentContext ??
                                                  context;
                                              ToastHelper.show(
                                                rootContext,
                                                '本地文件已被删除，无法查看文件',
                                                type: ToastType.error,
                                              );
                                            }),
                                onLongPress: () => _isSelectionMode
                                    ? _toggleSelection(path)
                                    : _enterSelectionMode(path),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      // Beautiful local preview image thumbnail (UX detail!)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          width: 60,
                                          height: 60,
                                          color:
                                              theme.colorScheme.surfaceContainerHighest,
                                          child: fileExists
                                              ? Image.file(
                                                  file,
                                                  fit: BoxFit.cover,
                                                  errorBuilder:
                                                      (
                                                        context,
                                                        error,
                                                        stackTrace,
                                                      ) => const Icon(
                                                        Icons
                                                            .broken_image_rounded,
                                                        size: 24,
                                                      ),
                                                )
                                              : const Icon(
                                                  Icons
                                                      .image_not_supported_rounded,
                                                  size: 24,
                                                  color: Colors.grey,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              filename,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Text(
                                                  sizeString,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: fileExists
                                                        ? theme
                                                              .colorScheme
                                                              .onSurface
                                                              .withValues(alpha:0.6)
                                                        : Colors.redAccent
                                                              .withValues(alpha:0.8),
                                                  ),
                                                ),
                                                if (dateText.isNotEmpty) ...[
                                                  const SizedBox(width: 12),
                                                  Text(
                                                    dateText,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: theme
                                                          .colorScheme
                                                          .onSurface
                                                          .withValues(alpha:0.4),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Selection checkbox or single delete button
                                      if (_isSelectionMode)
                                        Checkbox(
                                          value: isSelected,
                                          onChanged: (_) =>
                                              _toggleSelection(path),
                                          activeColor:
                                              theme.colorScheme.primary,
                                          materialTapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          visualDensity: VisualDensity.compact,
                                        )
                                      else
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            color: Colors.redAccent,
                                          ),
                                          onPressed: () =>
                                              _confirmDelete(record: record),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }, childCount: _downloadedFiles.length),
                        ),
                      ),
              ],
            ),
      ),
    );
  }
}
