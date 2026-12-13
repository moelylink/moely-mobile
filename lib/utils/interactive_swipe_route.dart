import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A PageRoute supporting full-width interactive horizontal swipe-back
/// with Telegram/iOS-style parallax offset, dimming overlay, and edge shadow.
class InteractiveSwipePageRoute<T> extends PageRoute<T> {
  final WidgetBuilder builder;
  final double? initialProgress;
  final bool enableSwipeBackGesture;

  InteractiveSwipePageRoute({
    required this.builder,
    this.initialProgress,
    this.enableSwipeBackGesture = false,
    super.settings,
    super.fullscreenDialog,
  });

  bool _isSwipingBack = false;
  bool get isSwipingBack => _isSwipingBack;

  bool get canSwipeBack => !isFirst && controller != null;

  double get swipeProgress => 1.0 - (controller?.value ?? 1.0);

  static InteractiveSwipePageRoute<dynamic>? of(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route is InteractiveSwipePageRoute<dynamic>) {
      return route;
    }
    return null;
  }

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  AnimationController createAnimationController() {
    final ctrl = super.createAnimationController();
    if (initialProgress != null) {
      ctrl.value = initialProgress!.clamp(0.0, 1.0);
    }
    return ctrl;
  }

  /// Begin an interactive swipe-back gesture.
  void startSwipeBack() {
    if (!canSwipeBack || _isSwipingBack) return;
    _isSwipingBack = true;
    // During the transition the moving route may not hit-test a second finger.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onAdditionalPointer);
    navigator?.didStartUserGesture();
  }

  void _onAdditionalPointer(PointerEvent event) {
    if (event is PointerDownEvent) cancelSwipeBack();
  }

  void _stopTracking() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onAdditionalPointer);
    _isSwipingBack = false;
  }

  @override
  void dispose() {
    if (_isSwipingBack) {
      _stopTracking();
      final nav = navigator;
      if (nav != null && nav.mounted) nav.didStopUserGesture();
    }
    super.dispose();
  }

  /// Update swipe-back progress based on horizontal pointer delta.
  void updateSwipeBack(double deltaPixels, double screenWidth) {
    final ctrl = controller;
    if (!_isSwipingBack || ctrl == null || screenWidth <= 0) return;
    ctrl.value = (ctrl.value - deltaPixels / screenWidth).clamp(0.0, 1.0);
  }

  /// Only a normal pointer-up is allowed to commit a navigation.
  void endSwipeBack(double velocityPixelsPerSecond, double screenWidth) {
    final ctrl = controller;
    if (!_isSwipingBack || ctrl == null) return;
    final shouldPop = ctrl.value <= 0.72 ||
        (velocityPixelsPerSecond >= 650 && ctrl.value < 0.96);
    if (!shouldPop || !isCurrent || popDisposition == RoutePopDisposition.doNotPop) {
      cancelSwipeBack();
      return;
    }
    _stopTracking();
    final nav = navigator!;
    nav.pop();
    nav.didStopUserGesture();
  }

  void cancelSwipeBack() {
    final ctrl = controller;
    if (!_isSwipingBack || ctrl == null) return;
    _stopTracking();
    final nav = navigator!;
    final ms = math.max(120, ((1 - ctrl.value) * 260).round());
    ctrl.animateTo(
      1,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
    ).whenCompleteOrCancel(() {
      if (nav.mounted) nav.didStopUserGesture();
    });
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final Widget page = builder(context);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: enableSwipeBackGesture
          ? _InteractiveSwipeBackWrapper(route: this, child: page)
          : page,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final bool linear = navigator?.userGestureInProgress ?? false;

    final Animation<Offset> primaryPosition = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: animation,
        curve: linear ? Curves.linear : Curves.easeOutCubic,
        reverseCurve: linear ? Curves.linear : Curves.easeInCubic,
      ),
    );

    final Animation<double> secondaryProgress = CurvedAnimation(
      parent: secondaryAnimation,
      curve: linear ? Curves.linear : Curves.easeOutCubic,
      reverseCurve: linear ? Curves.linear : Curves.easeInCubic,
    );

    final Animation<Offset> secondaryPosition = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.30, 0.0),
    ).animate(secondaryProgress);

    final bool showPrimaryShadow =
        animation.status != AnimationStatus.completed &&
        animation.status != AnimationStatus.dismissed;

    return SlideTransition(
      position: secondaryPosition,
      child: AnimatedBuilder(
        animation: secondaryProgress,
        builder: (context, innerChild) {
          final dimAlpha = (secondaryProgress.value * 0.22).clamp(0.0, 0.22);
          if (dimAlpha <= 0.001) return innerChild!;
          return Stack(
            children: [
              innerChild!,
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: dimAlpha),
                  ),
                ),
              ),
            ],
          );
        },
        child: SlideTransition(
          position: primaryPosition,
          child: showPrimaryShadow
              ? Stack(
                  clipBehavior: Clip.none,
                  children: [
                    child,
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: -18,
                      width: 18,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.24),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : child,
        ),
      ),
    );
  }
}

