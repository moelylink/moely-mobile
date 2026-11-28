import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Describes a single spotlight step in the real-UI onboarding tour.
class CoachMarkStep {
  final int tabIndex;
  final GlobalKey targetKey;
  final GlobalKey? fallbackKey;
  final IconData icon;
  final String title;
  final String description;
  final double borderRadius;
  final EdgeInsets padding;

  const CoachMarkStep({
    required this.tabIndex,
    required this.targetKey,
    this.fallbackKey,
    required this.icon,
    required this.title,
    required this.description,
    this.borderRadius = 20.0,
    this.padding = const EdgeInsets.all(6.0),
  });
}

/// Interactive spotlight & tooltip overlay rendered directly above the live HomeScreen UI.
class OnboardingCoachMarkOverlay extends StatefulWidget {
  final List<CoachMarkStep> steps;
  final Future<void> Function(int tabIndex) onSwitchTab;
  final Future<void> Function(int stepIndex, CoachMarkStep step)? onPrepareStep;
  final VoidCallback onComplete;

  const OnboardingCoachMarkOverlay({
    super.key,
    required this.steps,
    required this.onSwitchTab,
    this.onPrepareStep,
    required this.onComplete,
  });

  @override
  State<OnboardingCoachMarkOverlay> createState() =>
      _OnboardingCoachMarkOverlayState();
}

