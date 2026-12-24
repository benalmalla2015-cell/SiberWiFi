import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A rotating «shimmer» border that wraps a card: a sweep gradient
/// spins around the edges continuously (like a light running around
/// the frame) plus a soft outer glow. Used to spotlight headline
/// features on the dashboard.
class GlowBorder extends StatefulWidget {
  final Widget child;

  /// Corner radius of the glowing frame (the child should use a
  /// slightly smaller radius so the border ring stays visible).
  final double radius;
  final double borderWidth;

  /// Two highlight colours alternating around the ring.
  final List<Color> colors;
  final Duration period;
  final double glowAlpha;

  const GlowBorder({
    super.key,
    required this.child,
    this.radius = 18,
    this.borderWidth = 1.6,
    this.colors = const [Color(0xFF7C5CFF), Color(0xFF00E5FF)],
    this.period = const Duration(milliseconds: 2600),
    this.glowAlpha = 0.35,
  });

  @override
  State<GlowBorder> createState() => _GlowBorderState();
}

class _GlowBorderState extends State<GlowBorder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.period,
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c0 = widget.colors.first;
    final c1 = widget.colors.length > 1 ? widget.colors[1] : c0;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: SweepGradient(
              transform: GradientRotation(_ctrl.value * 2 * math.pi),
              colors: [
                c0,
                c0.withValues(alpha: 0.06),
                c1.withValues(alpha: 0.05),
                c1,
                c1.withValues(alpha: 0.06),
                c0.withValues(alpha: 0.05),
                c0,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: c0.withValues(alpha: widget.glowAlpha),
                blurRadius: 16,
                spreadRadius: 0.5,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(widget.borderWidth),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
