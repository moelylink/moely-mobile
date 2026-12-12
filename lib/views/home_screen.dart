import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'latest_tab.dart';
import 'random_tab.dart';
import 'explore_tab.dart';
import 'settings_tab.dart';
import 'mine_tab.dart';
import 'image_detail_screen.dart';
import '../models/image_item.dart';
import '../services/notice_service.dart';
import '../services/update_service.dart';
import '../services/url_handler_service.dart';
import '../services/quick_actions_service.dart';
import '../services/widget_service.dart';
import '../services/settings_service.dart';
import '../utils/notification_helper.dart';
import '../utils/permission_rationale_helper.dart';
import '../widgets/onboarding_coach_mark.dart';

class HomeScreen extends StatefulWidget {
  static final GlobalKey<HomeScreenState> homeKey = GlobalKey<HomeScreenState>();

  HomeScreen() : super(key: homeKey);

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  late PageController _pageController;
  bool _isAnimating = false;
  List<Widget>? _displayTabs;

  late AnimationController _pillController;
  late Animation<double> _pillPositionAnimation;
  double _pillFrom = 0.0;
  double _pillTo = 0.0;

  final List<GlobalKey> _tabKeys = List.generate(5, (_) => GlobalKey());
  final List<GlobalKey> _navItemKeys = List.generate(5, (_) => GlobalKey());
  OverlayEntry? _onboardingOverlayEntry;
  bool _isDetailTourOpen = false;
  bool _pendingStartupChecks = false;

  late final List<Widget> _tabs = [
    LatestTab(), // Latest Tab (internally uses LatestTab.latestTabKey)
    ExploreTab(key: _tabKeys[1]), // Explore Category / Search
    RandomTab(key: _tabKeys[2]), // Native Random Staggered Grid
    SettingsTab(key: _tabKeys[3]), // Native Settings Tab
    MineTab(key: _tabKeys[4]), // Native Mine/Profile Tab
  ];

  void _animatePillTo(int targetIndex) {
    final currentPos = _pillPositionAnimation.value;
    if ((currentPos - targetIndex.toDouble()).abs() < 0.001 &&
        (_pillTo - targetIndex.toDouble()).abs() < 0.001) {
      return;
    }
    _pillFrom = currentPos;
    _pillTo = targetIndex.toDouble();
    _pillPositionAnimation = Tween<double>(
      begin: _pillFrom,
      end: _pillTo,
    ).animate(
      CurvedAnimation(
        parent: _pillController,
        curve: Curves.easeOutCubic,
      ),
    );
    _pillController.forward(from: 0.0);
  }

  Future<void> switchTab(int index) async {
    if (!mounted || _isAnimating || index == _currentIndex) return;

    FocusScope.of(context).unfocus();

    final int fromIndex = _currentIndex;
    final int toIndex = index;
    final int distance = (toIndex - fromIndex).abs();

    if (!_pageController.hasClients) {
      setState(() {
        _currentIndex = toIndex;
      });
      _animatePillTo(toIndex);
      return;
    }

    if (distance == 1) {
      setState(() {
        _currentIndex = toIndex;
        _isAnimating = true;
      });
      _animatePillTo(toIndex);
      await _pageController.animateToPage(
        toIndex,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      if (mounted) {
        setState(() {
          _isAnimating = false;
        });
      }
    } else {
      final tempTabs = List<Widget>.from(_tabs);
      final int tempTargetIndex = toIndex > fromIndex ? fromIndex + 1 : fromIndex - 1;

      // Place the target tab at the adjacent index
      tempTabs[tempTargetIndex] = _tabs[toIndex];

      // Put placeholders at all other indices to prevent duplicate widgets in the tree
      for (int i = 0; i < tempTabs.length; i++) {
        if (i != fromIndex && i != tempTargetIndex) {
          tempTabs[i] = const SizedBox();
        }
      }

      setState(() {
        _currentIndex = toIndex;
        _displayTabs = tempTabs;
        _isAnimating = true;
      });
      _animatePillTo(toIndex);

      await _pageController.animateToPage(
        tempTargetIndex,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      if (mounted) {
        _pageController.jumpToPage(toIndex);
        setState(() {
          _displayTabs = null;
          _isAnimating = false;
        });
      }
    }
  }

  Future<void> _jumpToTabForOnboarding(int index) async {
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _currentIndex = index;
      _displayTabs = null;
      _isAnimating = true;
    });
    _animatePillTo(index);
    if (_pageController.hasClients) {
      _pageController.jumpToPage(index);
    }
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) {
      setState(() {
        _isAnimating = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = AppSettings.instance.hasSeenOnboarding
        ? AppSettings.instance.startupTabIndex.clamp(0, 2)
        : 0;
    _pageController = PageController(initialPage: _currentIndex);
    _pillController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _pillPositionAnimation = AlwaysStoppedAnimation<double>(_currentIndex.toDouble());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      UrlHandlerService.handlePendingUrl(context);
      QuickActionsService.handlePendingShortcut();
      if (!AppSettings.instance.hasSeenOnboarding) {
        if (mounted) {
          _pendingStartupChecks = true;
          startOnboardingTour();
        }
      } else {
        await _runStartupPermissionsAndChecks();
      }
    });
  }