class _OnboardingCoachMarkOverlayState extends State<OnboardingCoachMarkOverlay>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  Rect? _targetRect;
  Rect? _previousRect;
  bool _isTransitioning = false;

  late AnimationController _animController;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _anim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _activateStep(0);
    });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _activateStep(int index) async {
    if (!mounted || index < 0 || index >= widget.steps.length) return;
    setState(() {
      _isTransitioning = true;
      _currentIndex = index;
    });

    final step = widget.steps[index];
    if (widget.onPrepareStep != null) {
      await widget.onPrepareStep!(index, step);
    } else {
      await widget.onSwitchTab(step.tabIndex);
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    // Ensure vertical scrollable target widgets (e.g. MineTab cards) are scrolled into view
    // before measuring, without ever scrolling a horizontal PageView.
    final targetCtx = step.targetKey.currentContext;
    final scrollable = (targetCtx != null && targetCtx.mounted)
        ? Scrollable.maybeOf(targetCtx)
        : null;
    if (targetCtx != null &&
        targetCtx.mounted &&
        scrollable != null &&
        axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical) {
      await Scrollable.ensureVisible(
        targetCtx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: 0.35,
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }

    final measured = _measureKey(step.targetKey, step.padding) ??
        (step.fallbackKey != null
            ? _measureKey(step.fallbackKey!, step.padding)
            : null);

    setState(() {
      _previousRect = _targetRect ?? measured;
      _targetRect = measured;
      _isTransitioning = false;
    });
    _animController.forward(from: 0.0);
  }

  Rect? _measureKey(GlobalKey key, EdgeInsets padding) {
    final ctx = key.currentContext;
    if (ctx == null) return null;
    final renderObject = ctx.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final globalOffset = renderObject.localToGlobal(Offset.zero);
    final overlayBox = context.findRenderObject();
    final offset = (overlayBox is RenderBox && overlayBox.hasSize)
        ? overlayBox.globalToLocal(globalOffset)
        : globalOffset;
    final raw = offset & renderObject.size;
    return Rect.fromLTRB(
      raw.left - padding.left,
      raw.top - padding.top,
      raw.right + padding.right,
      raw.bottom + padding.bottom,
    );
  }

  void _next() {
    if (_isTransitioning) return;
    if (_currentIndex < widget.steps.length - 1) {
      _activateStep(_currentIndex + 1);
    } else {
      widget.onComplete();
    }
  }

  void _previous() {
    if (_isTransitioning || _currentIndex <= 0) return;
    _activateStep(_currentIndex - 1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final step = widget.steps[_currentIndex];
    final isLast = _currentIndex == widget.steps.length - 1;

    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final currentRect = (_previousRect != null && _targetRect != null)
              ? Rect.lerp(_previousRect, _targetRect, _anim.value)
              : _targetRect;

          final showBelow = currentRect != null
              ? currentRect.center.dy < screenSize.height * 0.45
              : false;

          return Stack(
            children: [
              // Spotlight cutout backdrop
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _next,
                  child: CustomPaint(
                    painter: _SpotlightPainter(
                      targetRect: currentRect,
                      borderRadius: step.borderRadius,
                      accentColor: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),

              // Positioned Tooltip Card
              if (!_isTransitioning)
                _buildTooltipCard(
                  context: context,
                  theme: theme,
                  media: media,
                  step: step,
                  targetRect: currentRect,
                  showBelow: showBelow,
                  isLast: isLast,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTooltipCard({
    required BuildContext context,
    required ThemeData theme,
    required MediaQueryData media,
    required CoachMarkStep step,
    required Rect? targetRect,
    required bool showBelow,
    required bool isLast,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final screenHeight = media.size.height;
    final safeTop = media.padding.top + 16;
    final safeBottom = media.padding.bottom + 16;

    double? topPos;
    double? bottomPos;
    bool effectiveShowBelow = showBelow;

    if (targetRect == null) {
      bottomPos = safeBottom + 80;
    } else {
      final spaceAbove = targetRect.top - safeTop;
      final spaceBelow = (screenHeight - safeBottom) - targetRect.bottom;
      effectiveShowBelow = spaceBelow >= spaceAbove;

      if (spaceBelow < 180 && spaceAbove < 180) {
        // Target covers most of the viewport: anchor cleanly at bottom safe area
        bottomPos = safeBottom + 16;
      } else if (effectiveShowBelow) {
        topPos = (targetRect.bottom + 16).clamp(safeTop, screenHeight - safeBottom - 220);
      } else {
        bottomPos = (screenHeight - targetRect.top + 16).clamp(safeBottom, screenHeight - safeTop - 220);
      }
    }

    return Positioned(
      left: 20,
      right: 20,
      top: topPos,
      bottom: bottomPos,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(_currentIndex),
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) {
          return Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, (1 - value) * (effectiveShowBelow ? -10 : 10)),
              child: child,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E2638) : Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.3),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: step badge + skip button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / ${widget.steps.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onComplete,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor:
                          theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                    child: const Text(
                      '跳过引导',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Title with icon
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      step.icon,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      step.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Description
              Text(
                step.description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.5,
                  fontSize: 13.5,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.76),
                ),
              ),
              const SizedBox(height: 16),

              // Action buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (_currentIndex > 0) ...[
                    TextButton(
                      onPressed: _previous,
                      child: const Text('上一步'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  FilledButton(
                    onPressed: _next,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isLast ? '完成引导' : '下一步',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          isLast
                              ? Icons.check_rounded
                              : Icons.arrow_forward_rounded,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? targetRect;
  final double borderRadius;
  final Color accentColor;

  _SpotlightPainter({
    required this.targetRect,
    required this.borderRadius,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final backdropPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.72);

    if (targetRect == null) {
      canvas.drawRect(fullRect, backdropPaint);
      return;
    }

    final cutoutRRect = RRect.fromRectAndRadius(
      targetRect!,
      Radius.circular(borderRadius),
    );

    final fullPath = Path()..addRect(fullRect);
    final holePath = Path()..addRRect(cutoutRRect);
    final combined = Path.combine(PathOperation.difference, fullPath, holePath);
    canvas.drawPath(combined, backdropPaint);

    // Subtle glowing accent ring around highlighted element
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = accentColor.withValues(alpha: 0.9);
    canvas.drawRRect(cutoutRRect, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.accentColor != accentColor;
  }
}
