import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Shared motion timings, curves, transitions, and micro-interaction primitives
/// for Naksha AI. Every widget respects `MediaQuery.disableAnimationsOf(context)`
/// and never uses unbounded repeating animations inside scrollable/list UI.
class NakshaMotion {
  const NakshaMotion._();

  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 360);

  static const Curve emphasized = Curves.easeOutCubic;
  static const Curve standard = Curves.easeInOutCubic;
}

/// Builds a subtle fade + slight upward slide page transition for GoRouter routes,
/// dropping smoothly to instant swaps when `disableAnimations` or Reduced Motion is on.
Page<T> buildNakshaTransitionPage<T>({
  required BuildContext context,
  required LocalKey key,
  required Widget child,
}) {
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  if (disableAnimations) {
    return CustomTransitionPage<T>(
      key: key,
      child: child,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      transitionsBuilder: (_, __, ___, c) => c,
    );
  }

  return CustomTransitionPage<T>(
    key: key,
    child: child,
    transitionDuration: NakshaMotion.medium,
    reverseTransitionDuration: NakshaMotion.fast,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: NakshaMotion.emphasized,
        reverseCurve: Curves.easeInCubic,
      );
      final slide = Tween<Offset>(
        begin: const Offset(0, 0.025),
        end: Offset.zero,
      ).animate(curved);

      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: slide,
          child: child,
        ),
      );
    },
  );
}

/// Single-shot entrance choreography (subtle fade + vertical lift) for content
/// sections and detail blocks. Completes cleanly so widget tests settle immediately.
class NakshaEntrance extends StatefulWidget {
  const NakshaEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = NakshaMotion.medium,
    this.offsetY = 10.0,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;

  @override
  State<NakshaEntrance> createState() => _NakshaEntranceState();
}

class _NakshaEntranceState extends State<NakshaEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller.value = 1.0;
      return;
    }
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: NakshaMotion.emphasized,
    );
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final t = curved.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Subtle tactile press-scale micro-interaction (`0.985` while pressed).
class NakshaScaleTap extends StatefulWidget {
  const NakshaScaleTap({
    super.key,
    required this.child,
    this.pressedScale = 0.985,
  });

  final Widget child;
  final double pressedScale;

  @override
  State<NakshaScaleTap> createState() => _NakshaScaleTapState();
}

class _NakshaScaleTapState extends State<NakshaScaleTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!disable && !_pressed) setState(() => _pressed = true);
      },
      onPointerUp: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: (_pressed && !disable) ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Architectural corner brackets for the camera QR reticle.
class NakshaCornerReticle extends CustomPainter {
  const NakshaCornerReticle({
    required this.color,
    this.strokeWidth = 3.2,
    this.cornerLength = 28.0,
    this.radius = 14.0,
  });

  final Color color;
  final double strokeWidth;
  final double cornerLength;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final subtleFrame = Paint()
      ..color = color.withValues(alpha: 0.25)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      subtleFrame,
    );

    final w = size.width;
    final h = size.height;
    final l = cornerLength;

    final path = Path()
      // Top-left
      ..moveTo(0, l)
      ..lineTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(l, 0)
      // Top-right
      ..moveTo(w - l, 0)
      ..lineTo(w - radius, 0)
      ..quadraticBezierTo(w, 0, w, radius)
      ..lineTo(w, l)
      // Bottom-right
      ..moveTo(w, h - l)
      ..lineTo(w, h - radius)
      ..quadraticBezierTo(w, h, w - radius, h)
      ..lineTo(w - l, h)
      // Bottom-left
      ..moveTo(l, h)
      ..lineTo(radius, h)
      ..quadraticBezierTo(0, h, 0, h - radius)
      ..lineTo(0, h - l);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant NakshaCornerReticle oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.cornerLength != cornerLength;
}