  Future<void> _runStartupPermissionsAndChecks() async {
    await _requestPermissions();
    await _checkAndRequestShortcutPermission();
    await NoticeService.checkNotice();
    UpdateService.checkUpdate();
  }

  List<CoachMarkStep> _buildOnboardingSteps() {
    return [
      CoachMarkStep(
        tabIndex: 0,
        targetKey: _navItemKeys[0],
        icon: Icons.auto_awesome_rounded,
        title: '最新美图瀑布流',
        description: '实时浏览最新上架的二次元插画，卡片直接展示作品标题与画师名称。',
        borderRadius: 28,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      ),
      CoachMarkStep(
        tabIndex: 0,
        targetKey: LatestTab.paginationPillKey,
        fallbackKey: LatestTab.refreshBtnKey,
        icon: Icons.refresh_rounded,
        title: '底部分页胶囊',
        description: '滑动浏览时底部会浮现分页胶囊，点击中间数字可输入指定页码直接跳页。',
        borderRadius: 30,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 0,
        targetKey: ImageDetailScreen.quickActionsKey,
        fallbackKey: ImageDetailScreen.scrollBodyKey,
        icon: Icons.wallpaper_rounded,
        title: '收藏、下载与设为壁纸',
        description: '图片右上角操作栏支持收藏、下载原图与一键设为桌面/锁屏壁纸；轻触图片可全屏浏览。',
        borderRadius: 22,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 0,
        targetKey: ImageDetailScreen.sourceBtnKey,
        fallbackKey: ImageDetailScreen.scrollBodyKey,
        icon: Icons.open_in_new_rounded,
        title: '查看作品原帖来源',
        description: '点击详情页右上角按钮，可直接打开该作品在 Pixiv 或 Twitter 的原始发布页面。',
        borderRadius: 26,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 0,
        targetKey: ImageDetailScreen.shareFabKey,
        fallbackKey: ImageDetailScreen.scrollBodyKey,
        icon: Icons.share_rounded,
        title: '一键分享美图',
        description: '点击右下角悬浮分享按钮，快速将喜爱的插画或作品链接分享给好友。',
        borderRadius: 30,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 0,
        targetKey: ImageDetailScreen.previewImageKey,
        fallbackKey: ImageDetailScreen.scrollBodyKey,
        icon: Icons.swap_vert_rounded,
        title: '上下拖拽连续浏览',
        description: '详情页底部上拉可随机加载下一张美图，顶部下拉可返回上一张，无需退出即可连续刷图。',
        borderRadius: 20,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 1,
        targetKey: ExploreTab.searchBarKey,
        fallbackKey: _navItemKeys[1],
        icon: Icons.search_rounded,
        title: '关键词搜索与高级筛选',
        description: '输入角色、作品、标签或画师名即可全局检索并记录历史。',
        borderRadius: 20,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 1,
        targetKey: ExploreTab.modulesKey,
        fallbackKey: _navItemKeys[1],
        icon: Icons.explore_rounded,
        title: '四大图库发现入口',
        description: '通过热门标签云与画师库精准找图；点击 Pixiv 或 Twitter 查看该来源的全部作品。',
        borderRadius: 20,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 2,
        targetKey: RandomTab.shuffleBtnKey,
        fallbackKey: _navItemKeys[2],
        icon: Icons.shuffle_rounded,
        title: '随机洗牌发现宝藏',
        description: '每次点击顶部打乱按钮或下拉刷新都会重新随机打乱全站图库，邂逅更多宝藏插画。',
        borderRadius: 24,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 4,
        targetKey: MineTab.cloudFavoritesCardKey,
        fallbackKey: _navItemKeys[4],
        icon: Icons.favorite_rounded,
        title: '云端收藏与离线看图',
        description: '收藏自动云端同步并离线缓存到本地；看过的作品会记录在「浏览历史」，数据仅保存在本地。',
        borderRadius: 24,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 4,
        targetKey: MineTab.localServicesCardKey,
        fallbackKey: _navItemKeys[4],
        icon: Icons.cabin_rounded,
        title: '小组件与萌哩小屋',
        description: '通过「我的小组件」把美图摆上桌面；进入「萌哩小屋」体验萌宠养成小游戏。',
        borderRadius: 24,
        padding: const EdgeInsets.all(6),
      ),
      CoachMarkStep(
        tabIndex: 3,
        targetKey: SettingsTab.browsingSettingsCardKey,
        fallbackKey: _navItemKeys[3],
        icon: Icons.settings_rounded,
        title: '定制看图体验与重温引导',
        description: '可自由切换无尽滚动/分页模式、瀑布流信息显示、标签自动翻译与缓存清理；在设置底部可随时重温本引导。',
        borderRadius: 24,
        padding: const EdgeInsets.all(6),
      ),
    ];
  }

