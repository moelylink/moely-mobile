import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:math' as math;
import 'package:path_provider/path_provider.dart';
import '../services/settings_service.dart';
import '../services/log_service.dart';
import 'storage_management_screen.dart';
import 'home_screen.dart';
import '../utils/cache_helper.dart';
import '../utils/toast_helper.dart';
import '../services/url_handler_service.dart';
import 'package:path/path.dart' as p;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import '../services/update_service.dart';

class SettingsTab extends StatefulWidget {
  static final GlobalKey browsingSettingsCardKey = GlobalKey();

  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  int _longPressCount = 0;

  void _showLogViewerDialog(BuildContext context, ThemeData theme) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return FutureBuilder<String>(
          future: LogService.instance.readLog(),
          builder: (context, snapshot) {
            final logContent = snapshot.data ?? '加载中...';
            return AlertDialog(
              backgroundColor: theme.colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 24.0,
              ),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '日志信息',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(dialogContext),
                  ),
                ],
              ),
              content: Container(
                width: MediaQuery.of(context).size.width * 0.9,
                height: MediaQuery.of(context).size.height * 0.6,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Scrollbar(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      logContent,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    await LogService.instance.clearLog();
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                      setState(() {});
                      ToastHelper.show(
                        context,
                        '日志已清空',
                        type: ToastType.success,
                      );
                    }
                  },
                  child: const Text(
                    '清空日志',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await LogService.instance.shareLog();
                  },
                  child: const Text('分享日志'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Premium Preset Colors
  final List<Map<String, dynamic>> _presetColors = [
    {'name': '皇家紫', 'color': const Color(0xFF8B5CF6)},
    {'name': '烈焰红', 'color': const Color(0xFFEF4444)},
    {'name': '活力蓝', 'color': const Color(0xFF3B82F6)},
    {'name': '翡翠绿', 'color': const Color(0xFF10B981)},
    {'name': '樱花粉', 'color': const Color(0xFFEC4899)},
    {'name': '琥珀橙', 'color': const Color(0xFFF59E0B)},
    {'name': '晴空青', 'color': const Color(0xFF06B6D4)},
  ];

  String _appVersion = '2.0.0';

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersion = packageInfo.version;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickDirectory(BuildContext context) async {
    _showCustomDirectoryBrowser(context);
  }

  Future<void> _showCustomDirectoryBrowser(BuildContext context) async {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final List<Directory> rootDirs = [];
    try {
      if (Platform.isAndroid) {
        final internal = Directory('/storage/emulated/0');
        if (internal.existsSync()) rootDirs.add(internal);

        final download = Directory('/storage/emulated/0/Download');
        if (download.existsSync()) rootDirs.add(download);

        final pictures = Directory('/storage/emulated/0/Pictures');
        if (pictures.existsSync()) rootDirs.add(pictures);
      } else if (Platform.isWindows) {
        final home = Platform.environment['USERPROFILE'];
        if (home != null) {
          final homeDir = Directory(home);
          if (homeDir.existsSync()) rootDirs.add(homeDir);

          final download = Directory('$home\\Downloads');
          if (download.existsSync()) rootDirs.add(download);

          final pictures = Directory('$home\\Pictures');
          if (pictures.existsSync()) rootDirs.add(pictures);
        }
      } else {
        final doc = await getApplicationDocumentsDirectory();
        rootDirs.add(doc);
      }
    } catch (_) {}

    if (rootDirs.isEmpty) {
      try {
        final doc = await getApplicationDocumentsDirectory();
        rootDirs.add(doc);
      } catch (_) {}
    }

    if (context.mounted) {
      showDialog(
        context: context,
        builder: (context) {
          return _DirectoryBrowserDialog(
            rootDirs: rootDirs,
            theme: theme,
            isDark: isDark,
          );
        },
      );
    }
  }

  void _showColorPickerDialog(ThemeData theme) {
    final originalThemeColor = AppSettings.instance.themeColor;
    final originalCustomColor = AppSettings.instance.customColor;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return _ThemeColorPickerDialog(
          theme: theme,
          initialThemeColor: originalThemeColor,
          initialCustomColor: originalCustomColor,
          presetColors: _presetColors,
          onApply: (selectedColor, isCustomSelected, customColor) {
            if (isCustomSelected) {
              AppSettings.instance.setCustomColor(customColor);
            }
            AppSettings.instance.setThemeColor(selectedColor);
          },
        );
      },
    );
  }

  void _showFontSettingDialog(ThemeData theme) {
    showDialog(
      context: context,
      builder: (context) {
        return _FontSettingDialog(theme: theme);
      },
    );
  }

  Widget _buildThemeModeSelector(ThemeData theme) {
    final currentMode = AppSettings.instance.themeMode;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '颜色模式',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildThemeModeOption(
                  theme,
                  ThemeMode.system,
                  Icons.settings_suggest_rounded,
                  '跟随系统',
                  currentMode == ThemeMode.system,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildThemeModeOption(
                  theme,
                  ThemeMode.light,
                  Icons.wb_sunny_rounded,
                  '浅色',
                  currentMode == ThemeMode.light,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildThemeModeOption(
                  theme,
                  ThemeMode.dark,
                  Icons.dark_mode_rounded,
                  '深色',
                  currentMode == ThemeMode.dark,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThemeModeOption(
    ThemeData theme,
    ThemeMode mode,
    IconData icon,
    String label,
    bool isSelected,
  ) {
    final activeColor = AppSettings.instance.themeColor;
    return GestureDetector(
      onTap: () => AppSettings.instance.setThemeMode(mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.08)
              : theme.colorScheme.onSurface.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? activeColor
                : Colors.grey.withValues(alpha: 0.15),
            width: isSelected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: isSelected
                  ? activeColor
                  : theme.colorScheme.onSurface.withValues(alpha: 0.6),
              size: 20,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected
                    ? activeColor
                    : theme.colorScheme.onSurface.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTranslationEngineSelector(ThemeData theme) {
    final isEnabled = AppSettings.instance.enableTranslation;
    return ListTile(
      enabled: isEnabled,
      leading: Icon(
        Icons.psychology_rounded,
        color: isEnabled
            ? theme.colorScheme.onSurface.withValues(alpha: 0.7)
            : theme.colorScheme.onSurface.withValues(alpha: 0.38),
      ),
      title: Text(
        '翻译引擎',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: isEnabled
              ? null
              : theme.colorScheme.onSurface.withValues(alpha: 0.38),
          fontFamily: AppSettings.instance.currentFontFamily,
          fontFamilyFallback: const ['sans-serif'],
        ),
      ),
      subtitle: Text(
        '如果当前翻译源不可用，请尝试更换翻译引擎',
        style: TextStyle(
          fontSize: 12,
          color: isEnabled
              ? null
              : theme.colorScheme.onSurface.withValues(alpha: 0.38),
          fontFamily: AppSettings.instance.currentFontFamily,
          fontFamilyFallback: const ['sans-serif'],
        ),
      ),
      trailing: _buildCompactSelector<String>(
        theme: theme,
        value: AppSettings.instance.translationEngine,
        enabled: isEnabled,
        options: const [
          (value: 'microsoft', label: 'Microsoft'),
          (value: 'google', label: 'Google'),
          (value: 'reverso', label: 'Reverso'),
          (value: 'mymemory', label: 'MyMemory'),
        ],
        onSelected: (engine) => AppSettings.instance.setTranslationEngine(engine),
      ),
    );
  }

  Widget _buildTranslationLanguageSelector(ThemeData theme) {
    final isEnabled = AppSettings.instance.enableTranslation;
    return ListTile(
      enabled: isEnabled,
      leading: Icon(
        Icons.language_rounded,
        color: isEnabled
            ? theme.colorScheme.onSurface.withValues(alpha: 0.7)
            : theme.colorScheme.onSurface.withValues(alpha: 0.38),
      ),
      title: Text(
        '翻译目标语言',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: isEnabled
              ? null
              : theme.colorScheme.onSurface.withValues(alpha: 0.38),
          fontFamily: AppSettings.instance.currentFontFamily,
          fontFamilyFallback: const ['sans-serif'],
        ),
      ),
      subtitle: Text(
        '翻译的目标地区及语言种类',
        style: TextStyle(
          fontSize: 12,
          color: isEnabled
              ? null
              : theme.colorScheme.onSurface.withValues(alpha: 0.38),
          fontFamily: AppSettings.instance.currentFontFamily,
          fontFamilyFallback: const ['sans-serif'],
        ),
      ),
      trailing: _buildCompactSelector<String>(
        theme: theme,
        value: AppSettings.instance.translationLanguage,
        enabled: isEnabled,
        options: const [
          (value: 'zh-CN', label: '简体中文'),
          (value: 'zh-TW', label: '繁体中文'),
          (value: 'en', label: 'English'),
          (value: 'ja', label: '日本語'),
          (value: 'ko', label: '한국어'),
        ],
        onSelected: (lang) => AppSettings.instance.setTranslationLanguage(lang),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);

    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: theme.colorScheme.surface,
          appBar: AppBar(
            title: const Text(
              '系统设置',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            centerTitle: true,
            elevation: 0,
            backgroundColor: Colors.transparent,
          ),
          body: DividerTheme(
            data: DividerThemeData(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              thickness: 0.6,
              space: 1,
              indent: 48,
              endIndent: 16,
            ),
            child: ListTileTheme.merge(
            minLeadingWidth: 24,
            horizontalTitleGap: 8,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                8,
                8,
                8,
                120,
              ), // Bottom padding for floating bar
            children: [
              // Section 1: Themes & Colors
              _buildSectionHeader(theme, '主题和外观'),
              Card(
                key: SettingsTab.browsingSettingsCardKey,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      // Segmented Color Mode Selector
                      _buildThemeModeSelector(theme),
                      const Divider(height: 1, indent: 16, endIndent: 16),

                      // Theme Color picker trigger with right circle preview
                      ListTile(
                        leading: Icon(
                          Icons.palette_rounded,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.7,
                          ),
                        ),
                        title: const Text(
                          '主题色',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          '系统配色，彰显个性',
                          style: TextStyle(fontSize: 12),
                        ),
                        onTap: () => _showColorPickerDialog(theme),
                        trailing: GestureDetector(
                          onTap: () => _showColorPickerDialog(theme),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: AppSettings.instance.themeColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: theme.brightness == Brightness.dark
                                    ? Colors.white70
                                    : Colors.black12,
                                width: 2.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppSettings.instance.themeColor
                                      .withValues(alpha: 0.4),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.colorize_rounded,
                              color: Colors.white,
                              size: 14,
                            ),
                          ),
                        ),
                      ),
                      const Divider(height: 1),

                      // Application Font trigger
                      ListTile(
                        leading: Icon(
                          Icons.font_download_rounded,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.7,
                          ),
                        ),
                        title: const Text(
                          '应用字体',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          AppSettings.instance.fontModeDescription,
                          style: const TextStyle(fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                        ),
                        onTap: () => _showFontSettingDialog(theme),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Section 2: Cache & Storage
              _buildSectionHeader(theme, '数据和存储'),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  children: [
                    // 1. Cache Management Tile
                    ListTile(
                      leading: Icon(
                        Icons.cleaning_services_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '缓存管理',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        '管理图片、网页信息与索引占用的缓存空间',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const CacheManagementScreen(),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),

                    // 2. Download Path Customization Tile
                    ListTile(
                      leading: Icon(
                        Icons.folder_shared_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '下载目录',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: AnimatedBuilder(
                        animation: AppSettings.instance,
                        builder: (context, child) {
                          final path = AppSettings.instance.downloadPath;
                          return Text(
                            path.isEmpty ? '默认: Download/Moely' : path,
                            style: const TextStyle(fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          );
                        },
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                      ),
                      onTap: () => _pickDirectory(context),
                    ),
                    const Divider(height: 1),

                    // 3. Download Manager Tile
                    ListTile(
                      leading: Icon(
                        Icons.download_for_offline_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '下载管理',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        '查看与管理已下载完成的二次元美图',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                const DownloadManagementScreen(),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),

                    // 4. Background Download Images Switch
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.cloud_download_rounded,
                      title: '后台下载图片',
                      subtitle: '开启后下载原图时直接进入后台，不再弹出进度窗口',
                      value: AppSettings.instance.backgroundDownloadImages,
                      onChanged: (val) => AppSettings.instance
                          .setBackgroundDownloadImages(val),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Section 3: Translation
              _buildSectionHeader(theme, '翻译'),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  children: [
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.translate_rounded,
                      title: '启用翻译功能',
                      subtitle: '在作品详情页展示翻译按钮',
                      value: AppSettings.instance.enableTranslation,
                      onChanged: (val) =>
                          AppSettings.instance.setEnableTranslation(val),
                    ),
                    const Divider(height: 1),

                    // Translation Engine
                    _buildTranslationEngineSelector(theme),
                    const Divider(height: 1),

                    // Translation Target Language
                    _buildTranslationLanguageSelector(theme),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Section 4: Browsing
              _buildSectionHeader(theme, '浏览'),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      leading: Icon(
                        Icons.home_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '启动时打开',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        '设置应用启动后默认显示的页面',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: _buildCompactSelector<int>(
                        theme: theme,
                        value: AppSettings.instance.startupTabIndex,
                        options: const [
                          (value: 0, label: '最新'),
                          (value: 1, label: '探索'),
                          (value: 2, label: '随机'),
                        ],
                        onSelected: (tabIndex) =>
                            AppSettings.instance.setStartupTabIndex(tabIndex),
                      ),
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.all_inclusive_rounded,
                      title: '启用无尽滚动',
                      subtitle: '适用于所有图片列表页，关闭后将使用翻页模式',
                      value: AppSettings.instance.enableInfiniteScroll,
                      onChanged: (val) =>
                          AppSettings.instance.setEnableInfiniteScroll(val),
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.grid_view_rounded,
                      title: '瀑布流显示图片信息',
                      subtitle: '关闭后瀑布流隐藏ID和画师信息',
                      value: AppSettings.instance.showGridImageInfo,
                      onChanged: (val) =>
                          AppSettings.instance.setShowGridImageInfo(val),
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.swipe_up_rounded,
                      title: '滑动探索随机图片',
                      subtitle: '图片详情页底部上拉可探索随机图片',
                      value: AppSettings.instance.enableOverscrollRandom,
                      onChanged: (val) =>
                          AppSettings.instance.setEnableOverscrollRandom(val),
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.swipe_rounded,
                      title: '详情页手势导航',
                      subtitle: '双击图片快速收藏，左右滑动返回或查看画师主页',
                      value: AppSettings.instance.enableDetailGestures,
                      onChanged: (val) =>
                          AppSettings.instance.setEnableDetailGestures(val),
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.security_rounded,
                      title: '外部链接确认弹窗',
                      subtitle: '关闭后将不再展示安全提示弹窗',
                      value: AppSettings.instance.showJumpConfirmation,
                      onChanged: (val) =>
                          AppSettings.instance.setShowJumpConfirmation(val),
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.open_in_browser_rounded,
                      title: '在App内浏览外部网页',
                      subtitle: '关闭后将使用系统默认浏览器打开外部链接',
                      value: AppSettings.instance.browseInApp,
                      onChanged: (val) =>
                          AppSettings.instance.setBrowseInApp(val),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Section 5: About
              _buildSectionHeader(theme, '关于'),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      leading: Icon(
                        Icons.info_outline_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '应用版本',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        '查看应用与设备详细信息',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: Text(
                        'v$_appVersion',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (context) => const _AppInfoDialog(),
                        );
                      },
                      onLongPress: () {
                        if (AppSettings.instance.debugMode) {
                          AppSettings.instance.setDebugMode(false);
                          _longPressCount = 0;
                          ToastHelper.show(
                            context,
                            '已关闭调试模式',
                            type: ToastType.success,
                          );
                        } else {
                          _longPressCount++;
                          if (_longPressCount >= 5) {
                            AppSettings.instance.setDebugMode(true);
                            _longPressCount = 0;
                            ToastHelper.show(
                              context,
                              '已开启调试模式，日志开始记录',
                              type: ToastType.success,
                            );
                          }
                        }
                      },
                    ),
                    const Divider(height: 1),
                    _buildSwitchTile(
                      theme: theme,
                      icon: Icons.system_update_rounded,
                      title: '自动检查更新',
                      subtitle: '开启后，每次打开App自动检查并提示新版本',
                      value: AppSettings.instance.autoCheckUpdate,
                      onChanged: (val) =>
                          AppSettings.instance.setAutoCheckUpdate(val),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.update_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '检查更新',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        '手动检查是否有最新版本',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                      ),
                      onTap: () {
                        UpdateService.checkUpdate(force: true);
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.explore_outlined,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '新手引导',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        '重新查看应用核心功能引导与交互演示',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                      ),
                      onTap: () {
                        HomeScreen.homeKey.currentState?.startOnboardingTour();
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.code_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      title: const Text(
                        '开源仓库',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        'https://github.com/moelylink/moely-mobile',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                      ),
                      onTap: () async {
                        final url = Uri.parse(
                          'https://github.com/moelylink/moely-mobile',
                        );
                        try {
                          if (await canLaunchUrl(url)) {
                            await launchUrl(
                              url,
                              mode: LaunchMode.externalApplication,
                            );
                          } else {
                            if (context.mounted) {
                              ToastHelper.show(
                                context,
                                '无法打开外部浏览器',
                                type: ToastType.error,
                              );
                            }
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ToastHelper.show(
                              context,
                              '打开链接出错: $e',
                              type: ToastType.error,
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),
              if (AppSettings.instance.debugMode) ...[
                const SizedBox(height: 20),
                _buildSectionHeader(theme, '日志'),
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    children: [
                      FutureBuilder<String>(
                        future: LogService.instance.getLogSize(),
                        builder: (context, snapshot) {
                          final size = snapshot.data ?? '0 B';
                          return ListTile(
                            leading: Icon(
                              Icons.receipt_long_rounded,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.7,
                              ),
                            ),
                            title: const Text(
                              '日志大小',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: const Text(
                              '点击可以查看日志信息',
                              style: TextStyle(fontSize: 12),
                            ),
                            trailing: Text(
                              size,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onTap: () {
                              _showLogViewerDialog(context, theme);
                            },
                          );
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.share_rounded,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.7,
                          ),
                        ),
                        title: const Text(
                          '导出日志',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          '将 logs.txt 日志数据分享到其他应用',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                        ),
                        onTap: () async {
                          await LogService.instance.shareLog();
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.redAccent,
                        ),
                        title: const Text(
                          '清空日志',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Colors.redAccent,
                          ),
                        ),
                        subtitle: const Text(
                          '清空当前记录的所有日志数据',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: Colors.redAccent,
                        ),
                        onTap: () async {
                          await LogService.instance.clearLog();
                          if (mounted) {
                            setState(() {});
                            ToastHelper.show(
                              context,
                              '日志已清空',
                              type: ToastType.success,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
            ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 8.0, bottom: 8.0),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.primary,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  /// 构建紧凑型下拉选择器（统一复用画师库 PopupMenuButton 实现方式）。
  Widget _buildCompactSelector<T>({
    required ThemeData theme,
    required T value,
    required List<({T value, String label})> options,
    required ValueChanged<T> onSelected,
    bool enabled = true,
  }) {
    final activeLabel = options
        .firstWhere((opt) => opt.value == value, orElse: () => options.first)
        .label;
    final fgColor = enabled
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface.withValues(alpha: 0.38);

    return Opacity(
      opacity: enabled ? 1.0 : 0.5,
      child: PopupMenuButton<T>(
        enabled: enabled,
        initialValue: value,
        onSelected: onSelected,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        itemBuilder: (context) {
          return options.map((opt) {
            final isSelected = opt.value == value;
            return PopupMenuItem<T>(
              value: opt.value,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      opt.label,
                      strutStyle: const StrutStyle(
                        height: 1.2,
                        forceStrutHeight: true,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                      textHeightBehavior: const TextHeightBehavior(
                        applyHeightToFirstAscent: false,
                        applyHeightToLastDescent: false,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                      style: TextStyle(
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected ? theme.colorScheme.primary : null,
                        fontFamily: AppSettings.instance.currentFontFamily,
                        fontFamilyFallback: const ['sans-serif'],
                      ),
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ],
              ),
            );
          }).toList();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: enabled
                ? theme.colorScheme.primary.withValues(alpha: 0.08)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                activeLabel,
                strutStyle: const StrutStyle(
                  fontSize: 12.5,
                  height: 1.2,
                  forceStrutHeight: true,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
                textHeightBehavior: const TextHeightBehavior(
                  applyHeightToFirstAscent: false,
                  applyHeightToLastDescent: false,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
                style: TextStyle(
                  color: fgColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                  height: 1.2,
                  leadingDistribution: TextLeadingDistribution.even,
                  fontFamily: AppSettings.instance.currentFontFamily,
                  fontFamilyFallback: const ['sans-serif'],
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.arrow_drop_down_rounded,
                size: 18,
                color: fgColor,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建紧凑型开关设置项，使用 Row 精准控制文本与 Switch 的间距，避免 ListTile 默认 trailing 留白过大。
  Widget _buildSwitchTile({
    required ThemeData theme,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(
              icon,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 42,
              height: 26,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.centerRight,
                child: Switch(
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  value: value,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeColorPickerDialog extends StatefulWidget {
  final ThemeData theme;
  final Color initialThemeColor;
  final Color initialCustomColor;
  final List<Map<String, dynamic>> presetColors;
  final Function(Color selectedColor, bool isCustomSelected, Color customColor)
  onApply;

  const _ThemeColorPickerDialog({
    super.key,
    required this.theme,
    required this.initialThemeColor,
    required this.initialCustomColor,
    required this.presetColors,
    required this.onApply,
  });

  @override
  State<_ThemeColorPickerDialog> createState() =>
      _ThemeColorPickerDialogState();
}

class _ThemeColorPickerDialogState extends State<_ThemeColorPickerDialog> {
  late Color _currentColor;
  late Color _customColor;
  late int _selectedPresetIndex;

  final _rController = TextEditingController();
  final _gController = TextEditingController();
  final _bController = TextEditingController();

  bool _isUpdatingFromRGB = false;

  @override
  void initState() {
    super.initState();
    _currentColor = widget.initialThemeColor;
    _customColor = widget.initialCustomColor;

    // Determine initial selected index
    _selectedPresetIndex = widget.presetColors.indexWhere(
      (p) => p['color'].value == widget.initialThemeColor.toARGB32(),
    );
    if (_selectedPresetIndex == -1) {
      _selectedPresetIndex = 7; // Custom
      _customColor = widget.initialThemeColor;
    }

    _rController.text = (_currentColor.r * 255).round().toString();
    _gController.text = (_currentColor.g * 255).round().toString();
    _bController.text = (_currentColor.b * 255).round().toString();
  }

  @override
  void dispose() {
    _rController.dispose();
    _gController.dispose();
    _bController.dispose();
    super.dispose();
  }

  void _updateColor(
    Color newColor, {
    bool updateTextFields = true,
    bool isPresetChange = false,
  }) {
    setState(() {
      _currentColor = newColor;
      if (!isPresetChange) {
        // If modified manually by wheel or RGB, active mode is Custom
        _selectedPresetIndex = 7;
        _customColor = newColor;
      }
    });

    if (updateTextFields) {
      _isUpdatingFromRGB = true;
      _rController.text = (newColor.r * 255).round().toString();
      _gController.text = (newColor.g * 255).round().toString();
      _bController.text = (newColor.b * 255).round().toString();
      _isUpdatingFromRGB = false;
    }
  }

  void _onRGBChanged() {
    if (_isUpdatingFromRGB) return;
    final r = int.tryParse(_rController.text) ?? 0;
    final g = int.tryParse(_gController.text) ?? 0;
    final b = int.tryParse(_bController.text) ?? 0;

    final clampedR = r.clamp(0, 255);
    final clampedG = g.clamp(0, 255);
    final clampedB = b.clamp(0, 255);

    // Update if clamped
    if (r != clampedR || g != clampedG || b != clampedB) {
      _isUpdatingFromRGB = true;
      if (r != clampedR) _rController.text = clampedR.toString();
      if (g != clampedG) _gController.text = clampedG.toString();
      if (b != clampedB) _bController.text = clampedB.toString();
      _isUpdatingFromRGB = false;
    }

    final newColor = Color.fromARGB(255, clampedR, clampedG, clampedB);
    _updateColor(newColor, updateTextFields: false);
  }

  Widget _buildRGBField(
    String label,
    TextEditingController controller,
    Color labelColor,
    Color activeColor,
    VoidCallback onChanged,
  ) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 3,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
      decoration: InputDecoration(
        counterText: "",
        prefixIconConstraints: const BoxConstraints(minWidth: 20, minHeight: 0),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 8.0, right: 4.0),
          child: Text(
            label,
            style: TextStyle(
              color: labelColor,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        isDense: true,
        filled: true,
        fillColor: widget.theme.colorScheme.primary.withValues(alpha: 0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.withValues(alpha: 0.15)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.withValues(alpha: 0.15)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: activeColor, width: 2),
        ),
      ),
      onChanged: (val) => onChanged(),
    );
  }

  Widget _buildGridItem(int index, String name, Color color, bool isCustom) {
    final isSelected = _selectedPresetIndex == index;
    final displayColor = isCustom ? _customColor : color;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedPresetIndex = index;
          });
          _updateColor(displayColor, isPresetChange: true);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: displayColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? (widget.theme.brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black87)
                      : Colors.transparent,
                  width: 2.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: displayColor.withValues(alpha: 0.3),
                    blurRadius: isSelected ? 8 : 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: isSelected
                  ? const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 18,
                    )
                  : (isCustom
                        ? const Icon(
                            Icons.blur_on_rounded,
                            color: Colors.white70,
                            size: 18,
                          )
                        : null),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected
                    ? widget.theme.colorScheme.primary
                    : Colors.grey[600],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> row1 = [];
    final List<Widget> row2 = [];

    for (int i = 0; i < 4; i++) {
      row1.add(
        _buildGridItem(
          i,
          widget.presetColors[i]['name'],
          widget.presetColors[i]['color'],
          false,
        ),
      );
    }
    for (int i = 4; i < 7; i++) {
      row2.add(
        _buildGridItem(
          i,
          widget.presetColors[i]['name'],
          widget.presetColors[i]['color'],
          false,
        ),
      );
    }
    row2.add(_buildGridItem(7, '自定义', _customColor, true));

    return AlertDialog(
      backgroundColor: widget.theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 24.0,
        vertical: 24.0,
      ),
      title: Row(
        children: [
          Icon(Icons.palette_rounded, color: _currentColor),
          const SizedBox(width: 12),
          const Text(
            '主题色选取面板',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: MediaQuery.of(context).size.width * 0.85,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '预设颜色',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: row1,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: row2,
              ),
              const SizedBox(height: 20),

              const Text(
                '调色盘',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 12),
              ColorWheelPicker(
                color: _currentColor,
                onChanged: (color) {
                  _updateColor(color);
                },
              ),
              const SizedBox(height: 20),

              const Text(
                'RGB 属性',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildRGBField(
                      'R',
                      _rController,
                      const Color(0xFFEF4444),
                      _currentColor,
                      _onRGBChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildRGBField(
                      'G',
                      _gController,
                      const Color(0xFF10B981),
                      _currentColor,
                      _onRGBChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildRGBField(
                      'B',
                      _bController,
                      const Color(0xFF3B82F6),
                      _currentColor,
                      _onRGBChanged,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            widget.onApply(
              _currentColor,
              _selectedPresetIndex == 7,
              _customColor,
            );
            Navigator.pop(context);
          },
          style: FilledButton.styleFrom(
            backgroundColor: _currentColor,
            foregroundColor: Colors.white,
          ),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class ColorWheelPicker extends StatelessWidget {
  final Color color;
  final ValueChanged<Color> onChanged;

  const ColorWheelPicker({
    super.key,
    required this.color,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final hsv = HSVColor.fromColor(color);
    final double value = hsv.value;
    final double hue = hsv.hue;
    final double saturation = hsv.saturation;

    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 1. Color Wheel
          SizedBox(
            width: 180,
            height: 180,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double radius = constraints.maxWidth / 2;

                // Calculate cursor offset relative to the center
                final angleRad = hue * math.pi / 180;
                final dist = saturation * radius;
                final cursorPosition = Offset(
                  radius + dist * math.cos(angleRad),
                  radius + dist * math.sin(angleRad),
                );

                return GestureDetector(
                  onPanUpdate: (details) {
                    _handleWheelGesture(details.localPosition, radius, value);
                  },
                  onPanDown: (details) {
                    _handleWheelGesture(details.localPosition, radius, value);
                  },
                  child: CustomPaint(
                    size: Size(constraints.maxWidth, constraints.maxWidth),
                    painter: ColorWheelPainter(
                      cursorColor: color,
                      cursorPosition: cursorPosition,
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(width: 20),

          // 2. Vertical Brightness (Value) Slider
          GestureDetector(
            onPanUpdate: (details) {
              _handleValueGesture(
                details.localPosition,
                180.0,
                hue,
                saturation,
              );
            },
            onPanDown: (details) {
              _handleValueGesture(
                details.localPosition,
                180.0,
                hue,
                saturation,
              );
            },
            child: Container(
              width: 18,
              height: 180,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: Colors.black12, width: 1.0),
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black,
                    HSVColor.fromAHSV(1.0, hue, saturation, 1.0).toColor(),
                  ],
                ),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Handle
                  Positioned(
                    top:
                        (1.0 - value) * 180.0 -
                        6, // 6 is half the height of the handle (12)
                    left: -3,
                    right: -3,
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.black45, width: 1.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _handleWheelGesture(
    Offset localPosition,
    double radius,
    double currentValue,
  ) {
    final center = Offset(radius, radius);
    final dx = localPosition.dx - center.dx;
    final dy = localPosition.dy - center.dy;

    final distance = math.sqrt(dx * dx + dy * dy);
    final saturation = (distance / radius).clamp(0.0, 1.0);

    double angle = math.atan2(dy, dx);
    if (angle < 0) {
      angle += 2 * math.pi;
    }
    final hue = (angle * 180 / math.pi) % 360;

    // Use current value, but clamp it to avoid completely black if it is 0
    final val = currentValue < 0.01 ? 1.0 : currentValue;
    final newColor = HSVColor.fromAHSV(1.0, hue, saturation, val).toColor();
    onChanged(newColor);
  }

  void _handleValueGesture(
    Offset localPosition,
    double sliderHeight,
    double hue,
    double saturation,
  ) {
    final double value = (1.0 - (localPosition.dy / sliderHeight)).clamp(
      0.0,
      1.0,
    );
    final newColor = HSVColor.fromAHSV(1.0, hue, saturation, value).toColor();
    onChanged(newColor);
  }
}

class ColorWheelPainter extends CustomPainter {
  final Color cursorColor;
  final Offset cursorPosition;

  ColorWheelPainter({required this.cursorColor, required this.cursorPosition});

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = size.width / 2;
    final center = Offset(radius, radius);

    // 1. Draw the hue wheel using SweepGradient
    final paintHue = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFFFF0000), // Red
          Color(0xFFFFFF00), // Yellow
          Color(0xFF00FF00), // Green
          Color(0xFF00FFFF), // Cyan
          Color(0xFF0000FF), // Blue
          Color(0xFFFF00FF), // Magenta
          Color(0xFFFF0000), // Red
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, paintHue);

    // 2. Draw white overlay using RadialGradient to represent saturation (0 at center, 1 at edge)
    final paintSaturation = Paint()
      ..shader = RadialGradient(
        colors: [Colors.white, Colors.white.withValues(alpha: 0.0)],
        stops: const [0.0, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..blendMode = BlendMode.srcOver;

    canvas.drawCircle(center, radius, paintSaturation);

    // 3. Draw black border line to make it neat
    final paintBorder = Paint()
      ..color = Colors.black12
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, radius, paintBorder);

    // 4. Draw cursor shadow
    canvas.drawCircle(
      cursorPosition,
      10,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.15)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // 5. Draw cursor outer white circle
    canvas.drawCircle(cursorPosition, 10, Paint()..color = Colors.white);

    // 6. Draw cursor inner color circle
    canvas.drawCircle(cursorPosition, 7, Paint()..color = cursorColor);

    // 7. Draw cursor border
    canvas.drawCircle(
      cursorPosition,
      10,
      Paint()
        ..color = Colors.black26
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant ColorWheelPainter oldDelegate) {
    return oldDelegate.cursorColor != cursorColor ||
        oldDelegate.cursorPosition != cursorPosition;
  }
}

// ==========================================
// Fallback Custom Directory Browser Dialog
// ==========================================
class _DirectoryBrowserDialog extends StatefulWidget {
  final List<Directory> rootDirs;
  final ThemeData theme;
  final bool isDark;

  const _DirectoryBrowserDialog({
    required this.rootDirs,
    required this.theme,
    required this.isDark,
  });

  @override
  State<_DirectoryBrowserDialog> createState() =>
      _DirectoryBrowserDialogState();
}

class _DirectoryBrowserDialogState extends State<_DirectoryBrowserDialog> {
  late Directory _currentDir;
  late Directory _activeRoot;
  List<Directory> _subDirs = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _currentDir = widget.rootDirs.first;
    _activeRoot = widget.rootDirs.first;
    _loadSubDirectories();
  }

  void _loadSubDirectories() {
    setState(() {
      _isLoading = true;
      _subDirs = [];
    });

    try {
      if (_currentDir.existsSync()) {
        final List<FileSystemEntity> list = _currentDir.listSync(
          recursive: false,
        );
        for (final entity in list) {
          if (entity is Directory) {
            final name = p.basename(entity.path);
            if (!name.startsWith('.')) {
              _subDirs.add(entity);
            }
          }
        }
        _subDirs.sort(
          (a, b) => p
              .basename(a.path)
              .toLowerCase()
              .compareTo(p.basename(b.path).toLowerCase()),
        );
      }
    } catch (e) {
      debugPrint('Failed to list directories: $e');
    }

    setState(() {
      _isLoading = false;
    });
  }

  void _navigateBack() {
    final parent = _currentDir.parent;
    if (parent.path != _currentDir.path) {
      setState(() {
        _currentDir = parent;
        _loadSubDirectories();
      });
    }
  }

  void _createNewFolder() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: widget.theme.colorScheme.surface,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 24.0,
          vertical: 24.0,
        ),
        title: const Text(
          '新建文件夹',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.85,
          child: TextField(
            controller: controller,
            decoration: const InputDecoration(hintText: '请输入文件夹名称'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                try {
                  final newDir = Directory('${_currentDir.path}/$name');
                  if (!newDir.existsSync()) {
                    newDir.createSync();
                  }
                  Navigator.pop(context);
                  _loadSubDirectories();
                } catch (e) {
                  ToastHelper.show(
                    context,
                    '创建文件夹失败: $e',
                    type: ToastType.error,
                  );
                }
              }
            },
            child: const Text('创建'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = widget.isDark;

    return AlertDialog(
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 24.0,
        vertical: 24.0,
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      contentPadding: EdgeInsets.zero,
      title: Row(
        children: [
          Icon(Icons.folder_open_rounded, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          const Text(
            '选择保存文件夹',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined, size: 20),
            onPressed: _createNewFolder,
            tooltip: '新建文件夹',
          ),
        ],
      ),
      content: SizedBox(
        width: MediaQuery.of(context).size.width * 0.85,
        height: 350,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: theme.colorScheme.onSurface.withValues(alpha: 0.02),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: widget.rootDirs.map((dir) {
                    // Strictly active only when current directory is exactly equal to this root directory path
                    final isSelected = _currentDir.path == dir.path;

                    String displayName;
                    final lowerPath = dir.path.toLowerCase();
                    if (lowerPath == '/storage/emulated/0') {
                      displayName = '主存储空间';
                    } else if (lowerPath.endsWith('/download') ||
                        lowerPath.endsWith('\\downloads')) {
                      displayName = '下载目录 (Download)';
                    } else if (lowerPath.endsWith('/pictures') ||
                        lowerPath.endsWith('\\pictures')) {
                      displayName = '相册目录 (Pictures)';
                    } else if (lowerPath.contains('com.apple.') ||
                        lowerPath.contains('application')) {
                      displayName = '应用沙盒';
                    } else {
                      displayName = p.basename(dir.path);
                      if (displayName.isEmpty) displayName = dir.path;
                    }

                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(
                          displayName,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        selected: isSelected,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              _currentDir = dir;
                              _loadSubDirectories();
                            });
                          }
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: theme.colorScheme.onSurface.withValues(alpha: 0.04),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                    onPressed: _navigateBack,
                    tooltip: '返回上级目录',
                  ),
                  Expanded(
                    child: Text(
                      _currentDir.path,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.6,
                        ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _subDirs.isEmpty
                  ? Center(
                      child: Text(
                        '无子文件夹',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.4,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      itemCount: _subDirs.length,
                      itemBuilder: (context, index) {
                        final dir = _subDirs[index];
                        final name = p.basename(dir.path);

                        return ListTile(
                          minLeadingWidth: 22,
                          horizontalTitleGap: 8,
                          leading: const Icon(
                            Icons.folder_rounded,
                            color: Colors.amber,
                            size: 22,
                          ),
                          title: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onTap: () {
                            setState(() {
                              _currentDir = dir;
                              _loadSubDirectories();
                            });
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: [
        TextButton(
          onPressed: () {
            AppSettings.instance.setDownloadPath('');
            Navigator.pop(context);
            final rootContext =
                UrlHandlerService.navigatorKey.currentContext ?? context;
            ToastHelper.show(
              rootContext,
              '已恢复为默认公共下载目录',
              type: ToastType.success,
            );
          },
          child: const Text('恢复默认'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            AppSettings.instance.setDownloadPath(_currentDir.path);
            Navigator.pop(context);
            final rootContext =
                UrlHandlerService.navigatorKey.currentContext ?? context;
            ToastHelper.show(
              rootContext,
              '下载目录已设定为: ${_currentDir.path}',
              type: ToastType.success,
            );
          },
          child: const Text('选择'),
        ),
      ],
    );
  }
}

class _AppInfoDialog extends StatefulWidget {
  const _AppInfoDialog();

  @override
  State<_AppInfoDialog> createState() => _AppInfoDialogState();
}

class _AppInfoDialogState extends State<_AppInfoDialog> {
  bool _loading = true;
  String _appVersionStr = '';
  String _osVersionStr = '';
  String _deviceModelStr = '';
  String _webviewVersionStr = '';
  String _installTimeStr = '';
  String _updateTimeStr = '';

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      _appVersionStr = 'v${packageInfo.version} (${packageInfo.buildNumber})';

      // 1. Device Info
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        _deviceModelStr = '${androidInfo.manufacturer} ${androidInfo.model}';
        _osVersionStr =
            'Android ${androidInfo.version.release} (API ${androidInfo.version.sdkInt})';
      } else if (Platform.isIOS) {
        final iosInfo = await deviceInfo.iosInfo;
        _deviceModelStr = iosInfo.name;
        _osVersionStr = 'iOS ${iosInfo.systemVersion}';
      } else if (Platform.isWindows) {
        final windowsInfo = await deviceInfo.windowsInfo;
        _deviceModelStr = windowsInfo.computerName;
        _osVersionStr = 'Windows ${windowsInfo.displayVersion}';
      } else {
        _deviceModelStr = Platform.localHostname;
        _osVersionStr =
            '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
      }

      // 2. Webview Version
      try {
        String? userAgent;
        if (Platform.isAndroid) {
          try {
            userAgent = await const MethodChannel(
              'link.moely.mobile/app_info',
            ).invokeMethod<String>('getWebViewUserAgent');
          } catch (_) {}
        }

        if (userAgent == null || userAgent.isEmpty || userAgent == 'null') {
          final controller = WebViewController();
          await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
          await controller.loadRequest(Uri.parse('about:blank'));
          final jsRes = await controller.runJavaScriptReturningResult(
            'navigator.userAgent',
          );
          userAgent = jsRes.toString().replaceAll('"', '');
        }

        final cleanUA = userAgent.trim();
        if (cleanUA.contains('Chrome/')) {
          final match = RegExp(r'Chrome\/([0-9.]+)').firstMatch(cleanUA);
          if (match != null) {
            _webviewVersionStr = 'Chrome ${match.group(1)}';
          } else {
            _webviewVersionStr = cleanUA;
          }
        } else if (cleanUA.contains('Version/')) {
          final match = RegExp(r'Version\/([0-9.]+)').firstMatch(cleanUA);
          if (match != null) {
            _webviewVersionStr = 'Safari ${match.group(1)}';
          } else {
            _webviewVersionStr = cleanUA;
          }
        } else if (cleanUA.contains('AppleWebKit/')) {
          final match = RegExp(r'AppleWebKit\/([0-9.]+)').firstMatch(cleanUA);
          if (match != null) {
            _webviewVersionStr = 'WebKit ${match.group(1)}';
          } else {
            _webviewVersionStr = cleanUA;
          }
        } else {
          _webviewVersionStr = cleanUA.isNotEmpty ? cleanUA : 'Unknown';
        }
      } catch (e) {
        _webviewVersionStr = 'Unknown';
      }

      // 3. Install/Update times
      DateTime? firstInstallTime;
      DateTime? lastUpdateTime;
      if (Platform.isAndroid) {
        try {
          final Map? times = await const MethodChannel(
            'link.moely.mobile/app_info',
          ).invokeMethod('getInstallTimes');
          if (times != null) {
            firstInstallTime = DateTime.fromMillisecondsSinceEpoch(
              times['firstInstallTime'] as int,
            );
            lastUpdateTime = DateTime.fromMillisecondsSinceEpoch(
              times['lastUpdateTime'] as int,
            );
          }
        } catch (_) {}
      }

      if (firstInstallTime == null) {
        try {
          final docDir = await getApplicationDocumentsDirectory();
          final stat = await docDir.stat();
          firstInstallTime = stat.changed;
          lastUpdateTime = stat.modified;
        } catch (_) {}
      }

      String formatDate(DateTime? dt) {
        if (dt == null) return 'Unknown';
        return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }

      _installTimeStr = formatDate(firstInstallTime);
      _updateTimeStr = formatDate(lastUpdateTime);
    } catch (e) {
      debugPrint('Failed to load app info details: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      backgroundColor: theme.colorScheme.surface,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 24.0,
        vertical: 24.0,
      ),
      child: Container(
        width: MediaQuery.of(context).size.width * 0.85,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: theme.colorScheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Text(
                  '应用及设备信息',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: CircularProgressIndicator(),
                ),
              )
            else
              Column(
                children: [
                  _buildInfoRow('应用版本', _appVersionStr),
                  _buildInfoRow('设备型号', _deviceModelStr),
                  _buildInfoRow('系统版本', _osVersionStr),
                  _buildInfoRow('Webview版本', _webviewVersionStr),
                  _buildInfoRow('安装时间', _installTimeStr),
                  _buildInfoRow('更新时间', _updateTimeStr),
                ],
              ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text(
                '确定',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _FontSettingDialog extends StatefulWidget {
  final ThemeData theme;

  const _FontSettingDialog({required this.theme});

  @override
  State<_FontSettingDialog> createState() => _FontSettingDialogState();
}

class _FontSettingDialogState extends State<_FontSettingDialog> {
  late AppFontMode _selectedMode;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _selectedMode = AppSettings.instance.fontMode;
  }

  Future<void> _pickAndImportFont() async {
    setState(() => _isImporting = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['ttf', 'otf'],
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        final path = file.path;
        if (path != null) {
          final fileName = file.name.isNotEmpty ? file.name : p.basename(path);
          // 导入字体并载入内存，但不立即切换全局字体，等待用户点击“确定”
          final success = await AppSettings.instance.importCustomFont(
            path,
            fileName,
            applyImmediately: false,
          );
          if (mounted) {
            if (success) {
              setState(() {
                _selectedMode = AppFontMode.custom;
              });
              ToastHelper.show(
                context,
                '字体文件加载成功，请点击确定以应用',
                type: ToastType.success,
              );
            } else {
              ToastHelper.show(
                context,
                '字体文件加载失败，请确保格式有效',
                type: ToastType.error,
              );
            }
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ToastHelper.show(context, '选择字体文件出错: $e', type: ToastType.error);
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  String _getFileSizeString(String? path) {
    if (path == null) return '';
    try {
      final file = File(path);
      if (!file.existsSync()) return '';
      final bytes = file.lengthSync();
      if (bytes < 1024 * 1024) {
        return '${(bytes / 1024).toStringAsFixed(1)} KB';
      } else {
        return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
      }
    } catch (_) {
      return '';
    }
  }

  String? get _systemFontFamily {
    if (Platform.isAndroid) return 'sans-serif';
    if (Platform.isIOS || Platform.isMacOS) return '.AppleSystemUIFont';
    if (Platform.isWindows) return 'Microsoft YaHei';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) {
        final activeColor = AppSettings.instance.themeColor;
        final hasCustom = AppSettings.instance.hasCustomFont;
        final customName = AppSettings.instance.customFontName;
        final customPath = AppSettings.instance.customFontPath;
        final customSize = _getFileSizeString(customPath);

        // 解析当前所选预览字体的 FontFamily 与 Fallback
        String? previewFont;
        List<String>? previewFallback;
        String previewFontLabel;
        switch (_selectedMode) {
          case AppFontMode.noto:
            previewFont = 'NotoSansSC';
            previewFallback = const ['sans-serif'];
            previewFontLabel = '默认 (思源黑体)';
            break;
          case AppFontMode.system:
            previewFont = _systemFontFamily;
            previewFallback = const ['sans-serif'];
            previewFontLabel = '系统默认字体';
            break;
          case AppFontMode.custom:
            previewFont = AppSettings.instance.customFontFamily ?? 'NotoSansSC';
            previewFallback = const ['sans-serif'];
            previewFontLabel = customName != null
                ? '自定义 ($customName)'
                : '自定义字体';
            break;
        }

        return AlertDialog(
          backgroundColor: widget.theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20.0,
            vertical: 24.0,
          ),
          title: Row(
            children: [
              Icon(Icons.font_download_rounded, color: activeColor),
              const SizedBox(width: 12),
              const Text(
                '应用字体设置',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: SizedBox(
            width: MediaQuery.of(context).size.width * 0.9,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. 上方：三个字体选择框
                  _buildFontRadioItem(
                    title: '默认 (思源黑体)',
                    isSelected: _selectedMode == AppFontMode.noto,
                    activeColor: activeColor,
                    onTap: () {
                      setState(() {
                        _selectedMode = AppFontMode.noto;
                      });
                    },
                  ),
                  const SizedBox(height: 10),

                  _buildFontRadioItem(
                    title: '系统默认字体',
                    subtitle: '跟随设备系统当前的字体',
                    isSelected: _selectedMode == AppFontMode.system,
                    activeColor: activeColor,
                    onTap: () {
                      setState(() {
                        _selectedMode = AppFontMode.system;
                      });
                    },
                  ),
                  const SizedBox(height: 10),

                  _buildCustomFontRadioItem(
                    activeColor: activeColor,
                    isSelected: _selectedMode == AppFontMode.custom,
                    hasCustom: hasCustom,
                    customName: customName,
                    customSize: customSize,
                    onTap: () {
                      if (hasCustom) {
                        setState(() {
                          _selectedMode = AppFontMode.custom;
                        });
                      } else {
                        _pickAndImportFont();
                      }
                    },
                  ),

                  const SizedBox(height: 20),

                  // 2. 下方：统一字体预览框
                  Row(
                    children: [
                      Icon(Icons.preview_rounded, size: 16, color: activeColor),
                      const SizedBox(width: 6),
                      Text(
                        '字体预览：$previewFontLabel',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: widget.theme.colorScheme.onSurface.withValues(
                            alpha: 0.7,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: widget.theme.colorScheme.onSurface.withValues(
                        alpha: 0.03,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: widget.theme.colorScheme.onSurface.withValues(
                          alpha: 0.09,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '萌哩 - 收藏美图，收获美好',
                          style: TextStyle(
                            inherit: false,
                            fontFamily: previewFont,
                            fontFamilyFallback: previewFallback,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: widget.theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'AaBbCcDdEeFf 01234567890 moely.link',
                          style: TextStyle(
                            inherit: false,
                            fontFamily: previewFont,
                            fontFamilyFallback: previewFallback,
                            fontSize: 13,
                            height: 1.45,
                            fontWeight: FontWeight.w400,
                            color: widget.theme.colorScheme.onSurface
                                .withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'かわいいイラスト · 桜が咲く季節に',
                          style: TextStyle(
                            inherit: false,
                            fontFamily: previewFont,
                            fontFamilyFallback: previewFallback,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: widget.theme.colorScheme.onSurface
                                .withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          // 3. 右下角操作按钮：取消 与 确定
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                '取消',
                style: TextStyle(
                  inherit: false,
                  fontFamily: AppSettings.instance.currentFontFamily,
                  fontFamilyFallback: const ['sans-serif'],
                  color: widget.theme.colorScheme.primary,
                  fontSize: 14,
                ),
              ),
            ),
            FilledButton(
              onPressed: () {
                if (_selectedMode != AppSettings.instance.fontMode) {
                  AppSettings.instance.setFontMode(_selectedMode);
                  if (mounted) {
                    ToastHelper.show(
                      context,
                      '已应用字体：${AppSettings.instance.fontModeDescription}',
                      type: ToastType.success,
                    );
                  }
                }
                if (mounted) {
                  Navigator.pop(context);
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: activeColor,
                foregroundColor: Colors.white,
              ),
              child: Text(
                '确定',
                style: TextStyle(
                  inherit: false,
                  fontFamily: previewFont,
                  fontFamilyFallback: previewFallback,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFontRadioItem({
    required String title,
    String? subtitle,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.08)
              : widget.theme.colorScheme.onSurface.withValues(alpha: 0.025),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected
                ? activeColor
                : widget.theme.colorScheme.onSurface.withValues(alpha: 0.1),
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isSelected
                  ? activeColor
                  : widget.theme.colorScheme.onSurface.withValues(alpha: 0.4),
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w600,
                      fontSize: 14,
                      color: isSelected
                          ? activeColor
                          : widget.theme.colorScheme.onSurface,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: widget.theme.colorScheme.onSurface.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomFontRadioItem({
    required Color activeColor,
    required bool isSelected,
    required bool hasCustom,
    required String? customName,
    required String customSize,
    required VoidCallback onTap,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isSelected
            ? activeColor.withValues(alpha: 0.08)
            : widget.theme.colorScheme.onSurface.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected
              ? activeColor
              : widget.theme.colorScheme.onSurface.withValues(alpha: 0.1),
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: isSelected
                      ? activeColor
                      : widget.theme.colorScheme.onSurface.withValues(
                          alpha: 0.4,
                        ),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '自定义字体',
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w600,
                          fontSize: 14,
                          color: isSelected
                              ? activeColor
                              : widget.theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasCustom
                            ? '已载入: ${customName ?? '自定义字体'}${customSize.isNotEmpty ? ' ($customSize)' : ''}'
                            : '支持导入本地 .ttf 或 .otf 格式文件',
                        style: TextStyle(
                          fontSize: 11,
                          color: widget.theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const SizedBox(width: 28), // 与左侧单选对齐
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isImporting ? null : _pickAndImportFont,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 10,
                    ),
                    side: BorderSide(
                      color: activeColor.withValues(alpha: 0.35),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: _isImporting
                      ? SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: activeColor,
                          ),
                        )
                      : Icon(
                          hasCustom
                              ? Icons.refresh_rounded
                              : Icons.file_upload_outlined,
                          size: 15,
                          color: activeColor,
                        ),
                  label: Text(
                    hasCustom ? '更换字体文件' : '导入字体 (.ttf/.otf)',
                    style: TextStyle(
                      fontSize: 11,
                      color: activeColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (hasCustom) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '清除自定义字体',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: Colors.redAccent,
                  ),
                  onPressed: () async {
                    await AppSettings.instance.removeCustomFont();
                    setState(() {
                      _selectedMode = AppFontMode.noto;
                    });
                    if (mounted) {
                      ToastHelper.show(
                        context,
                        '已清除自定义字体',
                        type: ToastType.info,
                      );
                    }
                  },
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
