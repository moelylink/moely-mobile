import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../utils/toast_helper.dart';
import '../utils/cache_helper.dart';
import '../services/url_handler_service.dart';
import '../services/widget_service.dart';
import '../services/kanban_service.dart';
import '../services/user_agent_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/auth_service.dart';
import 'kanban_screen.dart';



class WidgetStoreScreen extends StatefulWidget {
  const WidgetStoreScreen({super.key});

  @override
  State<WidgetStoreScreen> createState() => _WidgetStoreScreenState();
}

class _RomGuidance {
  final String title;
  final String permissionDesc;
  final String manualSteps;

  const _RomGuidance({
    required this.title,
    required this.permissionDesc,
    required this.manualSteps,
  });
}

class _WidgetStoreScreenState extends State<WidgetStoreScreen> {
  bool _isPremiumUnlocked = false;
  bool _isLoadingPremium = true;
  Map<String, String>? _romInfo;

  void _refreshGalleryAccess() {
    final unlocked = KanbanService.instance.isCustomGalleryUnlocked;
    if (mounted && _isPremiumUnlocked != unlocked) {
      setState(() => _isPremiumUnlocked = unlocked);
    }
  }

  @override
  void dispose() {
    KanbanService.instance.removeListener(_refreshGalleryAccess);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    KanbanService.instance.addListener(_refreshGalleryAccess);
    _checkPremiumStatus();
    _initRomInfoAndCheckPermission();
  }

  Future<void> _checkPremiumStatus() async {
    final unlocked = KanbanService.instance.isCustomGalleryUnlocked;
    if (mounted) {
      setState(() {
        _isPremiumUnlocked = unlocked;
        _isLoadingPremium = false;
      });
    }
  }

  Future<bool> _unlockCustomGalleryWithStars() async {
    if (!WidgetService.isPlatformAndroid) {
      ToastHelper.show(context, '当前平台不支持添加桌面小组件', type: ToastType.warning);
      return false;
    }
    setState(() {
      _isLoadingPremium = true;
    });
    final success = await KanbanService.instance.unlockCustomGallery();
    if (mounted) {
      setState(() {
        _isPremiumUnlocked = KanbanService.instance.isCustomGalleryUnlocked;
        _isLoadingPremium = false;
      });
      if (success) {
        ToastHelper.show(context, '已消耗 ${KanbanService.customGalleryUnlockCost.toInt()} 颗星星，DIY 自定义画廊解锁成功！', type: ToastType.success);
      } else {
        ToastHelper.show(
          context,
          KanbanService.instance.warning ?? '萌哩小屋星星不足 ${KanbanService.customGalleryUnlockCost.toInt()} 颗，请先去小屋攒星星~',
          type: ToastType.warning,
        );
      }
    }
    return success;
  }

  Future<void> _initRomInfoAndCheckPermission() async {
    if (!WidgetService.isPlatformAndroid) return;
    final info = await WidgetService.getDeviceRomInfo();
    if (mounted) {
      setState(() {
        _romInfo = info;
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final supportDir = await getApplicationSupportDirectory();
        final flagFile = File('${supportDir.path}/settings/widget_perm_prompt_shown.flag');
        final alreadyShown = flagFile.existsSync();
        final hasPermission = await WidgetService.checkShortcutPermission();
        
        // 若尚未授权或首次进入小部件商城，主动弹出授权引导对话框
        if (!hasPermission || !alreadyShown) {
          if (!alreadyShown) {
            try {
              flagFile.createSync(recursive: true);
            } catch (_) {}
          }
          if (mounted) {
            final romName = _romInfo != null && _romInfo!['romType'] != 'other'
                ? _romInfo!['romName']!
                : '';
            final dialogTitle = romName.isNotEmpty ? '$romName 桌面小组件授权提示' : '桌面小组件授权提示';
            _showPermissionGuidanceDialog(
              title: dialogTitle,
              isStartupPrompt: true,
            );
          }
        }
      } catch (e) {
        debugPrint('[WidgetStoreScreen] initRomInfo error: $e');
      }
    });
  }