  Future<void> _prepareOnboardingStep(int stepIndex, CoachMarkStep step) async {
    final bool needsDetail = stepIndex >= 2 && stepIndex <= 5;
    if (needsDetail) {
      if (!_isDetailTourOpen && mounted) {
        _isDetailTourOpen = true;
        final sampleImage = LatestTab.latestTabKey.currentState?.firstSampleImage ??
            MoelyImage(
              id: '100000',
              user: 'Moely',
              category: 'Pixiv',
              urls: '',
            );
        final route = PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 240),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, _, _) => ImageDetailScreen(
            image: sampleImage,
            isOnboardingTour: true,
          ),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(
            opacity: animation,
            child: child,
          ),
        );
        Navigator.of(context).push(route).then((_) {
          _isDetailTourOpen = false;
        });
        await Future.delayed(const Duration(milliseconds: 280));
        await WidgetsBinding.instance.endOfFrame;
      }
      return;
    }

    if (_isDetailTourOpen && mounted) {
      _isDetailTourOpen = false;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
        await Future.delayed(const Duration(milliseconds: 260));
      }
    }
    await _jumpToTabForOnboarding(step.tabIndex);
  }

  void startOnboardingTour() {
    if (!mounted || _onboardingOverlayEntry != null) return;
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    if (overlay == null) return;

    _onboardingOverlayEntry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: OnboardingCoachMarkOverlay(
          steps: _buildOnboardingSteps(),
          onSwitchTab: (index) => switchTab(index),
          onPrepareStep: _prepareOnboardingStep,
          onComplete: _finishOnboardingTour,
        ),
      ),
    );
    overlay.insert(_onboardingOverlayEntry!);
  }

  Future<void> _finishOnboardingTour() async {
    AppSettings.instance.setHasSeenOnboarding(true);
    if (_isDetailTourOpen && mounted) {
      _isDetailTourOpen = false;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
    _onboardingOverlayEntry?.remove();
    _onboardingOverlayEntry = null;
    if (!mounted) return;
    switchTab(0);
    if (_pendingStartupChecks) {
      _pendingStartupChecks = false;
      await _runStartupPermissionsAndChecks();
    }
  }

  @override
  void dispose() {
    _onboardingOverlayEntry?.remove();
    _onboardingOverlayEntry = null;
    _pillController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    try {
      if ((Platform.isAndroid || Platform.isIOS) && mounted) {
        final storageStatus = await Permission.storage.status;
        final photosStatus = await Permission.photos.status;
        final needsMediaPermission =
            !storageStatus.isGranted && !photosStatus.isGranted;

        if (needsMediaPermission && mounted) {
          await PermissionRationaleHelper.runWithRationale(
            context: context,
            icon: Icons.photo_library_rounded,
            title: '存储与相册权限说明',
            description: '用于将喜欢的二次元原图保存至本地相册、管理下载目录以及导入自定义字体文件。',
            action: () async {
              await Permission.storage.request();
              await Permission.photos.request();
            },
          );
        }

        final notificationStatus = await Permission.notification.status;
        if (!notificationStatus.isGranted && mounted) {
          await PermissionRationaleHelper.runWithRationale(
            context: context,
            icon: Icons.notifications_active_rounded,
            title: '通知权限说明',
            description: '用于在后台下载高清原图或应用更新包时，在通知栏实时展示下载进度与完成提醒。',
            action: () => NotificationHelper.requestNotificationPermission(),
          );
        }
      }
    } catch (e) {
      debugPrint('Failed to request permissions: $e');
    }
  }

  Future<void> _checkAndRequestShortcutPermission() async {
    if (!Platform.isAndroid) return;
    
    final hasPermission = await WidgetService.checkShortcutPermission();
    if (!hasPermission) {
      if (!mounted) return;
      final result = await showDialog<bool>(
        context: context,
        builder: (context) {
          final theme = Theme.of(context);
          final isDark = theme.brightness == Brightness.dark;
          return AlertDialog(
            title: const Text('需要桌面快捷方式权限'),
            content: const Text(
              '为了能够快捷地将小组件添加至桌面，建议您开启「创建桌面快捷方式」权限。\n\n'
              '请点击“去开启”前往设置界面手动允许该权限。'
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(
                  '暂不需要',
                  style: TextStyle(color: isDark ? Colors.white70 : Colors.black54),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text('去开启'),
              ),
            ],
          );
        },
      );
      if (result == true) {
        await WidgetService.openShortcutPermissionSettings();
      }
    }
  }

  // Fully Native refactored tabs
  // (We use _tabs defined above)

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      extendBody: true, // Allow body content to flow under the floating bottom bar
      body: Stack(
        children: [
          // Content Tab Layer
          PageView(
            controller: _pageController,
            physics: (_isAnimating || _onboardingOverlayEntry != null)
                ? const NeverScrollableScrollPhysics()
                : null,
            onPageChanged: (index) {
              if (!_isAnimating) {
                setState(() {
                  _currentIndex = index;
                });
                _animatePillTo(index);
                FocusScope.of(context).unfocus();
              }
            },
            children: _displayTabs ?? _tabs,
          ),
          
          // Telegram-Style Floating Glassmorphic Navigation Bar
          Positioned(
            left: 18.0,
            right: 18.0,
            bottom: 24.0,
            child: _buildFloatingBottomBar(theme),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingBottomBar(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: _pillController,
      builder: (context, child) {
        final currentPos = _pillPositionAnimation.value;
        final lightOffset = ((currentPos / 4.0) * 2.0 - 1.0).clamp(-1.0, 1.0);
        final progress = _pillController.isAnimating ? _pillController.value : 0.0;
        final stretchFactor = math.sin(progress * math.pi);
        final travelDistance = (_pillTo - _pillFrom).abs();

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36.0),
            boxShadow: [
              // Soft ambient dark diffusion
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.07),
                blurRadius: 28,
                offset: const Offset(0, 8),
                spreadRadius: -2,
              ),
              // Sharp contact shadow
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.03),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36.0),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
              child: CustomPaint(
                painter: _LiquidGlassPainter(
                  isDark: isDark,
                  borderRadius: 36.0,
                  lightOffset: lightOffset,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(36.0),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [
                              const Color(0xFF1C1C20).withValues(alpha: 0.52),
                              const Color(0xFF101014).withValues(alpha: 0.36),
                              const Color(0xFF18181D).withValues(alpha: 0.44),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.58),
                              Colors.white.withValues(alpha: 0.34),
                              Colors.white.withValues(alpha: 0.48),
                            ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 6.0),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final itemWidth = constraints.maxWidth / 5.0;
                        final basePillWidth = itemWidth - 2.0;
                        final stretchExtra = stretchFactor * math.min(travelDistance * 10.0, 20.0);
                        final pillWidth = basePillWidth + stretchExtra;
                        final centerX = (currentPos + 0.5) * itemWidth;
                        final pillLeft = (centerX - pillWidth / 2.0)
                            .clamp(0.0, math.max(0.0, constraints.maxWidth - pillWidth))
                            .toDouble();
                        final scaleY = 1.0 - stretchFactor * 0.06;

                        return Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            // Shared Sliding Liquid Bubble Indicator
                            Positioned(
                              left: pillLeft,
                              top: 0.0,
                              bottom: 0.0,
                              width: pillWidth,
                              child: Transform.scale(
                                scaleY: scaleY,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(28.0),
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: isDark
                                          ? [
                                              Colors.white.withValues(alpha: 0.20),
                                              Colors.white.withValues(alpha: 0.07),
                                            ]
                                          : [
                                              Colors.white.withValues(alpha: 0.72),
                                              Colors.white.withValues(alpha: 0.30),
                                            ],
                                    ),
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.26)
                                          : Colors.white.withValues(alpha: 0.75),
                                      width: 0.9,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
                                        blurRadius: 10,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            child!,
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildNavItem(0, Icons.auto_awesome_rounded, '最新', theme),
          _buildNavItem(1, Icons.explore_rounded, '探索', theme),
          _buildNavItem(2, Icons.shuffle_rounded, '随机', theme),
          _buildNavItem(3, Icons.settings_rounded, '设置', theme),
          _buildNavItem(4, Icons.person_rounded, '我的', theme),
        ],
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label, ThemeData theme) {
    final isSelected = _currentIndex == index;
    final isDark = theme.brightness == Brightness.dark;
    final activeColor = theme.colorScheme.primary;
    final inactiveIconColor = isDark ? Colors.white.withValues(alpha: 0.88) : Colors.black87;
    final inactiveTextColor = isDark ? Colors.white.withValues(alpha: 0.70) : Colors.black54;

    return Expanded(
      key: _navItemKeys[index],
      child: InkWell(
        onTap: () {
          switchTab(index);
        },
        borderRadius: BorderRadius.circular(24.0),
        splashColor: activeColor.withValues(alpha: 0.10),
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                scale: isSelected ? 1.06 : 1.0,
                child: Icon(
                  icon,
                  color: isSelected ? activeColor : inactiveIconColor,
                  size: 24,
                ),
              ),
              const SizedBox(height: 3.0),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? activeColor : inactiveTextColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassPainter extends CustomPainter {
  final bool isDark;
  final double borderRadius;
  final double lightOffset;

  _LiquidGlassPainter({
    required this.isDark,
    required this.borderRadius,
    required this.lightOffset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 1. Dynamic Inner Refraction Lens Glow (跟随胶囊位置的顶部折射光晕)
    final innerRefractionPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(lightOffset * 0.72, -0.95),
        radius: 0.65,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.03),
                Colors.white.withValues(alpha: 0.0),
              ]
            : [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.06),
                Colors.white.withValues(alpha: 0.0),
              ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, innerRefractionPaint);

    // 2. Subtle Chromatic Dispersion Rim Tint (极淡的玻璃边缘色散微光)
    final dispersionPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..shader = LinearGradient(
        begin: Alignment(-0.8 + lightOffset * 0.3, -1.0),
        end: Alignment(0.8 + lightOffset * 0.3, 1.0),
        colors: [
          const Color(0xFF90CAF9).withValues(alpha: isDark ? 0.07 : 0.10),
          Colors.white.withValues(alpha: 0.0),
          const Color(0xFFF48FB1).withValues(alpha: isDark ? 0.05 : 0.08),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(0.8), dispersionPaint);

    // 3. Double Inner Refraction Edge Rim (内嵌柔和双边缘)
    final insetRRect = RRect.fromRectAndRadius(
      rect.deflate(1.2),
      Radius.circular(borderRadius - 1.2),
    );
    final insetRimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..shader = LinearGradient(
        begin: Alignment(-1.0 + lightOffset * 0.4, -1.0),
        end: Alignment(1.0 + lightOffset * 0.4, 1.0),
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.20),
                Colors.white.withValues(alpha: 0.05),
                Colors.white.withValues(alpha: 0.10),
              ]
            : [
                Colors.white.withValues(alpha: 0.44),
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.28),
              ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);
    canvas.drawRRect(insetRRect, insetRimPaint);

    canvas.restore();

    // 4. Crisp Rim Border Line (精致水滴外描边，高光随 lightOffset 微偏)
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..shader = LinearGradient(
        begin: Alignment(-0.9 + lightOffset * 0.5, -1.0),
        end: Alignment(0.9 - lightOffset * 0.5, 1.0),
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.48),
                Colors.white.withValues(alpha: 0.18),
                Colors.white.withValues(alpha: 0.08),
                Colors.white.withValues(alpha: 0.28),
              ]
            : [
                Colors.white.withValues(alpha: 0.72),
                Colors.white.withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.42),
              ],
        stops: const [0.0, 0.28, 0.72, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, borderPaint);

    // 5. Dynamic Top Specular Light Beam (顶部折射光束随当前 Tab 位置滑动)
    final beamCenter = (0.5 + lightOffset * 0.32).clamp(0.18, 0.82);
    final topBeamPath = Path()
      ..moveTo(borderRadius * 0.6, 0.6)
      ..lineTo(size.width - borderRadius * 0.6, 0.6);

    final topBeamPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: isDark ? 0.38 : 0.62),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: [
          (beamCenter - 0.26).clamp(0.0, 1.0),
          beamCenter,
          (beamCenter + 0.26).clamp(0.0, 1.0),
        ],
      ).createShader(rect);
    canvas.drawPath(topBeamPath, topBeamPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.lightOffset != lightOffset;
  }
}


