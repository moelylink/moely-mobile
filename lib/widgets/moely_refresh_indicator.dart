import 'package:flutter/material.dart';

/// A pull-to-refresh wrapper whose drag progress is strictly bidirectional:
/// pulling down past [triggerDistance] arms refresh, and slowly pushing back
/// below [triggerDistance] before release cleanly disarms and cancels refresh.
class MoelyRefreshIndicator extends StatefulWidget {
  final Widget child;
  final Future<void> Function() onRefresh;
  final Color? color;
  final Color? backgroundColor;
  final double displacement;
  final double triggerDistance;

  const MoelyRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
    this.color,
    this.backgroundColor,
    this.displacement = 40.0,
    this.triggerDistance = 72.0,
  });

  @override
  State<MoelyRefreshIndicator> createState() => _MoelyRefreshIndicatorState();
}

class _MoelyRefreshIndicatorState extends State<MoelyRefreshIndicator>
    with SingleTickerProviderStateMixin {
  static const double _damping = 0.55;
  static const double _maxPullDistance = 120.0;

  late final AnimationController _settleController;
  Animation<double>? _settleAnimation;

  int? _activePointer;
  double _lastX = 0.0;
  double _lastY = 0.0;
  bool _isAtTop = true;
  bool _startedAtTop = false;
  double _pullDistance = 0.0;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (_settleAnimation != null && mounted) {
          setState(() {
            _pullDistance = _settleAnimation!.value;
          });
        }
      });
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  void _animatePullTo(double target) {
    _settleController.stop();
    _settleAnimation = Tween<double>(
      begin: _pullDistance,
      end: target,
    ).animate(
      CurvedAnimation(parent: _settleController, curve: Curves.easeOutCubic),
    );
    _settleController.forward(from: 0.0);
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;

    // While the refresh indicator is pulled out (including during pullback),
    // keep the underlying scroll view pinned at 0 so the page does not scroll.
    if (_pullDistance > 0.0 && !_isRefreshing && notification.context != null) {
      final scrollable = Scrollable.maybeOf(notification.context!);
      if (scrollable != null && scrollable.position.pixels > 0.0) {
        scrollable.position.correctPixels(0.0);
        _isAtTop = true;
        return false;
      }
    }

    final atTop = metrics.pixels <= 0.5;
    _isAtTop = atTop;
    return false;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_isRefreshing || _activePointer != null) return;
    _settleController.stop();
    _activePointer = event.pointer;
    _lastX = event.position.dx;
    _lastY = event.position.dy;
    _startedAtTop = _isAtTop;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_isRefreshing || event.pointer != _activePointer) return;

    final dx = event.position.dx - _lastX;
    final dy = event.position.dy - _lastY;
    _lastX = event.position.dx;
    _lastY = event.position.dy;

    if (!_startedAtTop) return;
    if (_pullDistance == 0.0 && !_isAtTop) return;

    // Ignore predominantly horizontal gestures when pull has not started.
    if (_pullDistance == 0.0 && dx.abs() > dy.abs()) return;

    if (dy > 0 || _pullDistance > 0.0) {
      final next = (_pullDistance + dy * _damping).clamp(0.0, _maxPullDistance);
      if (next != _pullDistance) {
        setState(() {
          _pullDistance = next;
        });
      }
    }
  }

  void _handlePointerEnd(int pointer) {
    if (pointer != _activePointer) return;
    _activePointer = null;
    _startedAtTop = false;

    if (_isRefreshing) return;

    if (_pullDistance >= widget.triggerDistance) {
      _triggerRefresh();
    } else if (_pullDistance > 0.0) {
      _animatePullTo(0.0);
    }
  }

  Future<void> _triggerRefresh() async {
    setState(() {
      _isRefreshing = true;
    });
    _animatePullTo(widget.displacement + 16.0);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
        _animatePullTo(0.0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final indicatorColor = widget.color ?? theme.colorScheme.primary;
    final indicatorBgColor =
        widget.backgroundColor ?? theme.colorScheme.surfaceContainerHigh;

    final progress = (_pullDistance / widget.triggerDistance).clamp(0.0, 1.0);
    final isVisible = _isRefreshing || _pullDistance > 0.5;
    final topOffset = isVisible
        ? (-36.0 + (widget.displacement + 36.0) * (_pullDistance / widget.triggerDistance).clamp(0.0, 1.25))
        : -48.0;

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _handlePointerDown,
            onPointerMove: _handlePointerMove,
            onPointerUp: (e) => _handlePointerEnd(e.pointer),
            onPointerCancel: (e) => _handlePointerEnd(e.pointer),
            child: widget.child,
          ),
        ),
        if (isVisible)
          Positioned(
            top: topOffset,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Opacity(
                  opacity: _isRefreshing ? 1.0 : progress.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: _isRefreshing ? 1.0 : (0.65 + 0.35 * progress),
                    child: RefreshProgressIndicator(
                      value: _isRefreshing ? null : progress * 0.85,
                      color: indicatorColor,
                      backgroundColor: indicatorBgColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