  _RomGuidance _getRomGuidance() {
    final romType = _romInfo?['romType'] ?? 'other';
    switch (romType) {
      case 'coloros':
        return const _RomGuidance(
          title: 'OPPO ColorOS / OnePlus / Realme',
          permissionDesc: 'ColorOS 系统会在两种情况下静默拦截添加小组件的请求：\n'
              '① 未开启「桌面快捷方式」权限（请前往设置开启）\n'
              '② 桌面布局已锁定（最常见原因）\n\n'
              '解除桌面锁定：长按桌面空白处 → 点击右上角🔒图标（或进入「桌面设置」→ 关闭「锁定布局」），解锁后再添加即可。',
          manualSteps: '在桌面双指捏合或长按空白处 → 点击「微件」（注意选择「微件」而非系统卡片）→ 找到「萌哩」即可拖动添加至桌面。',
        );
      case 'originos':
        return const _RomGuidance(
          title: 'vivo OriginOS / iQOO',
          permissionDesc: 'OriginOS 系统会在两种情况下静默拦截添加小组件的请求：\n'
              '① 未开启「桌面快捷方式」权限（请前往设置开启）\n'
              '② 桌面布局已锁定（最常见原因）\n\n'
              '解除桌面锁定：长按桌面空白处 → 进入「桌面设置」→ 关闭「锁定布局」，解锁后再添加即可。',
          manualSteps: '长按桌面空白处 -> 进入「原子组件」-> 滑到底部点击「经典组件 / 安卓微件」-> 找到「萌哩」添加。',
        );
      case 'hyperos':
        return const _RomGuidance(
          title: '小米 HyperOS / MIUI',
          permissionDesc: 'HyperOS / MIUI 系统默认禁止应用创建桌面快捷方式。必须在应用权限设置中将「桌面快捷方式」权限手动设为「始终允许」。',
          manualSteps: '长按桌面空白处或双指捏合 -> 点击「添加小部件」-> 滑到底部「支持小部件的应用 / 安卓小部件」-> 找到「萌哩」添加。',
        );
      case 'magicos':
        return const _RomGuidance(
          title: '荣耀 MagicOS',
          permissionDesc: 'MagicOS 默认对第三方桌面小部件有安全限制。请在荣耀手机管家或系统权限管理中允许「桌面快捷方式」权限，并确认主屏幕未锁定。',
          manualSteps: '在桌面双指捏合或长按空白处 -> 点击「卡片」并切换至「窗口小工具」-> 找到「萌哩」小组件拖动至桌面。',
        );
      case 'harmonyos':
        return const _RomGuidance(
          title: '华为 HarmonyOS / EMUI',
          permissionDesc: 'HarmonyOS 默认对桌面微件有防护管控。请进入系统应用权限管理，确认已开启「创建桌面快捷方式」权限。',
          manualSteps: '桌面双指捏合 -> 点击「服务卡片」并切换至「窗口小工具」-> 滑动找到经典微件中的「萌哩」添加。',
        );
      case 'oneui':
        return const _RomGuidance(
          title: '三星 One UI',
          permissionDesc: 'One UI 原生支持桌面微件。若添加失败，请确认「萌哩」未处于系统「深度休眠」列表，并在主屏幕设置中确认未开启「锁定主屏幕布局」。',
          manualSteps: '长按桌面空白处 -> 点击底部「微件 (Widgets)」-> 展开「萌哩」列表并长按拖动到桌面合适位置。',
        );
      default:
        return const _RomGuidance(
          title: 'Android 系统桌面',
          permissionDesc: '部分定制系统默认限制应用向桌面添加组件。如无法自动弹出添加弹窗，请检查是否已在系统设置中授予「创建桌面快捷方式」权限，且桌面未开启「锁定桌面布局」。',
          manualSteps: '• ColorOS / Realme：桌面双指捏合 -> 点击「微件」-> 找到「萌哩」添加；\n• OriginOS：桌面长按 ->「原子组件」-> 底部「经典组件 / 微件」-> 找到「萌哩」；\n• HyperOS / MIUI：桌面长按 ->「添加小部件」-> 底部「支持小部件的应用」-> 找到「萌哩」；\n• MagicOS：桌面双指捏合 ->「卡片」->「窗口小工具」-> 找到「萌哩」；\n• One UI：桌面长按 ->「微件」-> 展开「萌哩」长按拖出。',
        );
    }
  }

