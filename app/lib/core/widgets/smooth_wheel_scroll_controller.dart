import 'package:flutter/widgets.dart';

class SmoothWheelScrollController extends ScrollController {
  SmoothWheelScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SmoothWheelScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _SmoothWheelScrollPosition extends ScrollPositionWithSingleContext {
  _SmoothWheelScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  static const _wheelDuration = Duration(milliseconds: 180);

  double? _wheelTarget;
  int _wheelAnimationGeneration = 0;
  bool _startingWheelAnimation = false;

  @override
  void pointerScroll(double delta) {
    if (delta == 0) {
      _resetWheelTarget();
      super.pointerScroll(delta);
      return;
    }

    final target = ((_wheelTarget ?? pixels) + delta)
        .clamp(minScrollExtent, maxScrollExtent)
        .toDouble();
    if (target == pixels) return;

    _wheelTarget = target;
    final generation = ++_wheelAnimationGeneration;
    _startingWheelAnimation = true;
    final animation = animateTo(
      target,
      duration: _wheelDuration,
      curve: Curves.easeOutCubic,
    );
    _startingWheelAnimation = false;
    animation.whenComplete(() {
      if (generation == _wheelAnimationGeneration) _wheelTarget = null;
    });
  }

  @override
  Future<void> animateTo(
    double to, {
    required Duration duration,
    required Curve curve,
  }) {
    if (!_startingWheelAnimation) _resetWheelTarget();
    return super.animateTo(to, duration: duration, curve: curve);
  }

  @override
  void jumpTo(double value) {
    if (!_startingWheelAnimation) _resetWheelTarget();
    super.jumpTo(value);
  }

  @override
  void applyUserOffset(double delta) {
    _resetWheelTarget();
    super.applyUserOffset(delta);
  }

  void _resetWheelTarget() {
    _wheelTarget = null;
    _wheelAnimationGeneration++;
  }
}
