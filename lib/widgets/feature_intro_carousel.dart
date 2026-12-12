import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/settings_service.dart';

/// Multi-page feature introduction carousel with a clean vector icon stage
/// and a dedicated login page on the rightmost screen.
class FeatureIntroCarousel extends StatefulWidget {
  final Widget loginPage;
  final int initialPage;
  final ValueChanged<double>? onPageProgress;

  const FeatureIntroCarousel({
    super.key,
    required this.loginPage,
    this.initialPage = 0,
    this.onPageProgress,
  });

  @override
  State<FeatureIntroCarousel> createState() => _FeatureIntroCarouselState();
}

class _FeatureIntroCarouselState extends State<FeatureIntroCarousel>
    with TickerProviderStateMixin {
  static const int _featureCount = 7;
  static const int _totalPages = _featureCount + 1; // Last page is loginPage

  late final PageController _pageController;
  late final AnimationController _ambientController;
  late final ValueNotifier<double> _currentPageNotifier;

  static const List<Color> _presetColors = [
    Color(0xFF8B5CF6), // 皇家紫
    Color(0xFFEF4444), // 烈焰红
    Color(0xFF3B82F6), // 活力蓝
    Color(0xFF10B981), // 翡翠绿
    Color(0xFFEC4899), // 樱花粉
    Color(0xFFF59E0B), // 琥珀橙
    Color(0xFF06B6D4), // 晴空青
  ];

  @override
  void initState() {
    super.initState();
    final safeInitial = widget.initialPage.clamp(0, _totalPages - 1);
    _currentPageNotifier = ValueNotifier<double>(safeInitial.toDouble());
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    if (safeInitial < _featureCount) {
      _ambientController.repeat();
    }
    _pageController = PageController(initialPage: safeInitial)
      ..addListener(() {
        if (_pageController.hasClients && _pageController.page != null) {
          final page = _pageController.page!.clamp(0.0, _totalPages - 1.0);
          if (_currentPageNotifier.value != page) {
            _currentPageNotifier.value = page;
          }
          _syncAmbientAnimation(page);
          widget.onPageProgress?.call(page);
        }
      });
  }

  void _syncAmbientAnimation(double page) {
    final shouldAnimate = page < _featureCount - 0.01;
    if (shouldAnimate) {
      if (!_ambientController.isAnimating) {
        _ambientController.repeat();
      }
    } else if (_ambientController.isAnimating) {
      _ambientController.stop();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _currentPageNotifier.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  void _jumpToLogin() {
    if (!_pageController.hasClients) return;
    _pageController.animateToPage(
      _totalPages - 1,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final stageHeight = math.min(168.0, availableHeight * 0.26);
        final stageTop =
            (availableHeight * 0.44 - stageHeight).clamp(16.0, 180.0);

        return Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  // 1. Upper-middle crisp icon / logo stage (rebuilds locally via ValueListenableBuilder)
                  Positioned(
                    top: stageTop,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _currentPageNotifier,
                        builder: (context, currentPage, _) {
                          final stageOpacity =
                              (1.0 - (currentPage - (_featureCount - 1)).clamp(0.0, 1.0));
                          if (stageOpacity <= 0.01) {
                            return const SizedBox.shrink();
                          }
                          return Opacity(
                            opacity: stageOpacity,
                            child: SizedBox(
                              height: stageHeight,
                              child: Center(
                                child: _buildStageVisual(theme, currentPage),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // 2. Horizontal PageView (supports touch & mouse drag): 0..6 features, 7 loginPage
                  ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                      },
                    ),
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: _totalPages,
                      itemBuilder: (context, index) {
                        if (index == _totalPages - 1) {
                          return widget.loginPage;
                        }
                        return ValueListenableBuilder<double>(
                          valueListenable: _currentPageNotifier,
                          builder: (context, currentPage, _) {
                            final offset = (currentPage - index).clamp(-1.0, 1.0);
                            return _buildFeaturePage(
                              theme: theme,
                              index: index,
                              offset: offset,
                              textTop: stageTop + stageHeight + 20,
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            // 3. Dedicated bottom bar (rebuilds locally via ValueListenableBuilder)
            ValueListenableBuilder<double>(
              valueListenable: _currentPageNotifier,
              builder: (context, currentPage, _) {
                final stageOpacity =
                    (1.0 - (currentPage - (_featureCount - 1)).clamp(0.0, 1.0));
                return ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: stageOpacity,
                    child: IgnorePointer(
                      ignoring: stageOpacity <= 0.01,
                      child: Opacity(
                        opacity: stageOpacity,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _IntroDotIndicator(
                                count: _totalPages,
                                currentPage: currentPage,
                                activeColor: theme.colorScheme.primary,
                                inactiveColor: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.18),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _jumpToLogin,
                                child: Text(
                                  currentPage >= _featureCount - 1.5
                                      ? '前往登录'
                                      : '跳过介绍，直接登录',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildStageVisual(ThemeData theme, double currentPage) {
    final progress = currentPage.clamp(0.0, _featureCount - 1.0);
    final logoOpacity = (1.0 - progress * 1.45).clamp(0.0, 1.0);
    final logoScale = (1.0 - progress * 0.25).clamp(0.65, 1.0);

    return SizedBox(
      width: 240,
      height: 168,
      child: AnimatedBuilder(
        animation: _ambientController,
        builder: (context, _) {
          return Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(240, 168),
                painter: _FeatureMorphPainter(
                  progress: progress,
                  ambient: _ambientController.value,
                  primaryColor: theme.colorScheme.primary,
                  surfaceColor: theme.colorScheme.surface,
                ),
              ),
              if (logoOpacity > 0.01)
                Opacity(
                  opacity: logoOpacity,
                  child: Transform.scale(
                    scale: logoScale,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          BoxShadow(
                            color: theme.colorScheme.primary
                                .withValues(alpha: 0.2),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Image.asset(
                          'logo.png',
                          width: 96,
                          height: 96,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFeaturePage({
    required ThemeData theme,
    required int index,
    required double offset,
    required double textTop,
  }) {
    final opacity = (1.0 - offset.abs() * 0.7).clamp(0.0, 1.0);
    final slideData = _slides[index];

    return Opacity(
      opacity: opacity,
      child: Padding(
        padding: EdgeInsets.fromLTRB(28, textTop, 28, 12),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            children: [
              Transform.translate(
                offset: Offset(-offset * 18, 0),
                child: Text(
                  slideData.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Transform.translate(
                offset: Offset(-offset * 30, 0),
                child: RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.6,
                      fontSize: 14.5,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                    ),
                    children: slideData.buildSpans(theme),
                  ),
                ),
              ),
              if (index == 5) ...[
                const SizedBox(height: 22),
                _buildPersonalizationControls(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPersonalizationControls() {
    final settings = AppSettings.instance;

    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        final theme = Theme.of(context);
        final currentColor = settings.themeColor;
        final currentMode = settings.themeMode;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Vertically centered color dots with clean outer ring
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: _presetColors.map((color) {
                final selected = currentColor.toARGB32() == color.toARGB32();
                return GestureDetector(
                  onTap: () => settings.setThemeColor(color),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: selected ? 34 : 26,
                        height: selected ? 34 : 26,
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? color.withValues(alpha: 0.85)
                                : Colors.transparent,
                            width: 2.0,
                          ),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: color.withValues(alpha: 0.3),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: selected
                              ? const Icon(
                                  Icons.check_rounded,
                                  color: Colors.white,
                                  size: 14,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),

            // Matches SettingsTab._buildThemeModeSelector style
            Row(
              children: [
                Expanded(
                  child: _buildModeOption(
                    theme: theme,
                    mode: ThemeMode.system,
                    currentMode: currentMode,
                    icon: Icons.settings_suggest_rounded,
                    label: '跟随系统',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModeOption(
                    theme: theme,
                    mode: ThemeMode.light,
                    currentMode: currentMode,
                    icon: Icons.wb_sunny_rounded,
                    label: '浅色',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModeOption(
                    theme: theme,
                    mode: ThemeMode.dark,
                    currentMode: currentMode,
                    icon: Icons.dark_mode_rounded,
                    label: '深色',
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildModeOption({
    required ThemeData theme,
    required ThemeMode mode,
    required ThemeMode currentMode,
    required IconData icon,
    required String label,
  }) {
    final isSelected = mode == currentMode;
    final activeColor = AppSettings.instance.themeColor;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => AppSettings.instance.setThemeMode(mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.12)
              : theme.colorScheme.onSurface.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? activeColor
                : theme.colorScheme.onSurface.withValues(alpha: 0.12),
            width: isSelected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: isSelected
                  ? activeColor
                  : theme.colorScheme.onSurface.withValues(alpha: 0.6),
              size: 19,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? activeColor
                    : theme.colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static final List<_IntroSlideText> _slides = [
    _IntroSlideText(
      icon: Icons.auto_awesome_rounded,
      badgeIcon: Icons.auto_awesome_rounded,
      title: '欢迎来到萌哩',
      buildSpans: (theme) => [
        const TextSpan(text: '汇聚海量 '),
        _bold(theme, '二次元插画'),
        const TextSpan(text: '，带来 '),
        _bold(theme, '纯净流畅'),
        const TextSpan(text: ' 的视觉浏览体验。'),
      ],
    ),
    _IntroSlideText(
      icon: Icons.view_quilt_rounded,
      badgeIcon: Icons.all_inclusive_rounded,
      title: '瀑布流美图浏览',
      buildSpans: (theme) => [
        const TextSpan(text: '支持 '),
        _bold(theme, '最近更新'),
        const TextSpan(text: '、'),
        _bold(theme, '随机发现'),
        const TextSpan(text: ' 与 '),
        _bold(theme, '无尽滚动'),
        const TextSpan(text: '，顺滑浏览每一幅佳作。'),
      ],
    ),
    _IntroSlideText(
      icon: Icons.manage_search_rounded,
      badgeIcon: Icons.tune_rounded,
      title: '多维度搜索筛选',
      buildSpans: (theme) => [
        const TextSpan(text: '支持 '),
        _bold(theme, '按来源分类'),
        const TextSpan(text: '、'),
        _bold(theme, '热门标签'),
        const TextSpan(text: '、'),
        _bold(theme, '画师主页'),
        const TextSpan(text: ' 与多维条件筛选。'),
      ],
    ),
    _IntroSlideText(
      icon: Icons.wallpaper_rounded,
      badgeIcon: Icons.check_rounded,
      title: '一键设为壁纸',
      buildSpans: (theme) => [
        const TextSpan(text: '浏览高清原画时，支持 '),
        _bold(theme, '一键设为锁屏或桌面壁纸'),
        const TextSpan(text: '，装点你的设备。'),
      ],
    ),
    _IntroSlideText(
      icon: Icons.cloud_done_rounded,
      badgeIcon: Icons.favorite_rounded,
      title: '收藏云端同步',
      buildSpans: (theme) => [
        const TextSpan(text: '登录萌哩账号即可 '),
        _bold(theme, '云端同步收藏'),
        const TextSpan(text: '，心仪作品随时随地重温。'),
      ],
    ),
    _IntroSlideText(
      icon: Icons.palette_rounded,
      badgeIcon: Icons.colorize_rounded,
      title: '高度个性化',
      buildSpans: (theme) => [
        const TextSpan(text: '自由切换 '),
        _bold(theme, '主题配色'),
        const TextSpan(text: ' 与 '),
        _bold(theme, '深浅色模式'),
        const TextSpan(text: '，立即点击下方预览。'),
      ],
    ),
    _IntroSlideText(
      icon: Icons.widgets_rounded,
      badgeIcon: Icons.add_rounded,
      title: '桌面小组件',
      buildSpans: (theme) => [
        const TextSpan(text: '探索 '),
        _bold(theme, '小组件商城'),
        const TextSpan(text: '，把喜爱的高清美图直接摆上手机桌面。'),
      ],
    ),
  ];

  static TextSpan _bold(ThemeData theme, String text) {
    return TextSpan(
      text: text,
      style: TextStyle(
        fontWeight: FontWeight.bold,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.92),
      ),
    );
  }
}

class _IntroSlideText {
  final IconData icon;
  final IconData badgeIcon;
  final String title;
  final List<InlineSpan> Function(ThemeData theme) buildSpans;

  const _IntroSlideText({
    required this.icon,
    required this.badgeIcon,
    required this.title,
    required this.buildSpans,
  });
}

class _IntroDotIndicator extends StatelessWidget {
  final int count;
  final double currentPage;
  final Color activeColor;
  final Color inactiveColor;

  const _IntroDotIndicator({
    required this.count,
    required this.currentPage,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (index) {
        final distance = (currentPage - index).abs().clamp(0.0, 1.0);
        final t = 1.0 - distance;
        final width = 7.0 + t * 13.0;
        final color = Color.lerp(inactiveColor, activeColor, t)!;

        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: width,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }
}

class _MorphKeyframe {
  final List<RRect> rects;
  final double ringRadius;
  final Offset ringCenter;
  final double ringStroke;
  final List<Offset> nodes;

  const _MorphKeyframe({
    required this.rects,
    required this.ringRadius,
    required this.ringCenter,
    required this.ringStroke,
    required this.nodes,
  });

  static _MorphKeyframe lerp(_MorphKeyframe a, _MorphKeyframe b, double t) {
    final eased = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
    final count = math.min(a.rects.length, b.rects.length);
    final rects = List<RRect>.generate(
      count,
      (i) => RRect.lerp(a.rects[i], b.rects[i], eased)!,
    );
    final nodeCount = math.min(a.nodes.length, b.nodes.length);
    final nodes = List<Offset>.generate(
      nodeCount,
      (i) => Offset.lerp(a.nodes[i], b.nodes[i], eased)!,
    );
    return _MorphKeyframe(
      rects: rects,
      ringRadius: lerpDouble(a.ringRadius, b.ringRadius, eased)!,
      ringCenter: Offset.lerp(a.ringCenter, b.ringCenter, eased)!,
      ringStroke: lerpDouble(a.ringStroke, b.ringStroke, eased)!,
      nodes: nodes,
    );
  }
}

class _FeatureMorphPainter extends CustomPainter {
  static const int _contourSamples = 128;

  final double progress;
  final double ambient;
  final Color primaryColor;
  final Color surfaceColor;

  _FeatureMorphPainter({
    required this.progress,
    required this.ambient,
    required this.primaryColor,
    required this.surfaceColor,
  });

  // Precomputed 64-point contours for seamless morphing across slides 3 -> 4 -> 5 -> 6
  static final List<List<Offset>> _upperContours = _buildUpperContours();

  static List<Offset> _resamplePath(Path path, Offset center) {
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty || metrics.first.length <= 0) {
      return List.filled(_contourSamples, center);
    }
    final metric = metrics.first;
    final len = metric.length;
    var pts = List<Offset>.generate(_contourSamples, (i) {
      final d = (i / _contourSamples) * len;
      return metric.getTangentForOffset(d)?.position ?? center;
    });

    // Ensure clockwise winding in screen coordinates (positive signed area)
    double signedArea = 0;
    for (int i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      signedArea += (a.dx * b.dy - b.dx * a.dy);
    }
    if (signedArea < 0) {
      pts = pts.reversed.toList();
    }

    // Rotate list so index 0 is the topmost point (closest to 12 o'clock)
    int topIndex = 0;
    double bestScore = double.infinity;
    for (int i = 0; i < pts.length; i++) {
      final score = pts[i].dy + (pts[i].dx - center.dx).abs() * 0.35;
      if (score < bestScore) {
        bestScore = score;
        topIndex = i;
      }
    }
    return [
      ...pts.sublist(topIndex),
      ...pts.sublist(0, topIndex),
    ];
  }

  static List<List<Offset>> _buildUpperContours() {
    const cx = 120.0;
    const cy = 84.0;
    const c = Offset(cx, cy);

    // 3: Phone outer bezel
    final phone = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: 86, height: 142),
          const Radius.circular(20),
        ),
      );

    // 4: Larger, tangent-aligned cloud centered at cy
    final cloudBase = Path()
      ..addRect(Rect.fromLTRB(cx - 36, cy + 8, cx + 36, cy + 44));
    final cloudLeft = Path()
      ..addOval(Rect.fromCircle(center: Offset(cx - 36, cy + 16), radius: 28));
    final cloudCenter = Path()
      ..addOval(Rect.fromCircle(center: Offset(cx, cy - 8), radius: 36));
    final cloudRight = Path()
      ..addOval(Rect.fromCircle(center: Offset(cx + 36, cy + 18), radius: 26));
    final cloud = Path.combine(
      PathOperation.union,
      Path.combine(
        PathOperation.union,
        Path.combine(PathOperation.union, cloudBase, cloudLeft),
        cloudCenter,
      ),
      cloudRight,
    );

    // 5: Classic kidney-shaped artist palette centered at cy
    final palette = Path()
      ..moveTo(cx - 56, cy + 8)
      ..cubicTo(cx - 60, cy - 34, cx - 18, cy - 56, cx + 24, cy - 42)
      ..cubicTo(cx + 60, cy - 30, cx + 64, cy + 12, cx + 44, cy + 36)
      ..cubicTo(cx + 28, cy + 54, cx + 10, cy + 38, cx + 14, cy + 22)
      ..cubicTo(cx + 18, cy + 8, cx - 4, cy + 10, cx - 14, cy + 32)
      ..cubicTo(cx - 26, cy + 56, cx - 54, cy + 40, cx - 56, cy + 8)
      ..close();

    // 6: Desktop widget outer bounding silhouette
    final widgetOuter = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: 140, height: 126),
          const Radius.circular(22),
        ),
      );

    return [phone, cloud, palette, widgetOuter]
        .map((p) => _resamplePath(p, c))
        .toList();
  }

  Path _lerpContour(List<Offset> a, List<Offset> b, double t) {
    final eased = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
    final path = Path();
    for (int i = 0; i < _contourSamples; i++) {
      final pt = Offset.lerp(a[i], b[i], eased)!;
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  List<_MorphKeyframe> _buildKeyframes(Offset c) {
    final cx = c.dx;
    final cy = c.dy;

    return [
      // 0: Welcome (two concentric pulsing rings around logo)
      _MorphKeyframe(
        rects: List.generate(
          4,
          (_) => RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 10, height: 10),
            const Radius.circular(5),
          ),
        ),
        ringRadius: 68,
        ringCenter: c,
        ringStroke: 1.5,
        nodes: [
          Offset(cx - 80, cy - 24),
          Offset(cx + 80, cy + 24),
          Offset(cx + 54, cy - 62),
        ],
      ),

      // 1: Waterfall Grid
      _MorphKeyframe(
        rects: [
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 66, cy - 66, 60, 74),
            const Radius.circular(14),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 6, cy - 66, 60, 50),
            const Radius.circular(14),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 66, cy + 16, 60, 50),
            const Radius.circular(14),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 6, cy - 8, 60, 74),
            const Radius.circular(14),
          ),
        ],
        ringRadius: 82,
        ringCenter: c,
        ringStroke: 1.0,
        nodes: [
          Offset(cx - 36, cy - 29),
          Offset(cx + 36, cy - 41),
          Offset(cx + 36, cy + 29),
        ],
      ),

      // 2: Multi-dimensional Search & Filter
      _MorphKeyframe(
        rects: [
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 72, cy + 32, 42, 20),
            const Radius.circular(10),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 21, cy + 32, 42, 20),
            const Radius.circular(10),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 30, cy + 32, 42, 20),
            const Radius.circular(10),
          ),
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx - 4, cy - 24), width: 66, height: 66),
            const Radius.circular(33),
          ),
        ],
        ringRadius: 31,
        ringCenter: Offset(cx - 4, cy - 24),
        ringStroke: 4.5,
        nodes: [
          Offset(cx + 18, cy - 2),
          Offset(cx + 42, cy + 22),
          Offset(cx, cy + 42),
        ],
      ),

      // 3: One-tap Wallpaper
      _MorphKeyframe(
        rects: [
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 86, height: 142),
            const Radius.circular(20),
          ),
          // Inner image box
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy + 4), width: 70, height: 102),
            const Radius.circular(12),
          ),
          // Top title/status bar centered above inner image box
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy - 58), width: 34, height: 8),
            const Radius.circular(4),
          ),
          // Bottom-right badge pill inside inner image box
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx + 18, cy + 42), width: 22, height: 8),
            const Radius.circular(4),
          ),
        ],
        ringRadius: 10,
        ringCenter: Offset(cx + 18, cy - 26),
        ringStroke: 2.0,
        nodes: [
          Offset(cx - 22, cy + 28),
          Offset(cx + 4, cy + 6),
          Offset(cx + 24, cy + 28),
        ],
      ),

      // 4: Cloud Sync Favorites (rects collapse into cloud center)
      _MorphKeyframe(
        rects: List.generate(
          4,
          (_) => RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 24, height: 24),
            const Radius.circular(12),
          ),
        ),
        ringRadius: 46,
        ringCenter: c,
        ringStroke: 2.0,
        nodes: [
          Offset(cx, cy - 6),
          Offset(cx - 10, cy + 6),
          Offset(cx + 10, cy + 6),
        ],
      ),

      // 5: High Personalization (Artist Palette: 3 well-centered paint wells)
      _MorphKeyframe(
        rects: List.generate(
          4,
          (_) => RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 20, height: 20),
            const Radius.circular(10),
          ),
        ),
        ringRadius: 56,
        ringCenter: c,
        ringStroke: 2.2,
        nodes: [
          Offset(cx - 24, cy - 8),
          Offset(cx + 2, cy - 16),
          Offset(cx + 28, cy - 6),
        ],
      ),

      // 6: Desktop Widgets
      _MorphKeyframe(
        rects: [
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 70, cy - 62, 80, 80),
            const Radius.circular(18),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 16, cy - 62, 54, 36),
            const Radius.circular(13),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 16, cy - 18, 54, 36),
            const Radius.circular(13),
          ),
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 70, cy + 24, 140, 40),
            const Radius.circular(15),
          ),
        ],
        ringRadius: 13,
        ringCenter: Offset(cx - 30, cy - 22),
        ringStroke: 2.0,
        nodes: [
          Offset(cx + 43, cy - 44),
          Offset(cx + 43, cy),
          Offset(cx, cy + 44),
        ],
      ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Snap near-integer PageView settle values (e.g. 2.9999999 / 3.0000001) so
    // arriving from left or right renders the exact same keyframe.
    final p = (progress - progress.round()).abs() < 0.002
        ? progress.roundToDouble()
        : progress;

    final center = Offset(size.width / 2, size.height / 2);
    final keyframes = _buildKeyframes(center);

    final lowIndex = p.floor().clamp(0, keyframes.length - 1);
    final highIndex = p.ceil().clamp(0, keyframes.length - 1);
    final t = p - lowIndex;
    final frame = _MorphKeyframe.lerp(keyframes[lowIndex], keyframes[highIndex], t);

    final pulse = math.sin(ambient * math.pi * 2) * 3.0;
    final isDark = surfaceColor.computeLuminance() < 0.5;
    final cardSurface = isDark
        ? Color.lerp(surfaceColor, Colors.white, 0.10)!
        : Colors.white;

    // Soft ambient backdrop aura
    canvas.drawCircle(
      center,
      96,
      Paint()
        ..shader = RadialGradient(
          colors: [
            primaryColor.withValues(alpha: 0.14),
            primaryColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: 96)),
    );

    // 1. Continuous outer contour morphing across 3.0 <= p < 6.0
    final inUpperMorph = p >= 3.0 && p < 6.0;
    if (inUpperMorph) {
      final contourPos = (p - 3.0).clamp(0.0, 3.0);
      final low = contourPos.floor().clamp(0, _upperContours.length - 1);
      final high = contourPos.ceil().clamp(0, _upperContours.length - 1);
      final morphedPath = _lerpContour(
        _upperContours[low],
        _upperContours[high],
        contourPos - low,
      );

      final edgeFade =
          p > 5.6 ? ((6.0 - p) / 0.4).clamp(0.0, 1.0) : 1.0;

      if (edgeFade > 0.02) {
        canvas.drawPath(
          morphedPath.shift(const Offset(0, 4)),
          Paint()
            ..color = Colors.black.withValues(
              alpha: (isDark ? 0.26 : 0.07) * edgeFade,
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawPath(
          morphedPath,
          Paint()
            ..color = Color.lerp(cardSurface, primaryColor, isDark ? 0.24 : 0.12)!
                .withValues(alpha: edgeFade),
        );
        canvas.drawPath(
          morphedPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeJoin = StrokeJoin.round
            ..color = primaryColor.withValues(alpha: 0.72 * edgeFade),
        );
      }
    }

    // 2. Morphing geometric cards for slides 1..3, fading phone inner details smoothly over 3.0..3.4
    if (p < 3.4) {
      final phoneInnerFade = p <= 3.0
          ? 1.0
          : (1.0 - (p - 3.0) / 0.4).clamp(0.0, 1.0);
      final baseWeight = p.clamp(0.0, 1.0);
      for (int i = 0; i < frame.rects.length; i++) {
        if (i == 0 && p >= 3.0) continue;
        final w = i == 0 ? baseWeight : baseWeight * phoneInnerFade;
        if (w <= 0.02) continue;

        final rrect = frame.rects[i];
        final isPrimaryTile = i == 0;
        final fillColor = isPrimaryTile
            ? Color.lerp(cardSurface, primaryColor, isDark ? 0.24 : 0.12)!
            : cardSurface;

        canvas.drawRRect(
          rrect.shift(const Offset(0, 4)),
          Paint()
            ..color = Colors.black.withValues(
              alpha: (isDark ? 0.26 : 0.07) * w,
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawRRect(
          rrect,
          Paint()..color = fillColor.withValues(alpha: w),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isPrimaryTile ? 1.6 : 1.5
            ..color = primaryColor.withValues(
              alpha: (isPrimaryTile ? 0.72 : 0.35) * w,
            ),
        );
      }
    }

    // Widget inner tiles fading in smoothly toward slide 6
    if (progress > 5.2) {
      final widgetFade = ((progress - 5.2) / 0.8).clamp(0.0, 1.0);
      for (int i = 0; i < frame.rects.length; i++) {
        final rrect = frame.rects[i];
        final isPrimaryTile = i == 0;
        final fillColor = isPrimaryTile
            ? Color.lerp(cardSurface, primaryColor, isDark ? 0.24 : 0.12)!
            : cardSurface;

        canvas.drawRRect(
          rrect.shift(const Offset(0, 4)),
          Paint()
            ..color = Colors.black.withValues(
              alpha: (isDark ? 0.26 : 0.07) * widgetFade,
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawRRect(
          rrect,
          Paint()..color = fillColor.withValues(alpha: widgetFade),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = primaryColor.withValues(
              alpha: (isPrimaryTile ? 0.65 : 0.35) * widgetFade,
            ),
        );
      }
    }

    final cloudWeight = (1.0 - (p - 4.0).abs()).clamp(0.0, 1.0);
    final paletteWeight = (1.0 - (p - 5.0).abs()).clamp(0.0, 1.0);

    // Cloud sync arrow inside morphed cloud (slide 4)
    if (cloudWeight > 0.02) {
      final cx = center.dx;
      final cy = center.dy + 8;
      final arrow = Path()
        ..moveTo(cx, cy + 14)
        ..lineTo(cx, cy - 18)
        ..moveTo(cx - 12, cy - 6)
        ..lineTo(cx, cy - 18)
        ..lineTo(cx + 12, cy - 6);
      canvas.drawPath(
        arrow,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = primaryColor.withValues(alpha: 0.95 * cloudWeight),
      );
    }

    // Artist Palette details (slide 5): 3 well-centered paint wells + thumb hole inside curved palette
    if (paletteWeight > 0.02) {
      const wellColors = [
        Color(0xFFEF4444),
        Color(0xFF3B82F6),
        Color(0xFF10B981),
      ];
      for (int i = 0; i < 3 && i < frame.nodes.length; i++) {
        canvas.drawCircle(
          frame.nodes[i],
          7.5 * (0.6 + 0.4 * paletteWeight),
          Paint()..color = wellColors[i].withValues(alpha: 0.92 * paletteWeight),
        );
      }

      final thumbCenter = Offset(center.dx - 24, center.dy + 16);
      canvas.drawCircle(
        thumbCenter,
        8.0,
        Paint()..color = surfaceColor.withValues(alpha: paletteWeight),
      );
      canvas.drawCircle(
        thumbCenter,
        8.0,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = primaryColor.withValues(alpha: 0.55 * paletteWeight),
      );
    }

    // 4. Unified morphing ring/frame for slides 0 (circle r=68) -> 1 (screen 156x156 r=24) -> 2 (magnifier lens) -> 3 (sun),
    // and widget inner ring for 5.4..6.0
    if (p < 3.4) {
      final RRect morphFrame;
      final double frameAlpha;
      final double frameStroke;

      final circle0 = RRect.fromRectAndRadius(
        Rect.fromCircle(center: center, radius: 68 + (p < 0.5 ? pulse * 0.6 : 0.0)),
        Radius.circular(68 + (p < 0.5 ? pulse * 0.6 : 0.0)),
      );
      final screen1 = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 156, height: 156),
        const Radius.circular(24),
      );
      final lens2 = RRect.fromRectAndRadius(
        Rect.fromCircle(center: Offset(center.dx - 4, center.dy - 24), radius: 31),
        const Radius.circular(31),
      );
      final sun3 = RRect.fromRectAndRadius(
        Rect.fromCircle(center: Offset(center.dx + 18, center.dy - 26), radius: 10),
        const Radius.circular(10),
      );

      if (p <= 1.0) {
        final t01 = Curves.easeInOutCubic.transform(p.clamp(0.0, 1.0));
        morphFrame = RRect.lerp(circle0, screen1, t01)!;
        frameAlpha = lerpDouble(0.35, 0.52, t01)!;
        frameStroke = lerpDouble(1.5, 1.4, t01)!;
      } else if (p <= 2.0) {
        final t12 = Curves.easeInOutCubic.transform((p - 1.0).clamp(0.0, 1.0));
        morphFrame = RRect.lerp(screen1, lens2, t12)!;
        frameAlpha = lerpDouble(0.52, 0.85, t12)!;
        frameStroke = lerpDouble(1.4, 4.5, t12)!;
      } else if (p <= 3.0) {
        final t23 = Curves.easeInOutCubic.transform((p - 2.0).clamp(0.0, 1.0));
        morphFrame = RRect.lerp(lens2, sun3, t23)!;
        frameAlpha = 0.85;
        frameStroke = lerpDouble(4.5, 2.0, t23)!;
      } else {
        morphFrame = sun3;
        frameAlpha = 0.85 * (1.0 - (p - 3.0) / 0.4).clamp(0.0, 1.0);
        frameStroke = 2.0;
      }

      if (frameAlpha > 0.02) {
        canvas.drawRRect(
          morphFrame,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = frameStroke
            ..color = primaryColor.withValues(alpha: frameAlpha),
        );
      }
    } else if (p > 5.4) {
      final widgetRingAlpha = 0.85 * ((p - 5.4) / 0.6).clamp(0.0, 1.0);
      if (widgetRingAlpha > 0.02) {
        canvas.drawCircle(
          frame.ringCenter,
          frame.ringRadius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = frame.ringStroke
            ..color = primaryColor.withValues(alpha: widgetRingAlpha),
        );
      }
    }

    // Second outer ring on slide 0 ("首页是两个圈的")
    if (p < 0.9) {
      final outerFade = (1.0 - p).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        84 + pulse,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = primaryColor.withValues(alpha: 0.2 * outerFade),
      );
    }

    // 5. Magnifier 45° handle (slide 2) & wallpaper mountain (slide 3)
    final searchWeight = (1.0 - (p - 2.0).abs()).clamp(0.0, 1.0);
    if (searchWeight > 0.02) {
      canvas.drawLine(
        Offset(center.dx + 18, center.dy - 2),
        Offset(center.dx + 40, center.dy + 20),
        Paint()
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round
          ..color = primaryColor.withValues(alpha: 0.88 * searchWeight),
      );
    }

    final wallpaperWeight = (1.0 - (p - 3.0).abs()).clamp(0.0, 1.0);
    if (wallpaperWeight > 0.02) {
      final mountainPath = Path()
        ..moveTo(center.dx - 30, center.dy + 26)
        ..lineTo(center.dx - 10, center.dy - 2)
        ..lineTo(center.dx + 4, center.dy + 12)
        ..lineTo(center.dx + 16, center.dy + 4)
        ..lineTo(center.dx + 30, center.dy + 26)
        ..close();
      canvas.drawPath(
        mountainPath,
        Paint()..color = primaryColor.withValues(alpha: 0.38 * wallpaperWeight),
      );
    }

    // 6. Subtle orbiting dots on slide 0
    if (p < 0.7) {
      final dotFade = (1.0 - p / 0.7).clamp(0.0, 1.0);
      final angle = ambient * math.pi * 2;
      for (int i = 0; i < frame.nodes.length; i++) {
        final bob = Offset(
          math.cos(angle + i * 2.1) * 4,
          math.sin(angle + i * 2.1) * 4,
        );
        canvas.drawCircle(
          frame.nodes[i] + bob,
          3.5,
          Paint()..color = primaryColor.withValues(alpha: 0.65 * dotFade),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FeatureMorphPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.ambient != ambient ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.surfaceColor != surfaceColor;
  }
}