  void _showManualAddGuide() {
    if (!mounted) return;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final guidance = _getRomGuidance();
    final romType = _romInfo?['romType'] ?? 'other';
    final isColoros = romType == 'coloros';

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
          title: Row(
            children: [
              Icon(Icons.touch_app_rounded, color: theme.colorScheme.primary, size: 24),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('请手动添加小组件', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          content: SizedBox(
            width: MediaQuery.of(context).size.width * 0.85,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      isColoros
                          ? '您的 OPPO/OnePlus/Realme 系统限制了第三方应用自动弹出添加小组件对话框，需要手动从桌面添加。'
                          : '您的 vivo/iQOO 系统限制了第三方应用自动弹出添加小组件对话框，需要手动从桌面添加。',
                      style: TextStyle(fontSize: 12, height: 1.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.75)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '手动添加步骤：',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    guidance.manualSteps,
                    style: TextStyle(fontSize: 13, height: 1.6, color: theme.colorScheme.onSurface.withValues(alpha: 0.75)),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('知道了', style: TextStyle(color: isDark ? Colors.white70 : Colors.black54)),
            ),
          ],
        );
      },
    );
  }

  void _showPermissionGuidanceDialog({
    required String title,
    bool isStartupPrompt = false,
  }) {
    if (!mounted) return;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final guidance = _getRomGuidance();
    final isSpecificRom = _romInfo != null && _romInfo!['romType'] != 'other';

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
          title: Row(
            children: [
              Icon(Icons.dashboard_customize_rounded, color: theme.colorScheme.primary, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: MediaQuery.of(context).size.width * 0.85,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                if (isSpecificRom) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '已适配当前系统：${guidance.title}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  '系统权限说明：',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  guidance.permissionDesc,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  isSpecificRom ? '推荐添加方式（手动添加）：' : '主流定制系统手动添加指引：',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  guidance.manualSteps,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
        ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                isStartupPrompt ? '我知道了' : '关闭',
                style: TextStyle(color: isDark ? Colors.white70 : Colors.black54),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                WidgetService.openShortcutPermissionSettings();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('前往设置允许权限'),
            ),
          ],
        );
      },
    );
  }

  void _handlePinWidget(String providerName, String widgetName) async {
    if (!WidgetService.isPlatformAndroid) {
      ToastHelper.show(context, '当前平台不支持添加桌面小组件', type: ToastType.warning);
      return;
    }

    final romType = _romInfo?['romType'] ?? 'other';

    // ColorOS / OriginOS：Launcher 有 widget 白名单机制（WidgetControlHelper），
    // 第三方 app 默认不在白名单中，requestPinAppWidget 会被 AddItemActivity 在 onCreate 阶段
    // 直接静默 finish()，无法触发系统弹窗。直接走手动引导。
    if (romType == 'coloros' || romType == 'originos') {
      _showManualAddGuide();
      return;
    }

    final hasPermission = await WidgetService.checkShortcutPermission();
    if (!hasPermission) {
      if (!mounted) return;
      _showPermissionGuidanceDialog(title: '需要桌面快捷方式权限');
      return;
    }

    // 等待 BottomSheet/Dialog 关闭动画结束，确保 Activity window focus 完全归还
    await Future.delayed(const Duration(milliseconds: 320));
    if (!mounted) return;

    print('[WidgetStoreScreen] Requesting pinWidget for providerName: $providerName');
    final success = await WidgetService.pinWidget(providerName);
    print('[WidgetStoreScreen] pinWidget returned: $success');
    if (mounted) {
      if (success) {
        ToastHelper.show(context, '请在系统底部弹窗中点击「添加」即可固定到桌面', type: ToastType.success);
      } else {
        final guidance = _getRomGuidance();
        final isSpecificRom = _romInfo != null && _romInfo!['romType'] != 'other';
        showDialog(
          context: context,
          builder: (context) {
            final theme = Theme.of(context);
            final isDark = theme.brightness == Brightness.dark;
            return AlertDialog(
              backgroundColor: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              insetPadding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
              title: const Text('系统桌面未响应', style: TextStyle(fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.85,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('未能自动调起系统添加弹窗。\n'),
                      if (isSpecificRom) ...[
                        Text('【${guidance.title} 专属说明】', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(guidance.permissionDesc, style: const TextStyle(fontSize: 13, height: 1.4)),
                        const SizedBox(height: 10),
                        const Text('请按下方指引手动添加：', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(guidance.manualSteps, style: const TextStyle(fontSize: 13, height: 1.4)),
                      ] else ...[
                        const Text('说明与排查：\n1. 请检查是否已授予应用「桌面快捷方式」权限，并确认桌面未开启「锁定桌面布局」；\n2. 建议通过桌面空白处长按选择「小部件/微件」手动添加。'),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    '好的',
                    style: TextStyle(color: isDark ? Colors.white70 : Colors.black54),
                  ),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    WidgetService.openShortcutPermissionSettings();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('检查权限设置'),
                ),
              ],
            );
          },
        );
      }
    }
  }

  void _showDailyImageOptions(BuildContext context, ThemeData theme, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 15,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '选择组件样式',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 18),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '萌哩每日一图提供两种不同比例的桌面小组件',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              
              // Option 2: DailyImagePortraitProvider
              _buildOptionCard(
                theme: theme,
                isDark: isDark,
                title: '精美竖屏大卡 (2 × 3)',
                subtitle: '适合纵向较长的小组件，展示完美的竖屏人物美图',
                icon: Icons.smartphone_rounded,
                color: const Color(0xFF29B6F6),
                onTap: () {
                  Navigator.pop(context);
                  _handlePinWidget('DailyImagePortraitProvider', '竖屏比例每日一图');
                },
              ),
              const SizedBox(height: 12),

              // Option 3: DailyImageLandscapeProvider
              _buildOptionCard(
                theme: theme,
                isDark: isDark,
                title: '横屏大卡 (3 × 2)',
                subtitle: '宽屏横版比例，适合展示横幅二次元插画',
                icon: Icons.crop_original_rounded,
                color: const Color(0xFFFF7043),
                onTap: () {
                  Navigator.pop(context);
                  _handlePinWidget('DailyImageLandscapeProvider', '横屏比例每日一图');
                },
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  void _showPetWidgetOptions(BuildContext context, ThemeData theme, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 15,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Icon(Icons.pets_rounded, size: 54, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                '添加萌哩小屋桌宠小组件',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 18),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '萌哩小屋桌面组件已免费开放！添加到手机桌面后可实时展示萌宠状态与互动气泡。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  _handlePinWidget('PetWidgetProvider', '桌面萌宠');
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('添加到手机桌面', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  void _showGalleryUnlockOptions(BuildContext context, ThemeData theme, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final currentStars = KanbanService.instance.collectedStars;
            final requiredStars = KanbanService.customGalleryUnlockCost;
            final hasEnoughStars = currentStars >= requiredStars;

            return Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 15,
                    offset: const Offset(0, -5),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Icon(Icons.photo_library_rounded, size: 54, color: Colors.amber.shade600),
                  const SizedBox(height: 16),
                  Text(
                    '解锁 DIY 自定义画廊',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 18),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '需要花费 ${requiredStars.toInt()} 颗萌哩小屋星星解锁！解锁后可在桌面轮播展示您的本地相册图片。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.star_rounded, color: Colors.amber, size: 20),
                        const SizedBox(width: 6),
                        Text(
                          '当前萌哩小屋星星：${currentStars.toStringAsFixed(1)} / ${requiredStars.toInt()}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: isDark ? Colors.amber.shade200 : Colors.amber.shade900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (hasEnoughStars)
                    ElevatedButton(
                      onPressed: _isLoadingPremium
                          ? null
                          : () async {
                              setModalState(() {});
                              final success = await _unlockCustomGalleryWithStars();
                              if (modalContext.mounted && success) {
                                Navigator.pop(modalContext);
                                if (context.mounted) {
                                  _showGalleryConfigOptions(context, theme, isDark);
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: _isLoadingPremium
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text(
                              '消耗 ${requiredStars.toInt()} 颗星星解锁',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                    )
                  else
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(modalContext);
                        if (!AuthService.instance.isLoggedIn || AuthService.instance.userId.isEmpty) {
                          ToastHelper.show(context, '请先登录后进入萌哩小屋攒星星~', type: ToastType.warning);
                          return;
                        }
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const KanbanScreen()),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.colorScheme.primary,
                        foregroundColor: theme.colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('星星不足，去萌哩小屋攒星星', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  const SizedBox(height: 16),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showColorCardOptions(BuildContext context, ThemeData theme, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 15,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '色彩灵感卡 (4 × 1)',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 18),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '每日提取精选插画的主题灵感色板，桌面点击一键复制色值',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),

              // Mock Preview of the 4x1 Color Card Widget
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1E24),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    // Mock Thumbnail
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF9800).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.palette_rounded, color: Color(0xFFFF9800), size: 24),
                    ),
                    const SizedBox(width: 10),
                    // Right Content
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Text(
                                '色彩灵感',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                              ),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '画师: 精选插画',
                                  style: TextStyle(color: Color(0xFFAAAAAA), fontSize: 10),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '点色块复制',
                                style: TextStyle(color: Color(0x77FFFFFF), fontSize: 9),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          // 5 Color Swatches
                          Row(
                            children: const [
                              _ColorSwatchPreview(color: Color(0xFFFF7675), hex: '#FF7675'),
                              SizedBox(width: 4),
                              _ColorSwatchPreview(color: Color(0xFF74B9FF), hex: '#74B9FF'),
                              SizedBox(width: 4),
                              _ColorSwatchPreview(color: Color(0xFF55EFC4), hex: '#55EFC4'),
                              SizedBox(width: 4),
                              _ColorSwatchPreview(color: Color(0xFFFDCB6E), hex: '#FDCB6E'),
                              SizedBox(width: 4),
                              _ColorSwatchPreview(color: Color(0xFFA29BFE), hex: '#A29BFE'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Feature details list
              _buildFeatureRow(theme, Icons.auto_awesome_rounded, '自动提取', '每日自动量化提取当日精选二次元插画的 5 个主色调'),
              const SizedBox(height: 10),
              _buildFeatureRow(theme, Icons.touch_app_rounded, '桌面取色', '在手机桌面上轻触任一色块，HEX 格式色值直接写入剪贴板'),
              const SizedBox(height: 10),
              _buildFeatureRow(theme, Icons.image_search_rounded, '反查原图', '点击左侧缩略图直达原图详情页，查看大图与画师主页'),
              const SizedBox(height: 24),

              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _handlePinWidget('ColorCardWidgetProvider', '色彩灵感卡');
                },
                icon: const Icon(Icons.add_to_home_screen_rounded),
                label: const Text('添加到桌面 (4 × 1)', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFeatureRow(ThemeData theme, IconData icon, String title, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 2),
              Text(desc, style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.6), height: 1.3)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOptionCard({
    required ThemeData theme,
    required bool isDark,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.colorScheme.onSurface.withValues(alpha: 0.06)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: theme.colorScheme.onSurface.withValues(alpha: 0.3)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final mockWidgets = [
      {
        'title': '萌哩每日一图',
        'desc': '每日精选二次元插画，支持竖屏与横屏。',
        'price': '免费',
        'color': const Color(0xFFAB47BC),
        'icon': Icons.image_rounded,
        'type': 'daily_image',
      },
      {
        'title': '桌面萌宠',
        'desc': '桌面查看萌宠状态，支持喂食与摸头互动。',
        'price': '免费',
        'color': const Color(0xFFFF7043),
        'icon': Icons.assistant_rounded,
        'type': 'pet_board',
      },
      {
        'title': 'DIY自定义画廊',
        'desc': '挑选本地图片在桌面轮播，定制专属相册。',
        'price': _isPremiumUnlocked
            ? '已解锁'
            : '${KanbanService.customGalleryUnlockCost.toInt()} 解锁',
        'hasStar': !_isPremiumUnlocked,
        'color': const Color(0xFF66BB6A),
        'icon': Icons.photo_library_rounded,
        'type': 'custom_gallery',
      },
      {
        'title': '色彩灵感卡',
        'desc': '提取精选插画配色色板，点击一键复制色值。',
        'price': '免费',
        'color': const Color(0xFFFF9800),
        'icon': Icons.color_lens_rounded,
        'type': 'color_card',
      },
      {
        'title': '画师动态订阅',
        'desc': '在桌面关注订阅画师的最新作品动态。',
        'price': '敬请期待',
        'color': const Color(0xFF29B6F6),
        'icon': Icons.rss_feed_rounded,
        'type': 'rss_feed',
      },
    ];

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('小组件商城', style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline_rounded),
            tooltip: '权限与添加指引',
            onPressed: () {
              final romName = _romInfo != null && _romInfo!['romType'] != 'other'
                  ? _romInfo!['romName']!
                  : '';
              final dialogTitle = romName.isNotEmpty ? '$romName 桌面小组件授权与添加指引' : '桌面小组件授权与添加指引';
              _showPermissionGuidanceDialog(
                title: dialogTitle,
                isStartupPrompt: false,
              );
            },
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          // Banner Section
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.fromLTRB(8, 16, 8, 16),
              height: 150,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.colorScheme.primary,
                    theme.colorScheme.secondary,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    right: -20,
                    bottom: -20,
                    child: Icon(
                      Icons.widgets_rounded,
                      size: 160,
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          '让桌面跃然指尖',
                          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '下载并设置 iOS & Android 原生桌面小部件，精美二次元插图一触即达。',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: !_isPremiumUnlocked
                  ? _buildGalleryUnlockBanner(theme)
                  : _buildGalleryUnlockedBadge(),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text(
                '精选小部件',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),

          // Widgets list
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final widgetItem = mockWidgets[index];
                  final title = widgetItem['title'].toString();
                  final desc = widgetItem['desc'].toString();
                  final price = widgetItem['price'].toString();
                  final hasStar = widgetItem['hasStar'] == true;
                  final color = widgetItem['color'] as Color;
                  final icon = widgetItem['icon'] as IconData;
                  final type = widgetItem['type'].toString();

                  return Card(
                    margin: const EdgeInsets.only(bottom: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        onTap: () {
                          if (type == 'daily_image') {
                            _showDailyImageOptions(context, theme, isDark);
                          } else if (type == 'pet_board') {
                            _showPetWidgetOptions(context, theme, isDark);
                          } else if (type == 'custom_gallery') {
                            if (!_isPremiumUnlocked) {
                              _showGalleryUnlockOptions(context, theme, isDark);
                            } else {
                              _showGalleryConfigOptions(context, theme, isDark);
                            }
                          } else if (type == 'color_card') {
                            _showColorCardOptions(context, theme, isDark);
                          } else {
                            final rootContext = UrlHandlerService.navigatorKey.currentContext ?? context;
                            ToastHelper.show(rootContext, '$title 小部件正在开发中，敬请期待！', type: ToastType.warning);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // Widget Icon Placeholder
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(icon, color: color, size: 28),
                              ),
                              const SizedBox(width: 16),

                              // Widget Details
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            title,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: hasStar
                                                ? Colors.amber.withValues(alpha: 0.16)
                                                : type == 'rss_feed'
                                                    ? theme.colorScheme.onSurface.withValues(alpha: 0.06)
                                                    : color.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (hasStar) ...[
                                                Icon(
                                                  Icons.star_rounded,
                                                  size: 13,
                                                  color: Colors.amber.shade700,
                                                ),
                                                const SizedBox(width: 2),
                                              ],
                                              Text(
                                                price,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: hasStar
                                                      ? Colors.amber.shade800
                                                      : type == 'rss_feed'
                                                          ? theme.colorScheme.onSurface.withValues(alpha: 0.5)
                                                          : color,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      desc,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
                childCount: mockWidgets.length,
              ),
            ),
          ),
          
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  Future<void> _handleGalleryUnlockTap() async {
    final requiredStars = KanbanService.customGalleryUnlockCost;
    if (KanbanService.instance.collectedStars < requiredStars) {
      ToastHelper.show(
        context,
        '萌哩小屋星星不足 ${requiredStars.toInt()} 颗（当前 ${KanbanService.instance.collectedStars.toStringAsFixed(1)} 颗），快去小屋攒星星吧~',
        type: ToastType.warning,
      );
      if (AuthService.instance.isLoggedIn && AuthService.instance.userId.isNotEmpty) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const KanbanScreen()),
        );
        if (mounted) {
          setState(() {
            _isPremiumUnlocked = KanbanService.instance.isCustomGalleryUnlocked;
          });
        }
      }
      return;
    }
    await _unlockCustomGalleryWithStars();
  }

  Widget _buildGalleryUnlockBanner(ThemeData theme) {
    final requiredStars = KanbanService.customGalleryUnlockCost;
    final currentStars = KanbanService.instance.collectedStars;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.colorScheme.primary, theme.colorScheme.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.photo_library_rounded, color: Colors.white, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '解锁 DIY 自定义画廊',
                  style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '萌哩小屋桌面组件已免费开放！消耗 ${requiredStars.toInt()} 颗萌哩小屋星星即可解锁 DIY 自定义相册轮播画廊（当前星星：${currentStars.toStringAsFixed(1)}）。',
            style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _isLoadingPremium ? null : _handleGalleryUnlockTap,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: theme.colorScheme.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            child: Text(
              currentStars >= requiredStars
                  ? '消耗 ${requiredStars.toInt()} 颗星星解锁'
                  : '星星不足 ${requiredStars.toInt()} 颗，去萌哩小屋攒星星',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGalleryUnlockedBadge() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF66BB6A).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF66BB6A).withValues(alpha: 0.3)),
      ),
      child: const Row(
        children: [
          Icon(Icons.stars_rounded, color: Color(0xFF66BB6A), size: 24),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DIY 自定义画廊已解锁',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF66BB6A)),
                ),
                SizedBox(height: 2),
                Text(
                  '萌哩小屋桌面组件已免费开放，自定义画廊功能已可用。',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

  void _showGalleryConfigOptions(BuildContext context, ThemeData theme, bool isDark, {int? widgetId}) async {
    final config = await WidgetService.getGalleryConfig(widgetId: widgetId);
    List<String> currentImages = List<String>.from(config['images'] ?? []);
    final rawTitle = (config['title']?.toString() ?? '').trim();
    String currentTitle = rawTitle.isNotEmpty ? rawTitle : '自定义画廊';
    int currentScale = config['scale'] ?? 6;
    
    final titleController = TextEditingController(text: currentTitle);
    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    widgetId != null ? '配置画廊小组件 (#$widgetId)' : '配置默认画廊图片',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 18),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  
                  // Title Setting
                  TextField(
                    controller: titleController,
                    decoration: InputDecoration(
                      labelText: '组件自定义标题',
                      hintText: '例如：动漫美图、我的收藏',
                      prefixIcon: const Icon(Icons.edit_note_rounded),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 16),
                  
                  // Scale Mode Setting
                  Row(
                    children: [
                      Text(
                        '显示模式：',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface.withValues(alpha: 0.7)),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('裁剪填充'),
                        selected: currentScale == 6,
                        onSelected: (selected) {
                          if (selected) setState(() => currentScale = 6);
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('完整展示'),
                        selected: currentScale == 3,
                        onSelected: (selected) {
                          if (selected) setState(() => currentScale = 3);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  
                  // Buttons to add images
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final pickedPaths = await _pickLocalImages();
                            if (pickedPaths.isNotEmpty) {
                              setState(() {
                                currentImages.addAll(pickedPaths);
                              });
                            }
                          },
                          icon: const Icon(Icons.add_photo_alternate_rounded),
                          label: const Text('添加本地'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final chosenFavUrls = await _pickFromFavorites(context, theme, isDark);
                            if (chosenFavUrls.isNotEmpty) {
                              setState(() {
                                currentImages.addAll(chosenFavUrls);
                              });
                            }
                          },
                          icon: const Icon(Icons.star_rounded),
                          label: const Text('从收藏夹'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  
                  // Images Grid View
                  Expanded(
                    child: currentImages.isEmpty
                        ? Center(
                            child: Text(
                              '暂未添加图片，请从上方选择图片',
                              style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.4)),
                            ),
                          )
                        : GridView.builder(
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                            ),
                            itemCount: currentImages.length,
                            itemBuilder: (context, index) {
                              final imgPath = currentImages[index];
                              final isLocal = !imgPath.startsWith('http');
                              return Stack(
                                children: [
                                  Positioned.fill(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: isLocal
                                          ? Image.file(File(imgPath), fit: BoxFit.cover)
                                          : CachedNetworkImage(
                                              cacheManager: AppImageCacheManager(),
                                              imageUrl: imgPath,
                                              httpHeaders: UserAgentService.headers,
                                              fit: BoxFit.cover,
                                              placeholder: (context, url) => Container(
                                                color: Colors.grey.withValues(alpha: 0.2),
                                                child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                              ),
                                              errorWidget: (context, url, error) => const Icon(Icons.broken_image),
                                            ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 4,
                                    top: 4,
                                    child: GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          currentImages.removeAt(index);
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: const BoxDecoration(
                                          color: Colors.black54,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.close, color: Colors.white, size: 16),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                  
                  const SizedBox(height: 16),
                  
                  // Action buttons
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () async {
                            final finalTitle = titleController.text.trim().isNotEmpty
                                ? titleController.text.trim()
                                : '自定义画廊';
                            final success = await WidgetService.setGalleryImages(
                              currentImages,
                              widgetId: widgetId,
                              title: finalTitle,
                              scale: currentScale,
                            );
                            if (context.mounted) {
                              Navigator.pop(context);
                              if (success) {
                                ToastHelper.show(context, '保存画廊配置成功！', type: ToastType.success);
                                if (widgetId == null) {
                                  _handlePinWidget('GalleryWidgetProvider', 'DIY自定义画廊');
                                }
                              } else {
                                ToastHelper.show(context, '保存失败，请重试', type: ToastType.error);
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: Text(widgetId != null ? '应用修改' : '保存并添加', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<List<String>> _pickLocalImages() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
        allowMultiple: true,
      );
      if (result != null && result.paths.isNotEmpty) {
        final docDir = await getApplicationDocumentsDirectory();
        final galleryDir = Directory('${docDir.path}/gallery_images');
        if (!galleryDir.existsSync()) {
          galleryDir.createSync(recursive: true);
        }
        
        List<String> copiedPaths = [];
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        for (int i = 0; i < result.paths.length; i++) {
          final path = result.paths[i];
          if (path != null) {
            final file = File(path);
            final fileName = file.uri.pathSegments.last;
            final targetFile = File('${galleryDir.path}/${timestamp}_${i}_$fileName');
            await file.copy(targetFile.path);
            copiedPaths.add(targetFile.path);
          }
        }
        return copiedPaths;
      }
    } catch (e) {
      print('Error picking local images: $e');
    }
    return [];
  }

  Future<List<String>> _pickFromFavorites(BuildContext context, ThemeData theme, bool isDark) async {
    List<dynamic> bookmarks = [];
    String imagesDirPath = '';
    
    final favDir = await CacheHelper.getFavoritesCacheDir();
    imagesDirPath = '${favDir.path}/images';
    final jsonFile = File('${favDir.path}/favorites.json');
    
    if (AuthService.instance.isLoggedIn) {
      if (!context.mounted) return [];
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('正在同步收藏夹...'),
                ],
              ),
            ),
          ),
        ),
      );
      
      try {
        final supabase = Supabase.instance.client;
        final userId = supabase.auth.currentUser?.id;
        if (userId != null) {
          final response = await supabase
              .from('bookmarks')
              .select('id, url, image, created_at')
              .eq('user_id', userId)
              .order('created_at', ascending: false);
          
          final List<dynamic> cloudBookmarks = response as List;
          await jsonFile.writeAsString(json.encode(cloudBookmarks));
          bookmarks = cloudBookmarks;
        }
      } catch (e) {
        print('Error syncing favorites from cloud: $e');
        // Fallback to local cache if sync fails
        try {
          if (jsonFile.existsSync()) {
            final content = await jsonFile.readAsString();
            bookmarks = json.decode(content) as List<dynamic>;
          }
        } catch (_) {}
      } finally {
        if (context.mounted) {
          Navigator.pop(context);
        }
      }
    } else {
      try {
        if (jsonFile.existsSync()) {
          final content = await jsonFile.readAsString();
          bookmarks = json.decode(content) as List<dynamic>;
        }
      } catch (e) {
        print('Error reading favorites: $e');
      }
    }

    if (bookmarks.isEmpty) {
      if (context.mounted) {
        ToastHelper.show(context, '您的收藏夹是空的，请先收藏美图！', type: ToastType.warning);
      }
      return [];
    }

    if (!context.mounted) return [];

    List<String> selectedPaths = [];
    final result = await showDialog<List<String>>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('选择收藏的图片', style: TextStyle(fontWeight: FontWeight.bold)),
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              content: SizedBox(
                width: double.maxFinite,
                height: 400,
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: bookmarks.length,
                  itemBuilder: (context, index) {
                    final item = bookmarks[index];
                    final id = item['id'].toString();
                    final imageUrl = item['image'].toString();
                    
                    final localFile = File('$imagesDirPath/$id.jpg');
                    final isOffline = localFile.existsSync();
                    final targetPath = isOffline ? localFile.path : imageUrl;
                    
                    final isSelected = selectedPaths.contains(targetPath);
                    
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          if (isSelected) {
                            selectedPaths.remove(targetPath);
                          } else {
                            selectedPaths.add(targetPath);
                          }
                        });
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: isSelected ? theme.colorScheme.primary : Colors.transparent,
                            width: 3,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: isOffline
                                    ? Image.file(localFile, fit: BoxFit.cover)
                                    : CachedNetworkImage(
                                        cacheManager: AppImageCacheManager(),
                                        imageUrl: imageUrl,
                                        httpHeaders: UserAgentService.headers,
                                        fit: BoxFit.cover,
                                        placeholder: (context, url) => Container(
                                          color: Colors.grey.withValues(alpha: 0.2),
                                          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                        ),
                                        errorWidget: (context, url, error) => const Icon(Icons.broken_image),
                                      ),
                              ),
                              if (isSelected)
                                Positioned(
                                  right: 4,
                                  top: 4,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.check, color: Colors.white, size: 14),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, <String>[]),
                  child: const Text('取消'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, selectedPaths),
                  child: const Text('确定'),
                ),
              ],
            );
          },
        );
      },
    );

    return result ?? [];
  }
}

class _ColorSwatchPreview extends StatelessWidget {
  final Color color;
  final String hex;

  const _ColorSwatchPreview({required this.color, required this.hex});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Tooltip(
        message: hex,
        child: Container(
          height: 22,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Colors.white.withValues(alpha: 0.15), width: 0.5),
          ),
        ),
      ),
    );
  }
}