class _InteractiveSwipeBackWrapper extends StatefulWidget {
  final InteractiveSwipePageRoute<dynamic> route;
  final Widget child;

  const _InteractiveSwipeBackWrapper({
    required this.route,
    required this.child,
  });

  @override
  State<_InteractiveSwipeBackWrapper> createState() =>
      _InteractiveSwipeBackWrapperState();
}

class _InteractiveSwipeBackWrapperState
    extends State<_InteractiveSwipeBackWrapper> {
  int? _activePointerId;
  bool _allowTracking = false;
  bool? _swipeLock;
  Offset _accumulatedDelta = Offset.zero;
  VelocityTracker? _velocityTracker;
  bool _thresholdReached = false;

  void _reset() {
    _activePointerId = null;
    _allowTracking = false;
    _swipeLock = null;
    _accumulatedDelta = Offset.zero;
    _velocityTracker = null;
    _thresholdReached = false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_activePointerId == null) {
          _activePointerId = event.pointer;
          final screenWidth = MediaQuery.sizeOf(context).width;
          // Reserve 24dp on edges for system navigation gestures
          _allowTracking =
              widget.route.canSwipeBack &&
              event.position.dx > 24.0 &&
              event.position.dx < screenWidth - 24.0;
          _swipeLock = null;
          _accumulatedDelta = Offset.zero;
          _thresholdReached = false;
          _velocityTracker = VelocityTracker.withKind(event.kind)
            ..addPosition(event.timeStamp, event.position);
        } else if (event.pointer != _activePointerId) {
          if (widget.route.isSwipingBack) {
            widget.route.cancelSwipeBack();
          }
          _allowTracking = false;
          _swipeLock = false;
          _velocityTracker = null;
        }
      },
      onPointerMove: (event) {
        if (event.pointer != _activePointerId || !_allowTracking) return;

        _velocityTracker?.addPosition(event.timeStamp, event.position);
        final screenWidth = MediaQuery.sizeOf(context).width;

        if (_swipeLock == null) {
          _accumulatedDelta += event.delta;
          final absDx = _accumulatedDelta.dx.abs();
          final absDy = _accumulatedDelta.dy.abs();
          if (absDx > 16.0 || absDy > 16.0) {
            // Lock only on clear left-to-right horizontal drag
            final isRightSwipe =
                _accumulatedDelta.dx > 0 && absDx > absDy * 1.5;
            _swipeLock = isRightSwipe;
            if (isRightSwipe) {
              widget.route.startSwipeBack();
            }
          }
        }

        if (_swipeLock == true && widget.route.isSwipingBack) {
          widget.route.updateSwipeBack(event.delta.dx, screenWidth);
          final progress = widget.route.swipeProgress;
          if (progress >= 0.28 && !_thresholdReached) {
            _thresholdReached = true;
            HapticFeedback.mediumImpact();
          } else if (progress < 0.28) {
            _thresholdReached = false;
          }
        }
      },
      onPointerUp: (event) {
        if (event.pointer != _activePointerId) return;
        final vx = _velocityTracker?.getVelocity().pixelsPerSecond.dx ?? 0.0;
        final screenWidth = MediaQuery.sizeOf(context).width;
        if (widget.route.isSwipingBack) {
          widget.route.endSwipeBack(vx, screenWidth);
        }
        _reset();
      },
      onPointerCancel: (event) {
        if (event.pointer != _activePointerId) return;
        widget.route.cancelSwipeBack();
        _reset();
      },
      child: widget.child,
    );
  }
}
