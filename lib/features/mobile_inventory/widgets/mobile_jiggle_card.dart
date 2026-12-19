import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Suppresses descendant [MobileJiggleCard] animations (e.g., on the actively
/// dragged proxy card inside a [ReorderableListView]).
class JiggleSuppressionScope extends InheritedWidget {
  const JiggleSuppressionScope({
    super.key,
    required this.suppressed,
    required super.child,
  });

  final bool suppressed;

  static bool isSuppressed(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<JiggleSuppressionScope>()
            ?.suppressed ??
        false;
  }

  @override
  bool updateShouldNotify(JiggleSuppressionScope oldWidget) {
    return suppressed != oldWidget.suppressed;
  }
}

/// Applies a subtle, phase-staggered alternating tilt jiggle (~±0.6°) while
/// [enabled] is true, unless reduced motion ([MediaQuery.disableAnimationsOf])
/// or an ancestor [JiggleSuppressionScope] disables it.
class MobileJiggleCard extends StatefulWidget {
  const MobileJiggleCard({
    super.key,
    required this.enabled,
    required this.phaseOffset,
    required this.child,
  });

  static const double maxTiltRadians = 0.0105; // ~0.60 degrees
  static const Duration cycleDuration = Duration(milliseconds: 280);

  final bool enabled;
  final double phaseOffset;
  final Widget child;

  @override
  State<MobileJiggleCard> createState() => _MobileJiggleCardState();
}

class _MobileJiggleCardState extends State<MobileJiggleCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _shouldAnimate = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: MobileJiggleCard.cycleDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant MobileJiggleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final nextShouldAnimate = widget.enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !JiggleSuppressionScope.isSuppressed(context);
    _shouldAnimate = nextShouldAnimate;
    if (_shouldAnimate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldAnimate) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final angle = math.sin(
              (_controller.value + widget.phaseOffset) * 2 * math.pi,
            ) *
            MobileJiggleCard.maxTiltRadians;
        return Transform.rotate(
          angle: angle,
          alignment: Alignment.center,
          child: child,
        );
      },
    );
  }
}
